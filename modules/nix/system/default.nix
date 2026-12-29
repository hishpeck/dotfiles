{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:
let
  inherit (import ../../theme-values.nix) flavor accent;

  nixosCatppuccinPlymouth = pkgs.runCommand "nixos-catppuccin-plymouth" { } ''
        theme=$out/share/plymouth/themes/nixos-catppuccin
        mkdir -p $theme
        # Ship the spinner images inside this theme. Pointing ImageDir at the
        # nixos-bgrt package instead breaks in the initrd: NixOS only copies
        # this theme's own dir there, so the boot splash had no images and
        # drew nothing (shutdown worked since the full store is mounted then).
        cp ${pkgs.nixos-bgrt-plymouth}/share/plymouth/themes/nixos-bgrt/images/* $theme/
        cat > $theme/nixos-catppuccin.plymouth << EOF
    [Plymouth Theme]
    Name=NixOS Catppuccin
    Description=NixOS spinner under the firmware logo on boot, on Catppuccin Mocha at shutdown
    ModuleName=two-step

    [two-step]
    Font=Cantarell 20
    ImageDir=$out/share/plymouth/themes/nixos-catppuccin
    # Position is shared by all modes (two-step has no per-mode alignment), so
    # sit low enough to clear the vendor logo on boot.
    HorizontalAlignment=.5
    VerticalAlignment=.8
    Transition=none
    TransitionDuration=0.0
    BackgroundStartColor=0x1e1e2e
    BackgroundEndColor=0x1e1e2e
    ProgressBarBackgroundColor=0x45475a
    ProgressBarForegroundColor=0xfab387
    MessageBelowAnimation=true

    # UseFirmwareBackground is only read from these per-mode sections. On boot
    # it keeps the BIOS vendor logo (on black, which two-step forces) with the
    # spinner underneath, Windows-style; shutdown/reboot use the colors above.
    [boot-up]
    UseEndAnimation=false
    UseFirmwareBackground=true

    [shutdown]
    UseEndAnimation=false
    UseFirmwareBackground=false

    [reboot]
    UseEndAnimation=false
    UseFirmwareBackground=false
    EOF
  '';
in
{
  imports = [ ./disk-health.nix ];

  nixpkgs.config.allowUnfree = true;

  nix.settings = {
    max-substitution-jobs = 128; # Default is 16
    http-connections = 128; # Default is 25
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    auto-optimise-store = true;
    substituters = [
      "https://cache.nixos.org/"
      "https://cosmic.cachix.org/"
      "https://hishpeck.cachix.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "cosmic.cachix.org-1:D7qyvniWny9W6jnP799Aunmdfn35p0qT3Y6E3n5M9f4="
      "hishpeck.cachix.org-1:mZfdMDcOQs9JIpXeT0T/F0DgAXaaTVYblSXFnIr9y7E="
    ];
  };

  # Keep the 5 newest system + Home Manager generations; nh clean also
  # covers per-user profiles, which nix.gc doesn't.
  programs.nh = {
    enable = true;
    clean = {
      enable = true;
      dates = "weekly";
      extraArgs = "--keep 5";
    };
  };

  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 16384;
    }
  ];

  boot.kernel.sysctl = {
    "vm.swappiness" = 10;
  };

  # BFQ on spinning disks: COSMIC Files copies many files in parallel, and
  # under mq-deadline that seek-thrashes an HDD so badly that any other read
  # from it (opening one file) hangs behind the copy. BFQ shares the disk per
  # process so interactive reads still get served. SSD/NVMe keep their default.
  boot.kernelModules = [ "bfq" ];
  services.udev.extraRules = ''
    ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/scheduler}="bfq"
  '';

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Experimental = true;
      };
    };
  };
  services.blueman.enable = true;

  networking.networkmanager.enable = true;

  # Default 5s is too short for COSMIC's session manager to ask apps (esp.
  # the browser) to close gracefully before logind SIGKILLs them, which is
  # what causes "session not closed properly" warnings on next launch.
  services.logind.settings.Login.InhibitDelayMaxSec = 20;

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    settings.publish = {
      disable-publishing = false;
      disable-user-service-publishing = false;
      publish-addresses = true;
      publish-domain = true;
      publish-hinfo = true;
      publish-workstation = true;
    };
  };

  time.timeZone = "Europe/Warsaw";

  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "pl_PL.UTF-8";
    LC_IDENTIFICATION = "pl_PL.UTF-8";
    LC_MEASUREMENT = "pl_PL.UTF-8";
    LC_MONETARY = "pl_PL.UTF-8";
    LC_NAME = "pl_PL.UTF-8";
    LC_NUMERIC = "pl_PL.UTF-8";
    LC_PAPER = "pl_PL.UTF-8";
    LC_TELEPHONE = "pl_PL.UTF-8";
    LC_TIME = "pl_PL.UTF-8";
  };

  users.users.ac = {
    isNormalUser = true;
    description = "ac";
    extraGroups = [
      "networkmanager"
      "wheel"
      "docker"
      "video"
      "render"
      "uinput"
    ];
    shell = pkgs.zsh;
  };

  # Lets vicinae's input-server helper inject keystrokes (paste emoji/clipboard
  # entries directly instead of just copying) via /dev/uinput — grants the
  # `uinput` group access to it, no setcap/capabilities needed.
  hardware.uinput.enable = true;

  programs.zsh.enable = true;

  virtualisation.docker.enable = true;

  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # No jack.enable: deprecated (sets a global LD_LIBRARY_PATH to pipewire-jack,
    # which leaked into Steam/games). Nothing here uses JACK; for a JACK app run
    # it under `pw-jack` from pkgs.pipewire.jack instead.

    # Echo canceller (WebRTC AEC): subtracts whatever the default output is
    # playing from the default input. Neither end has a fixed target, so both
    # follow the system defaults. Runs before RNNoise because noise
    # suppression distorts the echo and makes it harder to match; WebRTC's own
    # suppression is off for the same reason. monitor.mode listens to the
    # default sink instead of adding a virtual sink apps would have to use.
    extraConfig.pipewire."91-echo-cancel" = {
      "context.modules" = [
        {
          name = "libpipewire-module-echo-cancel";
          args = {
            "monitor.mode" = true;
            "library.name" = "aec/libspa-aec-webrtc";
            "aec.args" = {
              "webrtc.noise_suppression" = false;
              "webrtc.transient_suppression" = false;
              "webrtc.gain_control" = false;
            };
            "audio.channels" = 1;
            "audio.position" = [ "MONO" ];
            "source.props" = {
              "node.name" = "echo_cancel_source";
              "node.description" = "Echo Canceling Mic";
            };
          };
        }
      ];
    };

    # The echo canceller ties mic and speakers into one graph, clocked by the
    # device with the highest priority.driver — by default the mic, even when
    # only playing sound. A mic that fails to start (e.g. USB glitch at boot)
    # then freezes all playback, and browser video with it. Let outputs win
    # instead; priority.session is untouched, so default devices don't change.
    wireplumber.extraConfig."52-output-clock"."monitor.alsa.rules" = [
      {
        matches = [ { "node.name" = "~alsa_output.*"; } ];
        actions.update-props."priority.driver" = 3000;
      }
    ];

    # RNNoise-based "Noise Canceling Mic" virtual source, fed by the echo
    # canceller above, which follows whatever the system default input is —
    # switching mics (e.g. laptop lid mic vs a headset) needs no config
    # change. Point communication apps at this device instead of the raw mic
    # and turn off their own echo cancellation/noise suppression.
    extraConfig.pipewire."92-rnnoise" = {
      "context.modules" = [
        {
          name = "libpipewire-module-filter-chain";
          args = {
            "node.description" = "Noise Canceling Mic";
            "media.name" = "Noise Canceling Mic";
            "filter.graph" = {
              nodes = [
                {
                  type = "ladspa";
                  name = "rnnoise";
                  plugin = "${pkgs.rnnoise-plugin}/lib/ladspa/librnnoise_ladspa.so";
                  label = "noise_suppressor_mono";
                  control = {
                    "VAD Threshold (%)" = 50.0;
                  };
                }
              ];
            };
            "audio.channels" = 1;
            "audio.position" = [ "MONO" ];
            "capture.props" = {
              "node.name" = "capture.rnnoise_source";
              "target.object" = "echo_cancel_source";
              "node.passive" = true;
              "audio.rate" = 48000;
            };
            "playback.props" = {
              "node.name" = "rnnoise_source";
              "media.class" = "Audio/Source";
              "audio.rate" = 48000;
            };
          };
        }
      ];
    };
  };

  # Restarting these on switch drops every app's audio/mic connection;
  # pick up PipeWire changes on next login/reboot instead.
  systemd.user.services.pipewire.restartIfChanged = false;
  systemd.user.services.pipewire-pulse.restartIfChanged = false;
  systemd.user.services.wireplumber.restartIfChanged = false;

  # Auto-mount removable media
  # services.udisks2.enable = true;

  environment.variables = {
    NIXOS_OZONE_WL = "1";
    NH_FLAKE = "$HOME/dotfiles";
    NIXPKGS_ALLOW_UNFREE = "1";
  };

  environment.systemPackages = with pkgs; [
    vim
    wget
    curl
    git
    home-manager
    nps
    cachix
    nix-output-monitor
    nvd
  ];

  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = 5;
  };
  boot.loader.timeout = 0;

  # Silent boot: keep kernel/udev/systemd chatter off the console so it
  # doesn't draw white text over (or instead of) the Plymouth splash.
  boot.consoleLogLevel = 3;
  boot.kernelParams = [
    "quiet"
    "splash"
    "rd.udev.log_level=3"
    "udev.log_priority=3"
    "rd.systemd.show_status=auto"
  ];
  boot.plymouth = {
    enable = true;
    theme = "nixos-catppuccin";
    themePackages = [ nixosCatppuccinPlymouth ];
  };

  catppuccin = {
    enable = true;
    autoEnable = false;
    inherit flavor accent;
    limine.enable = true;
    sources = inputs.catppuccin.packages.${pkgs.stdenv.hostPlatform.system};
    cache.enable = true;
  };
}
