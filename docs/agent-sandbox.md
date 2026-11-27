# Project agent sandboxes

A project owns one Linux microVM. Host tmux panes, agents and subagents can use different checkouts inside it. Each checkout owns its dev-shell selection. The project mount intentionally gives collaborators shared access to every nested checkout and the common Git metadata.

## 1. Resolve the project and device profile

Implemented as the flake package `agent`. From a primary checkout or its nested linked worktree, run the following with the path to your dots checkout.

```sh
nix run /path/to/dots#agent -- inspect
```

The JSON describes the proposed VM name, writable project root, checkout, working directory and harness. The VM name derives from the canonical Git common directory. Moving the primary checkout changes the name. Linux builds accept `inspect codex` and `inspect pi`. Darwin builds accept `inspect copilot`. External linked checkouts and separate Git directories need an explicit mount design before launch support.

Acceptance requires the same VM name and distinct checkout paths from the root and a nested worktree. Each device must reject harnesses outside its profile.

## 2. Boot and attach

Run `nix run /path/to/dots#agent -- shell` from a project or nested worktree. The launcher uses the pinned microsandbox package with the local backend. It locks creation and startup per project, then attaches each pane at its own working directory. In another pane, run `nix run /path/to/dots#agent -- stop` to stop the project VM and keep its state. Stopping the VM disconnects its attached panes.

The first boot uses Alpine 3.22, two vCPUs, 2 GiB RAM and public-only guest networking from [sandbox.yaml](../nixos/pkgs/agent/sandbox.yaml). The launcher mounts the project read-write at its canonical host path and the host store read-only at `/nix/store`. Checkouts without a flake use the image's shell. The dots-managed guest image and shared Linux tool profile will add Bash, Git, coreutils, rg, jq, CA certificates and the device's harnesses. Home Manager installs the launcher. The CLI applies the VM defaults at creation. [Microsandbox configuration reference](https://github.com/superradcompany/microsandbox/blob/v0.7.14/docs/cli/configuration.mdx)

To accept this iteration, concurrently open two host panes with `agent shell` and verify they reach one VM. Create a nested worktree inside it and enter it from the host. Execute a new host-realized Linux store path in two already-running project VMs on both platforms. Confirm guest store writes fail.

## 3. Realize and activate a worktree environment

`agent shell` realizes the checkout flake's default Linux dev shell on the host, keeps it rooted through a Nix profile, and runs its shell hook inside the guest. Each new shell uses the current checkout's environment. Host nix-direnv continues to use `.envrc`. On Darwin the launcher selects the Linux output and relies on a Linux builder for cache misses. The Mac and all its guests share Linux store outputs. Native Darwin tools require their own closures. External flake configuration and refresh requests from inside the guest are future work.

For each checkout, prepare a rooted generation and Linux activation script on the host. Publish the script atomically after successful realization. Run shell hooks inside the guest at the checkout path. A host helper accepts refresh requests only for registered checkouts and configured flake selections. It must validate canonical paths and avoid evaluating arbitrary .envrc shell commands on the host. Coordinate concurrent requests and retain roots for running generations. Start new harnesses and subagent build commands through a guest environment entry point that resolves the checkout from its current directory.

To accept this iteration, have a root agent create a worktree and add a dependency. A subagent must use the new tool there while the parent retains its original PATH through a host GC. A failed refresh must preserve the last usable environment. Repeat with an external work flake.

## 4. Integrate harness state and daily use

Provide `agent codex` and `agent pi` on personal Linux devices and `agent copilot` on work Macs. Mount the host pi configuration so pi selects its provider. Exercise subscription login and host Ollama connectivity using that configuration. Scope persistent harness state to the appropriate user and device. Verify guest-compatible Metals commands for work Copilot and host-visible tmux status for personal Codex. Expose shell, refresh and stop on both devices. Stopping a project VM affects all its attached panes.

To accept this iteration, resume a session after a VM restart, launch a subagent in a second checkout, and try a modified dots tool profile in one project without switching the host configuration. Verify work authentication, certificates and a representative build on a work Mac.
