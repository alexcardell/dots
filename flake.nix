{
  description = "NixOS system configuration (alexcardell)";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-26.11";

    nixpkgs-unstable.url = "nixpkgs/nixos-unstable";
    nixpkgs-darwin-builder.url = "https://channels.nixos.org/nixpkgs-26.05-darwin/nixexprs.tar.zst";

    llm-agents.url = "github:numtide/llm-agents.nix";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-flatpak = {
      url = "github:gmodena/nix-flatpak?ref=v0.8.0";
    };

    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";

  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-unstable,
      nixpkgs-darwin-builder,
      llm-agents,
      home-manager,
      darwin,
      nix-flatpak,
      nix-cachyos-kernel,
      # neovim-nightly-overlay,
      ...
    }:
    let
      darwinPkgConfiguration =
        { pkgs, ... }:
        {
          nix.package = pkgs.nixVersions.stable;
          nix.linux-builder = {
            enable = true;
            # The Darwin channel publishes the Linux builder's bootstrap closure.
            package = nixpkgs-darwin-builder.legacyPackages.${pkgs.stdenv.hostPlatform.system}.darwin.linux-builder;
          };
          nixpkgs.config.allowUnfree = true;
          # nix.extraOptions = ''
          #   experimental-features = nix-command flakes
          # '';
          # services.nix-daemon.enable = true;
        };

      overlay-unstable = system: final: prev: {
        # unstable = nixpkgs-unstable.legacyPackages.${prev.system};
        # use this variant if unfree packages are needed:
        unstable = import nixpkgs-unstable {
          inherit system;
          config.allowUnfree = true;
        };
      };

      overlay-nautilus-gstreamer = final: prev: {
        nautilus = prev.nautilus.overrideAttrs (old: {
          buildInputs =
            old.buildInputs
            ++ (with final.gst_all_1; [
              gst-plugins-good
              gst-plugins-bad
            ]);
        });
      };

      overlay-lspmux = import ./nixos/overlays/lspmux.nix;

      sharedOverlays = system: [
        (overlay-unstable system)
        # TODO remove when nixos release supports neovim 0.13
        (final: prev: {
          # Home Manager uses this wrapper from the system package set even when
          # its Neovim comes from unstable. Keep the wrapper and binary paired.
          wrapNeovimUnstable =
            neovim:
            if neovim.outPath == final.unstable.neovim-unwrapped.outPath then
              final.unstable.wrapNeovimUnstable neovim
            else
              prev.wrapNeovimUnstable neovim;
        })
        (final: prev: {
          llm-agents = llm-agents.packages.${system};
          microsandbox = final.callPackage ./nixos/pkgs/microsandbox { };
          msbx = final.callPackage ./nixos/pkgs/agent {
            guestFlake = self.outPath;
          };
          pangolin-client = final.callPackage ./nixos/pkgs/pangolin-client { };
          strata = final.callPackage ./nixos/pkgs/strata { };
        })
        overlay-lspmux
        # neovim-nightly-overlay.overlays.default
      ];

      nixosConfiguration =
        hostname:
        let
          system = "x86_64-linux";
          overlays =
            { ... }:
            {
              nixpkgs.overlays = sharedOverlays system ++ [
                overlay-nautilus-gstreamer
                nix-cachyos-kernel.overlays.pinned
              ];
            };
          os-configuration = ./nixos/systems/linux/configuration.nix;
          os-home = ./nixos/systems/linux/home/default.nix;
          host-configuration = (./nixos/hosts + "/${hostname}" + /configuration.nix);
          host-home = (./nixos/hosts + "/${hostname}" + /home/default.nix);
        in
        nixpkgs.lib.nixosSystem {
          inherit system;

          modules = [
            overlays
            os-configuration
            host-configuration
            home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.backupFileExtension = "hm-backup";
              home-manager.users.alex = {
                imports = [
                  nix-flatpak.homeManagerModules.nix-flatpak
                  os-home
                  host-home
                  ./nixos/home/default.nix
                ];
              };
            }
          ];
        };

      darwinConfiguration =
        let
          system = "aarch64-darwin";
          overlays = (
            { ... }:
            {
              nixpkgs.overlays = sharedOverlays system;
            }
          );
        in
        darwin.lib.darwinSystem {
          inherit system;

          modules = [
            overlays
            darwinPkgConfiguration
            ./nixos/systems/darwin/configuration.nix
            ./nixos/hosts/darwin/configuration.nix
            home-manager.darwinModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "hm-backup";

                users.alexcard = {
                  imports = [
                    ./nixos/systems/darwin/home/default.nix
                    ./nixos/hosts/darwin/home/default.nix
                    ./nixos/home/default.nix
                  ];
                };
              };
            }
          ];
        };

    in
    {
      nixosConfigurations = {
        nixbox = nixosConfiguration "nixbox";
        # nixpad moved to private homelab repository
      };

      darwinConfigurations = {
        "RJ4QHFPQRX" = darwinConfiguration;
        "GTQ4XXD4Q9" = darwinConfiguration;
      };

      packages = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ] (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          msbx = pkgs.callPackage ./nixos/pkgs/agent {
            microsandbox = pkgs.callPackage ./nixos/pkgs/microsandbox { };
            guestFlake = self.outPath;
          };
        }
        // nixpkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          agent-guest = import ./nixos/pkgs/agent/guest.nix { inherit pkgs; };
          agent-image = import ./nixos/pkgs/agent/image.nix { inherit pkgs; };
          agent-codex = llm-agents.packages.${system}.codex;
          agent-copilot = pkgs.writeShellScriptBin "copilot" ''
            # Copilot's glibc binary otherwise detects Alpine's musl ldd.
            exec ${pkgs.util-linux}/bin/unshare --mount -- ${pkgs.bash}/bin/bash -e -c '
              ${pkgs.util-linux}/bin/mount --bind ${pkgs.glibc.bin}/bin/ldd /usr/bin/ldd
              if [[ -r /.msb/tls/ca.pem ]]; then
                export NODE_EXTRA_CA_CERTS="''${NODE_EXTRA_CA_CERTS:-/.msb/tls/ca.pem}"
              fi
              exec ${llm-agents.packages.${system}.copilot-cli}/bin/copilot "$@"
            ' copilot "$@"
          '';
          agent-pi = llm-agents.packages.${system}.pi;
          pangolin-client = pkgs.callPackage ./nixos/pkgs/pangolin-client { };
        }
        // nixpkgs.lib.optionalAttrs (system == "x86_64-linux") {
          strata = pkgs.callPackage ./nixos/pkgs/strata { };
        }
      );

      # Export reusable modules for other flakes (e.g., private homelab repo)
      nixosModules = {
        pangolin-client = ./nixos/modules/pangolin-client.nix;
        # Base Linux system configuration
        linuxSystem = ./nixos/systems/linux/configuration.nix;

        # Base Linux home-manager configuration
        linuxHome = ./nixos/systems/linux/home/default.nix;

        # Common home-manager configuration (works on Linux & Darwin)
        commonHome = ./nixos/home/default.nix;
      };

      formatter = {
        x86_64-linux = nixpkgs.legacyPackages."x86_64-linux".nixfmt-tree;
        aarch64-darwin = nixpkgs.legacyPackages."aarch64-darwin".nixfmt-tree;
      };

      devShells = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = [ ];
          };
        }
      );

    };
}
