import argparse
from contextlib import contextmanager
import fcntl
import hashlib
import io
import json
import os
from pathlib import Path
import secrets
import shlex
import subprocess
import sys
import tarfile
import tempfile
import time
import uuid


HOST_NIX_SOCKET = "/nix/var/nix/daemon-socket/socket"
GUEST_NIX_SOCKET = "unix:///tmp/agent-nix.sock"
GUEST_HOME = Path("/root")
GUEST_CODEX_HOME = GUEST_HOME / ".codex"
GITHUB_SECRET = "GH_TOKEN:headers=authorization@api.github.com"
COPILOT_HOSTS = (
    "api.github.com", "api.githubcopilot.com",
    "api.business.githubcopilot.com", "api.enterprise.githubcopilot.com",
)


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
            sys.exit(f"msbx: AGENT_EXTERNAL_FLAKES_DIR entry must be under your home: {entry}")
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
            sys.exit(f"msbx: invalid external-flake directory: {entry}")
        mounts.add((str(source), str(target)))
    return sorted(mounts)


def inspect_sandbox(name):
    info = json.loads(msb("inspect", "--format", "json", name))
    return info.get("active_config") or info["config"]


def label_args(labels):
    return [arg for key, value in labels.items() for arg in ("--label", f"{key}={value}")]


def sandbox_config_args(project, bundled_config, files):
    candidates = [project / name for name in ("sandbox.yaml", "sandbox.yml", "Sandboxfile")]
    defaults = [path for path in candidates if path.is_file()]
    if len(defaults) > 1:
        found = ", ".join(path.name for path in defaults)
        print(
            f"msbx: warning: found {found} in {project}. Only {defaults[0].name} is used by default. "
            "Layer additional configs with --file (or --conf).",
            file=sys.stderr,
        )
    return [arg for path in [bundled_config, *defaults[:1], *files] for arg in ("--file", str(path))]


def parse_launch_options(action, arguments):
    parser = argparse.ArgumentParser(prog=f"msbx {action}", add_help=action == "shell", allow_abbrev=False)
    parser.add_argument("--file", "--conf", action="append", default=[], metavar="PATH")
    if action == "shell":
        return parser.parse_args(arguments).file, False, []
    if action == "codex":
        parser.add_argument("--nix-build", action="store_true")

    # Parse only the leading launcher flags. Everything after them goes to the harness.
    end = 0
    while end < len(arguments):
        flag, equals, _ = arguments[end].partition("=")
        if flag in ("--file", "--conf"):
            end += 1 if equals else 2
        elif action == "codex" and arguments[end] == "--nix-build":
            end += 1
        else:
            break
    options = parser.parse_args(arguments[:end])
    return options.file, getattr(options, "nix_build", False), arguments[end:]


def ensure_labels(name, config, labels):
    current = config.get("labels", {})
    updates = {key: value for key, value in labels.items() if current.get(key) != value}
    if updates:
        subprocess.run(["msb", "modify", name, *label_args(updates)], check=True, stdout=sys.stderr)


def configured_secrets(config):
    return {secret["env_var"]: secret for secret in config.get("network", {}).get("secrets", {}).get("secrets", [])}


def host_github_token():
    token = subprocess.check_output(["gh", "auth", "token", "--hostname", "github.com"], text=True).strip()
    if not token:
        sys.exit("msbx: GitHub CLI did not return a token for github.com")
    return token


def secret_environment(github_auth, copilot_auth):
    if not (github_auth or copilot_auth):
        return None
    env = os.environ.copy()
    copilot_token = env.get("COPILOT_GITHUB_TOKEN", "").strip() if copilot_auth else ""
    if github_auth or (copilot_auth and not copilot_token):
        gh_token = host_github_token()
        if github_auth:
            env["GH_TOKEN"] = gh_token
        if copilot_auth and not copilot_token:
            copilot_token = gh_token
    if copilot_auth:
        env["COPILOT_GITHUB_TOKEN"] = copilot_token
    return env


@contextmanager
def secret_create_args(github_auth, copilot_auth, placeholder=None):
    args = ["--secret", GITHUB_SECRET] if github_auth else []
    if not copilot_auth:
        yield args
        return
    # Copilot validates the token's shape before any request reaches the MSB proxy.
    with tempfile.NamedTemporaryFile(mode="w", suffix=".json") as config:
        json.dump({
            "COPILOT_GITHUB_TOKEN": {
                "value": "${COPILOT_GITHUB_TOKEN}",
                "placeholder": placeholder or f"gho_{secrets.token_hex(18)}",
                "allow": COPILOT_HOSTS,
                "substitution": {"headers": True, "header_fields": ["authorization"]},
            },
        }, config)
        config.flush()
        yield [*args, "--secret-conf", config.name]


def check_existing_flake_mounts(name, mounts, project, cache, expected):
    existing = {
        (mount.get("host"), mount["guest"], mount.get("options", {}).get("readonly"))
        for mount in mounts
        if mount["guest"] not in (project, str(cache))
        and Path(mount["guest"]).is_relative_to(GUEST_HOME)
    }
    if existing != {(*mount, True) for mount in expected}:
        sys.exit(
            f"msbx: {name} has different external-flake mounts. "
            "Restore the previous setting or recreate the VM after closing its sessions."
        )


def apply_nosuid_to_legacy_mounts(name, mounts, targets):
    remounts = []
    for mount in mounts:
        if mount["guest"] not in targets or mount["type"] != "Bind":
            continue
        options = mount["options"]
        if options.get("nosuid"):
            continue
        # Retain other mount flags while hiding file capabilities from the guest kernel.
        flags = ["remount", "bind", "nosuid", "ro" if options.get("readonly") else "rw"]
        flags.extend(flag for flag in ("nodev", "noexec") if options.get(flag))
        remounts.extend([",".join(flags), mount["guest"]])
    if remounts:
        subprocess.run(
            [
                "msb", "exec", "--no-stdin", name, "--", "/bin/sh", "-eu", "-c",
                'while [ "$#" -gt 0 ]; do mount -o "$1" -- "$2"; shift 2; done',
                "sh", *remounts,
            ],
            check=True,
        )


def bind_args(mount):
    if mount["type"] != "Bind":
        sys.exit(f"msbx: cannot carry forward mount {mount['guest']} of type {mount['type']}")
    source, target = mount["host"], mount["guest"]
    if ":" in source or ":" in target:
        sys.exit(f"msbx: cannot carry forward a mount path containing a colon: {target}")
    options = mount["options"]
    flags = ["ro" if options["readonly"] else "rw", "nosuid"]
    flags.extend(flag for flag in ("nodev", "noexec") if options.get(flag))
    if mount.get("follow_root_symlinks"):
        flags.append("follow-root-symlinks")
    if mode := mount.get("stat_virtualization"):
        flags.append(f"stat-virt={mode}")
    if mount.get("host_permissions") == "mirror":
        flags.append("host-perms=mirror")
    if quota := mount.get("quota_mib"):
        flags.append(f"quota={quota}M")
    return ["-v", f"{source}:{target}:{','.join(flags)}"]


def check_host_nix_trust():
    host_store = subprocess.check_output(
        [
            "nix", "--extra-experimental-features", "nix-command", "store", "info",
            "--store", f"unix://{HOST_NIX_SOCKET}", "--json",
        ],
        text=True,
    )
    if json.loads(host_store).get("trusted") is not False:
        sys.exit("msbx: use an unprivileged account for the host Nix daemon bridge")


def parse_mount_options(arguments):
    parser = argparse.ArgumentParser(
        prog="msbx mount", description="Mount a directory and reboot the project VM.", allow_abbrev=False,
    )
    parser.add_argument("--file", "--conf", action="append", default=[], metavar="PATH")
    parser.add_argument("--rw", action="store_true", help="allow guest writes to the directory")
    parser.add_argument("directory", type=Path)
    return parser.parse_args(arguments)


def mount_and_reboot(name, names, project, bundled_config, labels, options):
    path = options.directory.expanduser().resolve(strict=True)
    reserved = ("/.msb", "/bin", "/dev", "/etc", "/lib", "/nix", "/proc", "/root", "/run", "/sys", "/usr")
    if (
        not path.is_dir()
        or path == path.parent
        or path.parent == Path("/")
        or path == Path.home().resolve()
        or any(path.is_relative_to(parent) for parent in reserved)
        or ":" in str(path)
    ):
        sys.exit(f"msbx: choose a dedicated directory outside the guest system paths: {path}")
    if name not in names:
        sys.exit(f"msbx: {name} does not exist. Start it with msbx shell first.")

    config_args = sandbox_config_args(project, bundled_config, options.file)
    config = inspect_sandbox(name)
    mounts = config["mounts"]
    for mount in mounts:
        target = Path(mount["guest"])
        if target == path and mount.get("host") == str(path):
            if options.rw and mount["options"]["readonly"]:
                sys.exit(f"msbx: {path} is already mounted read-only")
            ensure_labels(name, config, labels)
            if options.file:
                print("msbx: config files apply when creating or restoring the VM.", file=sys.stderr)
            print(f"{name} already mounts {path}")
            return
        if path.is_relative_to(target) or target.is_relative_to(path):
            sys.exit(f"msbx: {path} overlaps the existing guest mount {target}")

    # Supply each existing resource explicitly. A disk checkpoint captures guest files.
    existing = [arg for mount in mounts for arg in bind_args(mount)]
    routes = [
        flag
        for route in config["vsock"]["routes"]
        for flag in ("--vsock", f"{route['host_socket']}:{route['port']}/{route['socket_type']}")
    ]
    access = "rw" if options.rw else "ro"
    resources = config["resources"]
    vm_secrets = configured_secrets(config)
    github_auth = "GH_TOKEN" in vm_secrets
    copilot_auth = "COPILOT_GITHUB_TOKEN" in vm_secrets
    copilot_placeholder = vm_secrets.get("COPILOT_GITHUB_TOKEN", {}).get("placeholder")
    boot_env = secret_environment(github_auth, copilot_auth)
    group = f"{name}-mount-{uuid.uuid4().hex[:12]}"
    running = name in msb("list", "--quiet", "--running").splitlines()
    check_host_nix_trust()
    print(f"Rebooting {name} to mount {path} ({access}). Attached sessions will disconnect.", flush=True)
    try:
        if running:
            subprocess.run(["msb", "stop", name], check=True)
        subprocess.run(
            ["msb", "snapshot", "create", "--sandbox", name, "--name", "before-mount", group],
            check=True,
        )
        with secret_create_args(github_auth, copilot_auth, copilot_placeholder) as secret_args:
            subprocess.run(
                [
                    "msb", "create", *config_args,
                    "--from-snapshot", group, "--checkpoint", "before-mount",
                    "--replace", "--name", name, "--workdir", config["runtime"]["workdir"],
                    *label_args(config.get("labels", {}) | labels),
                    "--cpus", str(resources["cpus"]), "--max-cpus", str(resources["max_cpus"]),
                    "--memory", f"{resources['memory_mib']}M",
                    "--max-memory", f"{resources['max_memory_mib']}M",
                    *existing, *routes, *secret_args, "--mount-dir", f"{path}:{path}:{access},nosuid",
                ],
                env=boot_env,
                check=True,
            )
    except subprocess.CalledProcessError:
        if running and name in msb("list", "--quiet", "--stopped").splitlines():
            subprocess.run(["msb", "start", name], env=boot_env, check=False)
        raise
    print(f"Mounted {path}. Reconnect with msbx shell. Recovery checkpoint: {group}:before-mount")


def prepare_dev_shell(worktree, profiles, guest_system):
    output = f"devShells.{guest_system}.default"
    # .#. selects the flake's root outputs, even when devShells is absent.
    has_default = subprocess.check_output(
        [
            "nix", "eval", "--no-write-lock-file", "--json", ".#.",
            "--apply", f"outputs: outputs ? {output}",
        ],
        cwd=worktree,
        text=True,
    )
    if not json.loads(has_default):
        return None

    profiles.mkdir(mode=0o700, parents=True, exist_ok=True)
    checkout = hashlib.sha256(os.fsencode(worktree)).hexdigest()
    profile = profiles / checkout
    # Keep the realized environment and earlier generations rooted across host GC.
    return subprocess.check_output(
        [
            "nix", "print-dev-env", "--no-write-lock-file", "--profile", str(profile),
            f".#.{output}",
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


def sync_codex_profile(name, guest):
    host_home = Path.home()
    codex_home = Path(os.environ.get("CODEX_HOME") or host_home / ".codex")
    context = ("config.toml", "AGENTS.md", "AGENTS.override.md", "rules", "skills")
    try:
        auth = (codex_home / "auth.json").read_bytes()
    except FileNotFoundError:
        auth = None

    # Keep credentials out of local temporary files, command arguments and Nix paths.
    payload = io.BytesIO()
    with tarfile.open(fileobj=payload, mode="w:gz", dereference=True) as archive:
        for entry in context:
            source = codex_home / entry
            if source.is_file() or source.is_dir():
                archive.add(source, arcname=entry)
        user_skills = host_home / ".agents/skills"
        if user_skills.is_dir():
            archive.add(user_skills, arcname="user-skills")
        if auth is not None:
            for entry, data in (
                ("auth.json", auth),
                ("host-auth.sha256", hashlib.sha256(auth).hexdigest().encode()),
            ):
                info = tarfile.TarInfo(entry)
                info.mode = 0o600
                info.size = len(data)
                archive.addfile(info, io.BytesIO(data))

    subprocess.run(
        [
            "msb", "exec", "--stream", name, "--", guest / "bash", "--noprofile", "--norc", "-e", "-c",
            '''
            source "$1"
            umask 077
            codex_home=$2
            user_skills=$3
            shift 3
            mkdir -p -- "$codex_home" "${user_skills%/*}"
            staging=$(mktemp -d "$codex_home/.msbx-import.XXXXXX")
            trap 'rm -rf -- "$staging"' EXIT
            tar -xzf - -C "$staging" --no-same-owner --no-same-permissions
            for entry do
                rm -rf -- "$codex_home/$entry"
                if [ -e "$staging/$entry" ]; then
                    mv -T -- "$staging/$entry" "$codex_home/$entry"
                fi
            done
            rm -rf -- "$user_skills"
            if [ -d "$staging/user-skills" ]; then
                mv -T -- "$staging/user-skills" "$user_skills"
            fi
            if [ -f "$staging/auth.json" ] &&
                { [ ! -f "$codex_home/auth.json" ] ||
                  ! cmp -s "$staging/host-auth.sha256" "$codex_home/.msbx-host-auth.sha256"; }; then
                mv -Tf -- "$staging/auth.json" "$codex_home/auth.json"
                mv -Tf -- "$staging/host-auth.sha256" "$codex_home/.msbx-host-auth.sha256"
            fi
            ''',
            "msbx-codex-profile", guest / "bashrc", GUEST_CODEX_HOME, GUEST_HOME / ".agents/skills", *context,
        ],
        input=payload.getvalue(),
        check=True,
    )


def prepare_guest_image(flake, system, locks):
    installable = f"path:{flake}#packages.{system}.agent-image"
    with (locks / "images").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        archive = Path(subprocess.check_output(
            ["nix", "eval", "--no-update-lock-file", "--raw", f"{installable}.outPath"],
            text=True,
        ))
        image = f"localhost/agent-image:{archive.name.split('-', 1)[0]}"
        if image not in msb("image", "list", "--quiet").splitlines():
            # Keep the archive rooted until Microsandbox finishes importing it.
            with tempfile.TemporaryDirectory(prefix="agent-image-") as directory:
                archive_link = Path(directory) / "image.tar"
                subprocess.run(
                    ["nix", "build", "--no-update-lock-file", "--out-link", archive_link, installable],
                    check=True,
                )
                subprocess.run(
                    ["msb", "image", "load", "--input", archive_link, "--tag", image],
                    check=True,
                )
    return image


def prepare_guest_package(flake, system, package, profile):
    profile.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    try:
        output = subprocess.check_output(
            [
                "nix", "build", "--no-update-lock-file", "--no-link", "--print-out-paths",
                "--profile", str(profile), f"path:{flake}#packages.{system}.{package}",
            ],
            text=True,
        ).strip()
    except subprocess.CalledProcessError:
        print(f"msbx: failed to realize {package} for {system}", file=sys.stderr)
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
                sys.exit("msbx: guest Nix daemon access must be untrusted")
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
    sys.exit(f"msbx: guest could not reach the host Nix daemon\n{result.stderr.strip()}")


def main():
    action, name, project, worktree, cwd, bundled_config, guest_flake, guest_system, *arguments = sys.argv[1:]
    if action == "mount":
        mount_options = parse_mount_options(arguments)
    elif action not in ("show", "stop"):
        files, nix_build, arguments = parse_launch_options(action, arguments)
    os.environ["MSB_BACKEND"] = "local"
    if action == "show":
        if name not in msb("list", "--quiet", "--running").splitlines():
            sys.exit("msbx: no running VM for this project")
        print(name)
        return

    state_home = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state").resolve()
    locks = state_home / "agent" / "locks"
    locks.mkdir(mode=0o700, parents=True, exist_ok=True)

    # The runtime and attached shells must never inherit the lock descriptor.
    with (locks / name).open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        names = msb("list", "--quiet").splitlines()
        labels = {"msbx": "true", "project": project}
        if action == "mount":
            mount_and_reboot(name, names, Path(project), bundled_config, labels, mount_options)
            return
        if action == "stop":
            if name in msb("list", "--quiet", "--running").splitlines():
                subprocess.run(["msb", "stop", name], check=True)
            return

        config_args = sandbox_config_args(Path(project), bundled_config, files)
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
            dev_shell = prepare_dev_shell(worktree, state_home / "agent" / "profiles" / name, guest_system)

        check_host_nix_trust()
        cache = state_home / "agent" / "direnv" / name
        if ":" in str(cache) or cache.is_relative_to(project):
            sys.exit("msbx: direnv state must be outside the project and cannot contain a colon")
        flake_mounts = external_flake_mounts(project, cache)
        cache.mkdir(mode=0o700, parents=True, exist_ok=True)
        guest = prepare_guest_package(
            guest_flake, guest_system, "agent-guest", state_home / "agent" / "guest-tools" / name
        )
        if action in ("codex", "copilot", "pi"):
            harness = prepare_guest_package(
                guest_flake, guest_system, f"agent-{action}",
                state_home / "agent" / "harnesses" / name / action,
            ) / "bin" / action

        github_auth = os.environ.get("MSBX_GITHUB_AUTH") == "1"
        copilot_auth = os.environ.get("MSBX_COPILOT_AUTH") == "1"
        if name not in names:
            image = prepare_guest_image(guest_flake, guest_system, locks)
            extra_mounts = []
            for source, target in flake_mounts:
                extra_mounts.extend(["--mount-dir", f"{source}:{target}:ro,nosuid"])
            with secret_create_args(github_auth, copilot_auth) as secret_args:
                subprocess.run(
                    [
                        "msb", "create", *config_args, "--pull", "never", "--name", name,
                        *label_args(labels),
                        "--mount-dir", f"{project}:{project}:rw,nosuid",
                        # Preserve real symlinks so the host daemon can follow GC roots.
                        "--mount-dir", f"{cache}:{cache}:rw,nosuid,stat-virt=off",
                        *extra_mounts, *secret_args,
                        "--vsock", f"{HOST_NIX_SOCKET}:5000",
                        "--workdir", project, image,
                    ],
                    env=secret_environment(github_auth, copilot_auth),
                    check=True,
                )
        else:
            if files:
                print("msbx: config files apply when creating or restoring the VM.", file=sys.stderr)
            vm_config = inspect_sandbox(name)
            mounts = vm_config["mounts"]
            check_existing_flake_mounts(name, mounts, project, cache, flake_mounts)
            vm_secrets = configured_secrets(vm_config)
            has_github_secret = "GH_TOKEN" in vm_secrets
            has_copilot_secret = "COPILOT_GITHUB_TOKEN" in vm_secrets
            running = name in msb("list", "--quiet", "--running").splitlines()
            if copilot_auth and not has_copilot_secret:
                sys.exit("msbx: protected Copilot auth requires a new project VM")
            if github_auth and not has_github_secret and running:
                sys.exit("msbx: stop the project VM before enabling protected GitHub auth")
            ensure_labels(name, vm_config, labels)
            if not running:
                boot_env = secret_environment(github_auth or has_github_secret, has_copilot_secret)
                if github_auth and not has_github_secret:
                    subprocess.run(
                        ["msb", "modify", name, "--secret", GITHUB_SECRET, "--next-start"],
                        env=boot_env, check=True,
                    )
                subprocess.run(["msb", "start", name], env=boot_env, check=True)
            targets = {project, str(cache), "/nix/store"}
            targets.update(target for _, target in flake_mounts)
            apply_nosuid_to_legacy_mounts(name, mounts, targets)
        start_nix_bridge(name, guest / "nix", guest / "socat")
        if action == "codex":
            sync_codex_profile(name, guest)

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
    attach = ["msb", "exec", "--workdir", cwd, "--env", f"AGENT_DIRENV_CACHE={cache}"]
    harness_setup = 'source "$1" || exit; shift; '
    if has_envrc and action in ("codex", "copilot", "pi"):
        harness_setup += '''
        if direnv status --json | jq -e '(.state.foundRC.allowed // 0) != 0' >/dev/null; then
            printf '%s\\n' 'msbx: open msbx shell from this checkout and run direnv allow inside the VM.' >&2
            exit 1
        fi
        '''
    if action == "pi":
        attach.extend(["--env", f"PI_CODING_AGENT_DIR={GUEST_HOME}/.local/state/agent/pi"])
        guest_command = [
            bash, "--noprofile", "--norc", "-c",
            harness_setup + '(umask 077; mkdir -p -- "$PI_CODING_AGENT_DIR") && exec "$@"',
            "agent-pi", guest_rc,
            *(["direnv", "exec", "."] if has_envrc else []), harness, *arguments,
        ]
    elif action in ("codex", "copilot"):
        if action == "codex":
            command = ["env", f"CODEX_HOME={GUEST_CODEX_HOME}"]
            if nix_build:
                command.append("AGENT_NIX_CACHE=/tmp/agent-nix-cache")
            command.extend([
                harness,
                "-c", 'cli_auth_credentials_store="file"',
                "-c", "allow_login_shell=false",
            ])
            if nix_build:
                # The Linux command sandbox blocks the Nix socket with networking disabled.
                command.extend([
                    "-c", 'sandbox_mode="workspace-write"',
                    "-c", "sandbox_workspace_write.network_access=true",
                ])
        else:
            command = ["env", f"COPILOT_HOME={GUEST_HOME}/.copilot", harness]
        guest_command = [
            bash, "--noprofile", "--norc", "-c", harness_setup + 'exec "$@"',
            f"msbx-{action}", guest_rc,
            *(["direnv", "exec", "."] if has_envrc else []), *command, *arguments,
        ]
    else:
        guest_command = [
            bash, "--noprofile", "--norc", "-c",
            # ZLE needs a UTF-8 locale to measure the Git markers in the right prompt.
            'source "$1" || exit; AGENT_SANDBOX=1 LANG="${LANG:-C.UTF-8}" ZDOTDIR="$2" exec "$3" -i',
            "agent-shell", guest_rc, guest / "zdotdir", guest / "zsh",
        ]
    os.execvp("msb", [*attach, name, "--", *guest_command])


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode if error.returncode > 0 else 128 - error.returncode)
    except (OSError, subprocess.TimeoutExpired) as error:
        sys.exit(f"msbx: {error}")
