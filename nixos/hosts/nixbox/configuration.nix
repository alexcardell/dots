{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ../../modules/pangolin-client.nix
  ];

  services.pangolin-client = {
    enable = true;
    package = pkgs.pangolin-client.overrideAttrs (old: {
      # WebKitGTK's DMA-BUF renderer paints the transparent tray margin grey on this NVIDIA X11 desktop.
      preFixup = (old.preFixup or "") + ''
        gappsWrapperArgs+=(--set-default WEBKIT_DISABLE_DMABUF_RENDERER 1)
      '';
    });
  };

  nix.settings = {
    secret-key-files = [
      # TODO put in sops
      "/etc/nix/homelab-builder-nixbox-signing-key.sec"
    ];
    substituters = [
      "https://cache.lantian.pub/lantian"
      "https://cache.nixos-cuda.org"
    ];
    trusted-public-keys = [
      "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    ];
  };

  boot = {
    binfmt.emulatedSystems = [ "aarch64-linux" ];
    kernelPackages = pkgs.cachyosKernels.linuxPackages-cachyos-latest;
    kernelParams = [ "kvm_amd.avic=1" ];

    # Load AMD KVM on every boot. The firmware must expose the CPU's SVM
    # feature; when it does, udev creates /dev/kvm for the kvm group.
    kernelModules = [ "kvm-amd" ];
  };

  # Permit the unprivileged local devbox runner to use hardware-accelerated
  # KVM without granting it libvirt or root access.
  users.users.alex.extraGroups = [ "kvm" ];

  networking.hostName = "nixbox"; # Define your hostname.

  networking.extraHosts = ''
    192.168.0.20 nixpad
  '';

  fileSystems."/mnt/music" = {
    device = "//nixpad/music";
    fsType = "cifs";
    options = [
      "guest"
      "ro"
      "x-systemd.automount"
      "noauto"
      "nofail"
      "x-systemd.idle-timeout=5min"
      "uid=1000"
      "gid=100"
      "file_mode=0444"
      "dir_mode=0555"
      "vers=3.0"
    ];
  };

  fileSystems."/mnt/media" =
    let
      credentialsFile = "/run/secrets/nixpad-samba";
    in
    {
      device = "//nixpad/media";
      fsType = "cifs";
      options = [
        "credentials=${credentialsFile}"
        "uid=1000"
        "gid=100"
        "vers=3.1.1"
        "x-systemd.automount"
        "noauto"
      ];
    };

  system.activationScripts.nixpad-samba-credentials.text =
    let
      samba-pw = lib.removeSuffix "\n" (builtins.readFile ../../secrets/samba-pw);
    in
    ''
      install -d -m 0755 /run/secrets
      umask 077
      {
        printf '%s\n' ${lib.escapeShellArg "username=alex"}
        printf '%s\n' ${lib.escapeShellArg "password=${samba-pw}"}
      } > /run/secrets/nixpad-samba
      chmod 0600 /run/secrets/nixpad-samba
    '';

  networking.interfaces.enp42s0.useDHCP = true;
  networking.interfaces.wlp4s0.useDHCP = true;

  nixpkgs.config.allowUnfreePredicate =
    pkg:
    let
      name = lib.getName pkg;
    in
    builtins.elem name [
      "steam"
      "todoist-electron"
      "discord"
      "discord-unwrapped"
      "docker-sbx"
    ]
    || lib.hasPrefix "steam-" name
    || lib.hasPrefix "nvidia-" name
    || lib.hasPrefix "cuda-" name
    || lib.hasPrefix "cuda_" name
    || lib.hasPrefix "lib" name;

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  hardware.nvidia = {
    modesetting.enable = true;

    powerManagement = {
      enable = false;
      finegrained = false;
    };

    open = false;

    nvidiaSettings = true;

    package = config.boot.kernelPackages.nvidiaPackages.production;
  };

  services.xserver = {
    enable = true;
    videoDrivers = [ "nvidia" ];
    displayManager.lightdm = {
      background = ../../../media/BLACK_VII_desktop-3.jpg;
      greeters.gtk = {
        enable = true;
        theme = {
          package = pkgs.orchis-theme;
          name = "Orchis-Purple-Dark";
        };
      };
    };

    # screenSection = ''
    #   Option "MetaModes" "nvidia-auto-select +0+0 { ForceFullCompositionPipeline = On }"
    # '';
  };

  # security.pam.services.lightdm.enableGnomeKeyring = true;

  services.picom = {
    enable = true;
    vSync = true;
    # Keep a synchronised compositor in the presentation path.  Unredirecting
    # fullscreen windows lets games bypass Picom's VSync and tear under X11.
    # NVIDIA's GLX backend also needs the X Sync fence for reliable ordering.
    backend = "glx";
    settings = {
      unredir-if-possible = false;
      xrender-sync-fence = true;
    };
  };

  programs.gamemode.enable = true;

  programs.gamescope = {
    enable = true;
    # Steam's bubblewrap sandbox refuses to start beneath a gamescope binary
    # carrying file capabilities ("Unexpected capabilities but not setuid").
    capSysNice = false;
    # Native 1440p presentation at a fixed 60 Hz.  These are defaults, so a
    # game's Steam launch options only need: gamescope -f -- %command%
    args = [
      "-w"
      "2560"
      "-h"
      "1440"
      "-W"
      "2560"
      "-H"
      "1440"
      "-r"
      "60"
    ];
  };

  programs.steam = {
    enable = true;
    # package = pkgs.unstable.steam;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = false;
    localNetworkGameTransfers.openFirewall = true;
    protontricks.enable = true;
    gamescopeSession.enable = true;
    extraCompatPackages = with pkgs.unstable; [
      proton-ge-bin
    ];
  };

  services.sunshine = {
    enable = true;
    autoStart = false;
    capSysAdmin = true;
    openFirewall = true;
  };

  # Let the keyboard/mouse USB path wake the machine.  Udev reapplies this
  # whenever the USB switch reconnects it, avoiding unstable USB port paths.
  services.udev.extraRules = ''
    # USB Hub: Allow wakeup
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="05e3", ATTR{idProduct}=="0610", ATTR{power/wakeup}="enabled"
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="04d9", ATTR{idProduct}=="0141", ATTR{power/wakeup}="enabled"
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="046d", ATTR{idProduct}=="c52b", ATTR{power/wakeup}="enabled"

    # Ignore the DS4 touchpad as a desktop pointer; Steam Input can still use it.
    # The name belongs to the parent input device, so match it with ATTRS.
    ACTION=="add|change", SUBSYSTEM=="input", KERNEL=="event[0-9]*", ATTRS{name}=="Sony Computer Entertainment Wireless Controller Touchpad", ENV{LIBINPUT_IGNORE_DEVICE}="1"
    ACTION=="add|change", SUBSYSTEM=="input", KERNEL=="event[0-9]*", ATTRS{name}=="Sony Interactive Entertainment Wireless Controller Touchpad", ENV{LIBINPUT_IGNORE_DEVICE}="1"
  '';

  services.flatpak.enable = true;

  programs.dconf = {
    enable = true;
    profiles.user.databases = [
      {
        settings."org/gnome/desktop/interface" = {
          gtk-theme = "Orchis-Purple-Dark";
          color-scheme = "prefer-dark";
        };
      }
    ];
  };

  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    config.common = {
      default = [ "gtk" ];
      "org.freedesktop.impl.portal.Settings" = [ "gtk" ];
    };
  };

  xdg.mime = {
    defaultApplications = {
      "inode/directory" = [ "org.gnome.Nautilus.desktop" ];
    };
  };
}
