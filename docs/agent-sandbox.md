# Project agent sandboxes

A Git project or a standalone directory owns one Linux microVM. Host tmux panes, agents and subagents can use different checkouts inside a Git project's VM. Each checkout owns its dev-shell selection. The project mount gives collaborators shared access to every nested checkout and the common Git metadata.

## 1. Resolve the project and device profile

Run the following from the directory you want to use, with the path to your dots checkout.

```sh
nix run /path/to/dots#msbx -- inspect
```

The JSON describes the proposed VM name, writable project root, checkout, working directory and harness. In a Git checkout, the VM name derives from the canonical Git common directory. Outside a checkout, the current directory is the writable project root and its canonical path identifies the VM. Run `msbx stop` from that same directory to stop its VM. Linux builds accept `inspect codex` and `inspect pi`. Darwin builds accept `inspect copilot`. External linked checkouts and separate Git directories need an explicit mount design before launch support.

Acceptance requires the same VM name and distinct checkout paths from the root and a nested worktree. A standalone directory resolves to the same VM through a symlink. Each device must reject harnesses outside its profile.

Run `msbx show` from the project to print its running VM's name. If the project has no running VM, it exits with status 1. It leaves the VM's state unchanged.

## 2. Boot and attach

Run `nix run /path/to/dots#msbx -- shell` from a standalone directory, Git checkout, or nested worktree. The launcher uses the pinned Microsandbox package with the local backend. It locks creation and startup per project, then attaches each pane at its own working directory. In another pane, run `nix run /path/to/dots#msbx -- stop` to stop the project VM and keep its state. Stopping the VM disconnects its attached panes.

The launcher passes its bundled Sandboxfile to `msb create --file`. It sets two vCPUs, 2 GiB RAM, public-only guest networking and a read-only, `nosuid` bind mount at `/nix/store`. The launcher supplies the project, cache and approved external directories at creation. [Sandboxfile](../nixos/pkgs/agent/sandbox.yaml) · [Microsandbox configuration reference](https://github.com/superradcompany/microsandbox/blob/v0.8.5/docs/cli/configuration.mdx)

The launcher then loads the first file it finds in the project root in this order, `sandbox.yaml`, `sandbox.yml`, `Sandboxfile`. Nested worktrees share the primary checkout's project config. If several candidates exist, the launcher warns and loads only the first by default. Repeat `--file PATH` or its alias `--conf PATH` to add layers in order after the project config. Relative flag paths start at the invoking directory. Put these flags before harness arguments, for example `msbx codex --file local.yaml resume --last`.

Config files apply when the launcher creates a VM or restores it from a checkpoint during `msbx mount`. To replay explicit layers during a restore, pass them to the mount command, for example `msbx mount --file local.yaml ../api`. Attaching to an existing VM or starting it after `msbx stop` uses its saved configuration.

On first VM creation, the launcher imports the architecture-specific `agent-image` from the pinned dots flake if its tag is missing from the local Microsandbox cache. Projects share the imported image. The image supplies Alpine 3.22, BusyBox, `/bin/sh`, and a public CA bundle. Existing VMs boot from their recorded image, and `msbx mount` restores that image from the disk checkpoint.

The launcher uses `nosuid` on its host bind mounts so the Linux guest skips file capability checks. This keeps executables usable despite the v0.8.3 bind-mount regression. When attaching to a VM created with an older configuration, the launcher applies the flag inside the VM. [Microsandbox bind-mount regression](https://github.com/superradcompany/microsandbox/issues/2121)

From any worktree, run `msbx mount ../api` to mount a host directory at its absolute path in the project's shared VM. The mount is read-only by default. Use `msbx mount --rw ../api` when the guest needs write access. The launcher shuts down the VM, takes a disk checkpoint, and boots the same VM name with the previous mounts and the new directory. Guest files survive. Running shells and agents disconnect, and `msbx shell` reconnects to the new boot. The command prints the recovery checkpoint and leaves it available. [Microsandbox checkpoint restore](https://github.com/superradcompany/microsandbox/blob/v0.8.3/docs/cli/sandbox-commands.mdx#msb-create)

To accept this iteration, concurrently open two host panes with `msbx shell` and verify they reach one VM. Create a nested worktree inside it and enter it from the host. Execute a new host-realized Linux store path in two already-running project VMs on both platforms. Confirm guest store writes fail.

## 3. Realize and activate a worktree environment

Run `msbx shell` to open Zsh with the shared dotfiles prompt, vi-mode bindings, and fzf widgets. History and completion caches live under `/root/.agent-shell` on the VM disk.

Run `direnv allow` inside the guest to approve the checkout's `.envrc`. Zsh uses native nix-direnv and checks for changes at the prompt. `direnv exec . <command>` loads the environment for a non-interactive command. Without an `.envrc`, the launcher activates the flake's default dev shell for the guest Linux architecture if one exists. Projects without that output start with the guest's base tools.

The guest Nix client connects to the host daemon over vsock as an untrusted client. The host daemon realizes missing paths. The system build installs a native host launcher. Each `msbx shell` realizes and roots the Linux `agent-guest` package from the launcher's pinned dots flake. It supplies Bash, Git, Nix, direnv, nix-direnv, and other shared command-line tools through the mounted store. Run `nix run /path/to/dots#msbx -- shell` after changing the shared tool list in that checkout to pick up the changes in a new shell on the running VM. Project flakes continue to supply their project-specific tools.

On Darwin, `nix.linux-builder` handles `aarch64-linux` cache misses for the image, guest tools, and project dependencies. Activate the Darwin system configuration before opening the first guest shell so the builder service is running.

For external flakes, set `AGENT_EXTERNAL_FLAKES_DIR` in your host shell configuration or Home Manager session variables to a comma-separated list of dedicated directories under your home. The launcher skips directories that are absent on the device. For example, with `AGENT_EXTERNAL_FLAKES_DIR="$HOME/somepath/flakes,$HOME/other/flakes"`, this `.envrc` works in both host and guest shells.

```sh
use flake ~/somepath/flakes/example-flake
```

The launcher mounts each configured directory read-only at the same path relative to the guest home. Every worktree in the VM can select a flake from those directories. The launcher reads the host setting and leaves `.envrc` evaluation to nix-direnv. If a VM exists with different mounts, close its sessions and recreate it to apply the new configuration.

The guest nix-direnv cache lives under `$XDG_STATE_HOME/agent/direnv`, which defaults to `~/.local/state/agent/direnv`. It keeps host and guest nix-direnv caches apart. Its dedicated mount preserves real symlinks so host garbage collection can follow the roots. Successful `use flake` reloads retain their store generations there, including older generations that active processes may still use. The launcher currently retains these roots indefinitely.

To accept this iteration, have a root agent create a worktree and add a dependency. A subagent must use the new tool there while the parent retains its original PATH through a host GC. A failed refresh must preserve the last usable environment. Repeat with an external work flake.

## 4. Integrate harness state and daily use

On Linux, run `msbx pi` from a project or nested worktree. If the checkout has an `.envrc`, approve it once with `direnv allow` inside `msbx shell` first. Pi starts in your current directory with that checkout's dev environment. Run `/login` in Pi to set up a provider.

Pi stores configuration, login, and sessions in `/root/.local/state/agent/pi` on the project's VM disk. That state survives `msbx stop` and subsequent starts. Run `msbx pi --continue` from the same directory to resume the latest session. Use `msbx pi --help` for Pi's other options.

On Linux, run `msbx codex` to start Codex in the current checkout and its dev environment. Arguments go directly to Codex. Use `msbx codex resume --last` to continue a session saved in the project VM. If the checkout uses `.envrc`, approve it with `direnv allow` inside `msbx shell` first.

Run `msbx codex --nix-build` when Codex needs to validate a Nix package change. Put `--nix-build` before any Codex arguments. For example, from the dots checkout, Codex can run `nix build --no-link --no-update-lock-file -L .#pangolin-client`. The flag uses Codex's workspace-write sandbox with guest networking enabled for that session. This lets commands reach the Nix bridge and make outbound connections under the VM's public-only network policy. The Nix wrapper uses a private guest cache under `/tmp`, and the host daemon runs the build. For a manual build, run the same `nix build` command inside `msbx shell`.

At launch, `msbx` copies the host's global Codex config, `AGENTS.md` and its override, rules, and user skills into the VM. It reads the host profile from `$CODEX_HOME` or `~/.codex` and also imports `~/.agents/skills`. Configured tools and paths must be available inside the VM. [Codex global instructions](https://learn.chatgpt.com/docs/agent-configuration/agents-md) · [Codex skills](https://learn.chatgpt.com/docs/build-skills)

With file-backed login, `msbx` seeds the guest from the host's `auth.json`. The VM keeps its own copy and retains any guest token refresh until the host file changes. Host and guest logins can require a fresh sign-in if one copy's refresh token expires. If the host uses a keyring, run `msbx codex login --device-auth` to sign in inside the VM. [Codex authentication](https://learn.chatgpt.com/docs/auth)

On a Mac, run `msbx copilot` from a project or nested worktree to start Copilot CLI in the Linux guest with the checkout's dev environment. If the checkout uses `.envrc`, open `msbx shell` from that same directory and run `direnv allow` inside the VM before launching Copilot. Run `msbx copilot login --device-code` to sign in to GitHub from the guest. Copilot keeps its login and sessions on the project VM disk under `/root/.copilot`. Arguments go directly to Copilot CLI. [Copilot CLI authentication](https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/authenticate-copilot-cli)

Use `MSBX_GITHUB_AUTH=1 msbx codex` to enable the host GitHub CLI login for `gh` inside the project VM. Stop an existing project VM before enabling it. Once configured, subsequent `msbx` boots fetch the current token with `gh auth token --hostname github.com`. The guest receives a placeholder, and Microsandbox replaces it in the `Authorization` header for `api.github.com`.

The installed launcher pins the guest tool list to the dots revision it was built from. To use the current dots checkout before activating a new system configuration, run `MSBX_GITHUB_AUTH=1 nix run /path/to/dots#msbx -- shell` from the project directory.

Use `MSBX_COPILOT_AUTH=1 msbx copilot` when creating a new project VM to enable protected Copilot authentication. The host's `COPILOT_GITHUB_TOKEN` takes precedence, with the host GitHub CLI login as a fallback. Copilot has a separate placeholder and a rule for GitHub's API and Copilot model endpoints. Processes in the shared VM can use these placeholders against their allowed hosts. [Microsandbox protected secrets](https://github.com/superradcompany/microsandbox/blob/v0.8.3/docs/sandboxes/secrets.mdx)

The remaining rollout covers access to host Ollama, guest-compatible Metals commands for Copilot, and host-visible tmux status for Codex. Stopping a project VM affects all its attached panes.

To accept this iteration, resume a session after a VM restart, launch a subagent in a second checkout, and try a modified dots tool profile in one project without switching the host configuration. Verify work authentication, certificates and a representative build on a work Mac.
