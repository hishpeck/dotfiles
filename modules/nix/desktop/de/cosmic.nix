{ pkgs, ... }:

{
  services.desktopManager.cosmic.enable = true;
  services.displayManager.cosmic-greeter.enable = true;

  environment.cosmic.excludePackages =
    [ pkgs.cosmic-term pkgs.cosmic-player pkgs.cosmic-edit pkgs.cosmic-reader ];

  services.gnome.gnome-keyring.enable = true;
  services.system76-scheduler = {
    enable = true;
    # Its sound-server profile re-nices PipeWire's threads, which resets the
    # SCHED_FIFO priority rtkit grants the audio data-loop back to SCHED_OTHER.
    # Under heavy CPU load (long compiles) audio then xruns and sounds robotic.
    # Leave the audio daemons to rtkit.
    exceptions = [ "pipewire" "pipewire-pulse" "wireplumber" ];
  };

  services.dbus.enable = true;

  nixpkgs.overlays = [
    # COSMIC Files hardcodes nfs/nfs4 as "remote" (src/item/fs_kind.rs since 1.12; src/tab.rs before) and never
    # thumbnails remote files — no setting for it (pop-os/cosmic-files#1150). Our
    # only NFS mounts are the Pi disks on the LAN, fast enough to thumbnail, so
    # treat NFS as local. Builds cosmic-files from source; --replace-fail breaks
    # the build loudly if upstream changes that line. Drop once #1150 adds a setting.
    (final: prev: {
      cosmic-files = prev.cosmic-files.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace src/item/fs_kind.rs \
            --replace-fail '"nfs" | "nfs4" => FsKind::Remote' '"nfs" | "nfs4" => FsKind::Local'
        '';
      });
    })

    # Auto-grant input-only RemoteDesktop sessions requested by Xwayland.
    # cosmic-comp starts Xwayland with -enable-ei-portal, so any XTest input (Steam
    # controller-as-mouse) pops "Unknown Application wants to remotely control this
    # device" each time; Xwayland never persists it and COSMIC has no allowlist.
    # Screen-sharing requests still prompt.
    (final: prev: {
      xdg-desktop-portal-cosmic = prev.xdg-desktop-portal-cosmic.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./xwayland-remote-desktop-autogrant.patch ];
      });
    })
  ];

  xdg.portal = {
    enable = true;

    extraPortals =
      [ pkgs.xdg-desktop-portal-cosmic pkgs.xdg-desktop-portal-gtk ];

    config.common.default = [ "cosmic" ];
  };

  environment.pathsToLink = [ "/share/thumbnailers" ];

  environment.systemPackages = [
    pkgs.cutecosmic
    pkgs.ffmpegthumbnailer # video thumbnails in COSMIC Files
    (pkgs.callPackage ../../../../custom-apps/cosmic-ext-applet-minimon { })
    (pkgs.callPackage ../../../../custom-apps/cosmic-ext-applet-privacy-indicator { })
    (pkgs.callPackage ../../../../custom-apps/cosmic-media-now-playing-applet { })
    (pkgs.callPackage ../../../../custom-apps/cosmic-ext-whether { })
  ];
}
