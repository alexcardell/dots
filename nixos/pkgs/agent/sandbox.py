import fcntl
import hashlib
import json
import os
from pathlib import Path
import platform
import shlex
import subprocess
import sys
import time


HOST_NIX_SOCKET = "/nix/var/nix/daemon-socket/socket"
GUEST_NIX_SOCKET = "unix:///tmp/agent-nix.sock"
GUEST_HOME = Path("/root")


def msb(*args):
    return subprocess.check_output(["msb", *args], text=True)


def external_flake_mounts(project, cache):
    configured = os.environ.get("AGENT_EXTERNAL_FLAKES_DIR", "")
    home = Path.home()
    protected = (Path(project), cache, Path("/nix"), home.resolve())
    mounts = set()
    for entry in configured.split(","):
        entry = entry.strip()
        if not entry:
            continue
        path = Path(os.path.abspath(Path(entry).expanduser()))
        if not path.is_relative_to(home) or path == home:
            sys.exit(f"agent: AGENT_EXTERNAL_FLAKES_DIR entry must be under your home: {entry}")
        if not path.exists():
            continue
        source = path.resolve()
        target = GUEST_HOME / path.relative_to(home)
        if (
            not source.is_dir()
            or any(path.is_relative_to(source) for path in protected)
            or any(source.is_relative_to(path) for path in protected[:-1])
            or ":" in f"{source}{target}"
        ):
            sys.exit(f"agent: invalid external-flake directory: {entry}")
        mounts.add((str(source), str(target)))
    return sorted(mounts)


def check_existing_flake_mounts(name, project, cache, expected):
    info = json.loads(msb("inspect", "--format", "json", name))
    mounts = (info.get("active_config") or info["config"])["mounts"]
    existing = {
        (mount.get("host"), mount["guest"], mount.get("options", {}).get("readonly"))
        for mount in mounts
        if mount["guest"] not in (project, str(cache))
        and Path(mount["guest"]).is_relative_to(GUEST_HOME)
    }
    if existing != {(*mount, True) for mount in expected}:
        sys.exit(
            f"agent: {name} has different external-flake mounts. "
            "Restore the previous setting or recreate the VM after closing its sessions."
        )


def prepare_dev_shell(worktree, profiles):
    architecture = platform.machine()
    if architecture == "arm64":
        architecture = "aarch64"
    profiles.mkdir(mode=0o700, parents=True, exist_ok=True)
    checkout = hashlib.sha256(os.fsencode(worktree)).hexdigest()
    profile = profiles / checkout
    # Keep the realized environment and earlier generations rooted across host GC.
    return subprocess.check_output(
        [
            "nix", "print-dev-env", "--no-write-lock-file", "--profile", str(profile),
            f".#devShells.{architecture}-linux.default",
        ],
        cwd=worktree,
        text=True,
    )


def upload_shell_rc(name, script):
    return subprocess.check_output(
        [
            "msb", "exec", "--stream", name, "--", "/bin/sh", "-eu", "-c",
            'rc=$(mktemp /tmp/agent-shell.XXXXXX); cat > "$rc"; printf "%s\\n" "$rc"',
        ],
        input=script,
        text=True,
    ).strip()


def prepare_guest_tools(flake, system, profile):
    profile.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    try:
        output = subprocess.check_output(
            [
                "nix", "build", "--no-update-lock-file", "--no-link", "--print-out-paths",
                "--profile", str(profile), f"path:{flake}#packages.{system}.agent-guest",
            ],
            text=True,
        ).strip()
    except subprocess.CalledProcessError:
        if sys.platform == "darwin":
            print(f"agent: guest tools require a {system} builder on this Mac", file=sys.stderr)
        raise
    return Path(output)


def start_nix_bridge(name, nix, socat):
    probe = [
        "msb", "exec", "--no-stdin", name, "--", nix,
        "--extra-experimental-features", "nix-command",
        "store", "info", "--store", GUEST_NIX_SOCKET, "--json",
    ]
    for attempt in range(21):
        result = subprocess.run(probe, capture_output=True, text=True, timeout=5)
        if result.returncode == 0:
            if json.loads(result.stdout).get("trusted") is not False:
                sys.exit("agent: guest Nix daemon access must be untrusted")
            return
        if attempt == 0:
            subprocess.run(
                [
                    "msb", "exec", "--detach", name, "--", socat,
                    "UNIX-LISTEN:/tmp/agent-nix.sock,unlink-early,fork,mode=0600",
                    "VSOCK-CONNECT:2:5000",
                ],
                stdout=subprocess.DEVNULL,
                check=True,
            )
        else:
            time.sleep(0.1)
    sys.exit(f"agent: guest could not reach the host Nix daemon\n{result.stderr.strip()}")


def main():
    action, name, project, worktree, cwd, config, guest_flake, guest_system = sys.argv[1:]
    state_home = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state").resolve()
    locks = state_home / "agent" / "locks"
    locks.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.environ["MSB_BACKEND"] = "local"

    # The runtime and attached shells must never inherit the lock descriptor.
    with (locks / name).open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        names = msb("list", "--quiet").splitlines()
        if action == "stop":
            if name in msb("list", "--quiet", "--running").splitlines():
                subprocess.run(["msb", "stop", name], check=True)
            return

        # Keep direct flake activation for checkouts that have no .envrc.
        directory = Path(cwd)
        envrc_parents = (directory, *directory.parents)
        has_envrc = any(
            (parent / ".envrc").is_file()
            for parent in envrc_parents
            if parent.is_relative_to(project)
        )
        dev_shell = None
        if not has_envrc and (Path(worktree) / "flake.nix").is_file():
            dev_shell = prepare_dev_shell(worktree, state_home / "agent" / "profiles" / name)

        host_store = subprocess.check_output(
            [
                "nix", "--extra-experimental-features", "nix-command", "store", "info",
                "--store", f"unix://{HOST_NIX_SOCKET}", "--json",
            ],
            text=True,
        )
        if json.loads(host_store).get("trusted") is not False:
            sys.exit("agent: use an unprivileged account for the host Nix daemon bridge")
        cache = state_home / "agent" / "direnv" / name
        if ":" in str(cache) or cache.is_relative_to(project):
            sys.exit("agent: direnv state must be outside the project and cannot contain a colon")
        flake_mounts = external_flake_mounts(project, cache)
        cache.mkdir(mode=0o700, parents=True, exist_ok=True)
        guest = prepare_guest_tools(
            guest_flake, guest_system, state_home / "agent" / "guest-tools" / name
        )

        if name not in names:
            extra_mounts = []
            for source, target in flake_mounts:
                extra_mounts.extend(["--mount-dir", f"{source}:{target}:ro"])
            subprocess.run(
                [
                    "msb", "create", "--conf", config, "--name", name,
                    "--mount-dir", f"{project}:{project}:rw",
                    "--mount-dir", "/nix/store:/nix/store:ro",
                    # Preserve real symlinks so the host daemon can follow GC roots.
                    "--mount-dir", f"{cache}:{cache}:rw,stat-virt=off",
                    *extra_mounts,
                    "--vsock", f"{HOST_NIX_SOCKET}:5000",
                    "--workdir", project,
                ],
                check=True,
            )
        else:
            check_existing_flake_mounts(name, project, cache, flake_mounts)
            if name not in msb("list", "--quiet", "--running").splitlines():
                subprocess.run(["msb", "start", name], check=True)
        start_nix_bridge(name, guest / "nix", guest / "socat")

    bash = guest / "bash"
    guest_rc = guest / "bashrc"
    if dev_shell is not None:
        rc = (
            f"source {shlex.quote(str(guest_rc))}\n"
            'rm -f -- "${BASH_SOURCE[0]}"\n'
            f"cd -- {shlex.quote(worktree)} || return\n"
            f"export SHELL={shlex.quote(str(bash))}\n"
            f"{dev_shell}\n"
            f"cd -- {shlex.quote(cwd)}\n"
        )
        guest_rc = upload_shell_rc(name, rc)
    os.execvp(
        "msb",
        [
            "msb", "exec", "--workdir", cwd, "--env", f"AGENT_DIRENV_CACHE={cache}",
            name, "--", bash, "--rcfile", guest_rc, "-i",
        ],
    )


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode if error.returncode > 0 else 128 - error.returncode)
    except (OSError, subprocess.TimeoutExpired) as error:
        sys.exit(f"agent: {error}")
