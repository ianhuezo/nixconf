# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).

{
  config,
  pkgs,
  inputs,
  ...
}:

{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./stocks-trading.nix
    ./stocks-devshell.nix
    ./crunk-devshell.nix
    ./modules
    ../gaming/proton-ge.nix
    ../gaming/dwproton.nix
    ../gaming/proton-wineland.nix
    ../gaming/dualsense-idle.nix
    ../hardware/dualsense-edge.nix
  ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.kernelPackages = pkgs.linuxPackages_6_18;
  # nvidia_uvm: videoDrivers loads nvidia/modeset/drm but not UVM, so cuInit fails.
  boot.kernelModules = [
    "ntsync"
    "nvidia_uvm"
  ];
  boot.kernelParams = [
    # "video=DP-1:d"
    # "video=DP-2:d"
    # "video=DP-3:d"
  ];
  services.journald.extraConfig = ''
    Storage=persistent
    SystemMaxUse=100M
    MaxRetentionSec=1week
    MaxFileSec=1day
    Compress=yes
  '';
  services.udev.extraRules = ''
    SUBSYSTEM=="character", KERNEL=="ntsync", MODE="0666"
  '';
  boot.loader.efi.canTouchEfiVariables = true;
  boot.tmp.cleanOnBoot = true;
  # boot.loader.grub.enable = true;
  #boot.loader.grub.efiSupport = true;
  #boot.loader.grub.efiInstallAsRemovable = true;
  #boot.loader.efi.efiSysMountPoint = "/";
  # Define on which hard drive you want to install Grub.
  # boot.loader.grub.device = "/dev/sda"; # or "nodev" for efi only
  # boot.loader.grub.device = "/dev/nvme0n1p1";

  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";
  services.printing.enable = true;
  # Enable networking
  networking.wireless.iwd.enable = true;
  networking.wireless.iwd.settings = {
    Settings = {
      AutoConnect = true;
    };
  };
  networking.networkmanager.wifi.backend = "iwd";
  networking.networkmanager.enable = true;
  systemd.services.systemd-networkd.enable = false;

  # Local DNS cache. Previously `systemd.services.systemd-resolved.enable =
  # false`, which left every lookup crossing MoCA -> router -> dnsmasq with
  # nothing in between. The router restarts dnsmasq on DHCPv6 renewal
  # (stop_dnsmasq/start_dnsmasq in its syslog, alongside "failed to create
  # listening socket for ::1"), and during that bounce DNS is simply dead --
  # brief, recurring, and invisible to ping. Caching locally makes those
  # restarts a non-event for names already looked up; fallbackDns covers the
  # rest if the router stops answering entirely.
  #
  # The router stays the primary upstream, so LAN hostnames from its DHCP
  # table still resolve.
  services.resolved = {
    enable = true;
    settings.Resolve = {
      DNSSEC = "false"; # validation adds latency and hard-fails on some ISP resolvers
      FallbackDNS = [
        "1.1.1.1"
        "8.8.8.8"
      ];
    };
  };
  networking.hostName = "joyboy";

  nix.gc = {
    automatic = true;
    options = "--delete-older-than 3d";
  };
  networking.firewall.allowedUDPPorts = [
    67
    68
    57621 # Spotify Connect
    5353 # mDNS for Spotify device discovery
  ];

  #This specifically allows Spotify to find local files from phone sync
  networking.firewall.allowedTCPPorts = [
    57621
    # 27040
    # 27031
    # 27032
    # 27033
    # 27034
    # 27035
    # 27036
  ];
  zramSwap.enable = true;

  programs.dconf.enable = true;

  #enable caching of art urls
  services.gvfs.enable = true;

  # Enable usbmuxd for iPhone connectivity
  services.usbmuxd.enable = true;

  virtualisation.docker = {
    enable = true;
    enableOnBoot = true;
    autoPrune.enable = true;
  };

  # ollama now runs as a per-user service; see nix/home-manager/home.nix.

  # Set your time zone.
  time.timeZone = "America/New_York";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };
  services.sysprof.enable = true;

  # Enable the X11 windowing system.
  # You can disable this if you're only using the Wayland session.
  services.xserver.enable = true;
  system.autoUpgrade = {
    enable = false;
    flake = inputs.self.outPath;
    flags = [
      "--update-input"
      "nixpkgs"
      "--no-write-lock-file"
      "-L" # print build logs
    ];
    dates = "02:00";
    randomizedDelaySec = "45min";
  };
  # Enable the KDE Plasma Desktop Environment.
  services.displayManager.sddm = {
    enable = false;
  };
  #enable greetd instead..
  services.greetd = {
    enable = true;
    settings = rec {
      initial_session = {
        command = "${pkgs.hyprland}/bin/Hyprland";
        user = "ianh";
      };
      default_session = initial_session;
    };
  };
  services.desktopManager.plasma6.enable = false;

  # Enable hyprland
  programs.hyprland = {
    # we use this instead of putting it in systemPackages/users
    enable = true;
    xwayland.enable = true;
  };

  #Enable NVIDIA drivers
  hardware.graphics.enable = true;
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = true;
    powerManagement.finegrained = false;
    open = false;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.latest;
  };

  fonts.packages = with pkgs; [
    meslo-lgs-nf
    jetbrains-mono
    font-awesome
    inter
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
    maple-mono.NF-CN
    nerd-fonts.jetbrains-mono
    geist-font
  ];
  fonts.fontconfig.defaultFonts = {
    sansSerif = [ "Geist" "Noto Sans CJK JP" ];
    monospace = [ "Maple Mono NF CN" ];
    emoji = [ "Noto Color Emoji" ];
  };

  # Enable steam
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    localNetworkGameTransfers.openFirewall = true;
    # fontPackages = [];
  };
  programs.steam.gamescopeSession.enable = true;
  programs.gamemode.enable = true;
  #enable VR?
  services.monado = {
    enable = true;
    defaultRuntime = true; # Register as default OpenXR runtime
  };
  programs.envision.enable = false;
  systemd.user.services.monado.environment = {
    STEAMVR_LH_ENABLE = "1";
    XRT_COMPOSITOR_COMPUTE = "1";
    # WMR_HANDTRACKING = "0";
    U_PACING_COMP_MIN_TIME_MS = "5";
  };

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  hardware.i2c.enable = true;
  services.blueman.enable = true;

  # Enable CUPS to print documents.
  # services.printing.enable = true;

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.extraConfig."51-disable-dualsense-audio" = {
      "monitor.alsa.rules" = [
        {
          matches = [ { "device.name" = "~alsa_card.usb-Sony_Interactive_Entertainment_DualSense.*"; } ];
          actions.update-props."device.disabled" = true;
        }
      ];
    };
    extraConfig.pipewire."99-virtual-mic" = {
      "context.modules" = [
        # Virtual Microphone Output (where your script sends audio)
        {
          name = "libpipewire-module-loopback";
          args = {
            "node.name" = "VirtualMic";
            "node.description" = "Virtual Microphone Output";
            "capture.props" = {
              "media.class" = "Audio/Sink";
              "audio.position" = [
                "FL"
                "FR"
              ];
            };
            "playback.props" = {
              "node.name" = "VirtualMicInput";
              "node.description" = "Virtual Microphone Input";
              "media.class" = "Audio/Source";
              "audio.position" = [
                "FL"
                "FR"
              ];
            };
          };
        }
      ];
    };
    extraConfig.pipewire."99-noise-suppression" = {
      "context.modules" = [
        {
          name = "libpipewire-module-filter-chain";
          args = {
            "node.description" = "Noise Suppressed Microphone";
            "media.name" = "Noise Suppressed Microphone";
            "filter.graph" = {
              nodes = [
                {
                  type = "ladspa";
                  name = "rnnoise";
                  plugin = "${pkgs.rnnoise-plugin}/lib/ladspa/librnnoise_ladspa.so";
                  label = "noise_suppressor_mono";
                  control = {
                    "VAD Threshold (%)" = 50.0;
                    "VAD Grace Period (ms)" = 200;
                    "Retroactive VAD Grace (ms)" = 0;
                  };
                }
              ];
            };
            "capture.props" = {
              "node.name" = "capture.rnnoise_source";
              "node.passive" = true;
              "audio.rate" = 48000;
            };
            "playback.props" = {
              "node.name" = "NoiseSuppressedMic";
              "node.description" = "Noise Suppressed Microphone";
              "media.class" = "Audio/Source";
              "audio.rate" = 48000;
            };
          };
        }
      ];
    }; # If you want to use JACK applications, uncomment this
    #jack.enable = true;

    # use the example session manager (no others are packaged yet so this is enabled by default,
    # no need to redefine it in your config for now)
    #media-session.enable = true;
  };
  services.libinput.mouse.accelPointsMotion = [ 0.0 ];
  services.libinput.mouse.accelPointsFallback = [ 0.0 ];

  # Enable touchpad support (enabled default in most desktopManager).
  # services.xserver.libinput.enable = true;

  #add nix settings
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    cores = 8;
    max-jobs = 2;
  };
  systemd.services.nix-daemon.serviceConfig = {
    MemoryHigh = "18G";
    MemoryMax = "22G";
  };

  # Define a user account. Don't forget to set a password with ‘passwd’.
  nix.settings.trusted-users = [
    "root"
    "ianh"
  ];
  users.users.ianh = {
    isNormalUser = true;
    description = "Ian Huezo";
    uid = 1000;
    extraGroups = [
      "networkmanager"
      "wheel"
      "input"
      "fuse"
      "i2c"
      "docker"
    ];
    packages = with pkgs; [
      #  thunderbird
    ];
    shell = pkgs.zsh;
  };
  systemd.tmpfiles.rules = [
    "d /mnt/storage 0775 ianh users -"
    "Z /mnt/storage 0775 ianh users -"
  ];
  programs.zsh.enable = true;
  # Install firefox.
  programs.firefox.enable = true;
  programs.nix-ld.enable = true;
  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  #set the default shells
  environment.shells = with pkgs; [ zsh ];
  # List packages installed in system profile. To search, run:
  # $ nix search wget
  nixpkgs.overlays = (import ../overlays);
  environment.systemPackages = with pkgs; [
    #  vim # Do not forget to add an editor to edit configuration.nix! The Nano editor is also installed by default.
    #  wget
    ifuse
    libimobiledevice
    liquidctl
    bc
    cava
    fzf
    valgrind
    ripgrep
    libnotify
    inotify-tools
    sysstat
    networkmanagerapplet
    git
    zsh
    nixfmt
    home-manager
    # webcord  # Temporarily disabled - build failing
    gnumake
    gcc
    noisetorch
    protonup-ng
    kitty
    pavucontrol
    dunst
    swaylock-effects
    btop
    hyprshot
    playerctl
    dracula-theme
    dracula-icon-theme
    tela-icon-theme
    inputs.swww.packages.${pkgs.stdenv.hostPlatform.system}.swww
    treefmt
    shfmt
    black
    jq
    prettier
    gimp
    nixfmt
    pulseaudio
    ffmpeg
    (python3.withPackages (
      python-pkgs: with python-pkgs; [
        pkgs.python3Packages.yt-dlp
        eyed3
        pillow
        reportlab
        uv
      ]
    ))
    nodejs
    #wifi hotspot
    hostapd
    dnsmasq
    thunar
    wl-clipboard
    (callPackage ../gaming/poe2/exiled-exchange.nix { }) # for poe2
    (callPackage ../gaming/beyond-all-reason { })
    (callPackage ../packages/graphify { })
    (callPackage ../packages/pi-coding-agent { })
    (callPackage ../packages/oh-my-pi { })
    (callPackage ../packages/note-spectrum { })
    rclone
    yq-go
    ddcutil
    awscli2
  ];
  programs.fuse.userAllowOther = true; # for rclone to function correctly

  systemd.services.rclone-gdrive-mount = {
    # Ensure the service starts after the network is up
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    requires = [ "network-online.target" ];

    # Service configuration
    serviceConfig = {
      Type = "simple";
      ExecStartPre = "/run/current-system/sw/bin/mkdir -p /home/ianh/GoogleDrive"; # Creates folder if didn't exist
      ExecStart = "${pkgs.rclone}/bin/rclone mount --vfs-cache-mode full gdrive: /home/ianh/GoogleDrive"; # Mounts
      ExecStop = "/run/current-system/sw/bin/fusermount -u /home/ianh/GoogleDrive"; # Dismounts
      Restart = "on-failure";
      RestartSec = "10s";
      User = "ianh";
      Group = "users";
      Environment = [ "PATH=/run/wrappers/bin/:$PATH" ]; # Required environments
    };
  };
  programs.thunar = {
    enable = true;
    plugins = with pkgs; [
      thunar-archive-plugin
      thunar-volman
    ];
  };
  services.tumbler.enable = true;
  programs.obs-studio = {
    enable = true;

    # optional Nvidia hardware acceleration
    package = (
      pkgs.obs-studio.override {
        cudaSupport = true;
      }
    );

    plugins = with pkgs.obs-studio-plugins; [
      wlrobs
      obs-backgroundremoval
      obs-pipewire-audio-capture
      obs-vaapi # optional AMD hardware acceleration
      obs-gstreamer
      obs-vkcapture
    ];
  };
  #add git-lfs for vr stuff
  programs.git.enable = true;
  programs.git.lfs.enable = true;
  environment.sessionVariables = {
    WLR_M__HARDWARE_CUROS = "1";
    NIXOS_OZONE_WL = "1";
  };
  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # List services that you want to enable:

  # Enable the OpenSSH daemon.
  # services.openssh.enable = true;

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "24.11"; # Did you read the comment? I can't read :)

}
