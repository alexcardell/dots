import fcntl
import hashlib
import json
import os
from pathlib import Path
import platform
import shlex
import subprocess
import sys


def msb(*args):
    return subprocess.check_output(["msb", *args], text=True)


def prepare_dev_shell(worktree, profiles):
    architecture = platform.machine()
    if architecture == "arm64":
        architecture = "aarch64"
    profiles.mkdir(mode=0o700, parents=True, exist_ok=True)
    checkout = hashlib.sha256(os.fsencode(worktree)).hexdigest()
    profile = profiles / checkout
    # Keep the realized environment and earlier generations rooted across host GC.
    script = subprocess.check_output(
        [
            "nix", "print-dev-env", "--no-write-lock-file", "--profile", str(profile),
            f".#devShells.{architecture}-linux.default",
        ],
        cwd=worktree,
        text=True,
    )
    with profile.open() as environment:
        bash = json.load(environment)["variables"]["BASH"]["value"]
    return bash, script


def upload_shell_rc(name, script):
    return subprocess.check_output(
        [
            "msb", "exec", "--stream", name, "--", "/bin/sh", "-eu", "-c",
            'rc=$(mktemp /tmp/agent-shell.XXXXXX); cat > "$rc"; printf "%s\\n" "$rc"',
        ],
        input=script,
        text=True,
    ).strip()


def main():
    action, name, project, worktree, cwd, config = sys.argv[1:]
    state_home = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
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

        dev_shell = None
        if (Path(worktree) / "flake.nix").is_file():
            dev_shell = prepare_dev_shell(worktree, state_home / "agent" / "profiles" / name)

        if name not in names:
            subprocess.run(
                [
                    "msb", "create", "--conf", config, "--name", name,
                    "--mount-dir", f"{project}:{project}:rw",
                    "--mount-dir", "/nix/store:/nix/store:ro",
                    "--workdir", project,
                ],
                check=True,
            )
        elif name not in msb("list", "--quiet", "--running").splitlines():
            subprocess.run(["msb", "start", name], check=True)

    shell = ["/bin/sh", "-i"]
    if dev_shell is not None:
        bash, script = dev_shell
        rc = (
            'rm -f -- "${BASH_SOURCE[0]}"\n'
            f"cd -- {shlex.quote(worktree)} || return\n"
            f"export SHELL={shlex.quote(bash)}\n"
            f"{script}\n"
            f"cd -- {shlex.quote(cwd)}\n"
        )
        shell = [bash, "--rcfile", upload_shell_rc(name, rc), "-i"]
    os.execvp("msb", ["msb", "exec", "--workdir", cwd, name, "--", *shell])


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode if error.returncode > 0 else 128 - error.returncode)
    except OSError as error:
        sys.exit(f"agent: {error}")
