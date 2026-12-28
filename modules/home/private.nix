{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:

let
  steam = pkgs.steam.override {
    extraEnv = {
      # GE-Proton is kept as a fallback (protonfixes, extra codecs); prebuilt, so
      # it costs no build time. PROTON_ENABLE_WAYLAND only affects GE (Valve's
      # Proton ignores it). It's no longer needed for 4K now that ac-main-pc uses
      # cosmic.descaleXwayland, but is harmless and GE's overlay works under it.
      STEAM_EXTRA_COMPAT_TOOLS_PATHS = "${pkgs.proton-ge-bin.steamcompattool}";
      PROTON_ENABLE_WAYLAND = "1";
      # pressure-vessel only imports GBM backends it can find via this var; NixOS
      # keeps dri_gbm.so in /run/opengl-driver/lib/gbm, not next to libgbm. Without
      # it Remote Play's PipeWire capture can't create a GBM device, falls back to
      # CPU-copying every frame (dmabuf: 0, ~17ms/frame) and streams at ~30fps.
      GBM_BACKENDS_PATH = "/run/opengl-driver/lib/gbm";
    };
    # TEST: Remote Play from the desktop session, to compare with TV mode
    extraArgs = "-pipewire";
  };

  # "TV mode": Steam (gamepad UI) inside a *headless* gamescope, for Steam Link on
  # the TV. Desktop Remote Play on COSMIC streams only Steam's active window, so the
  # Steam-button sidebar shows as a narrow strip (steam-for-linux#11828/#13657).
  # Inside gamescope Steam streams gamescope's composited output instead, with no
  # portal prompts. Headless because nested gamescope on the 200%-scaled 4K monitor
  # renders at 3840x2160 and Steam then captures only its top-left 1080p quarter
  # (steam-for-linux#13885). Steam allows one client per user, so this swaps
  # desktop Steam out and back in. Runs as the transient `steam-tv` user unit so
  # it doesn't die with vicinae.service, which launches it. `-pipewire` (Remote
  # Play's PipeWire capture) is passed only here: on desktop Steam it made Steam
  # request a portal screen-cast session on every start, and desktop streaming
  # isn't used. Leave TV mode with
  # `steam-tv stop` (vicinae: Exit Steam TV Mode): Big Picture's "Switch to
  # Desktop" just hangs, since outside SteamOS Steam never calls
  # steamos-session-select (verified with a logging stub), and its Restart /
  # Shut Down entries act on the real PC.
  steamTv = pkgs.writeShellApplication {
    name = "steam-tv";
    runtimeInputs = with pkgs; [ coreutils procps systemd ];
    text = ''
      unit=steam-tv

      wait_for_steam_exit() {
        for _ in $(seq 60); do
          pgrep -u "$USER" -x steam >/dev/null || return 0
          sleep 0.5
        done
        return 1
      }

      case "''${1:-}" in
        start)
          if systemctl --user -q is-active "$unit"; then
            echo "Steam TV mode is already running"; exit 0
          fi
          if pgrep -u "$USER" -x steam >/dev/null; then
            ${steam}/bin/steam -shutdown >/dev/null 2>&1 || true
            wait_for_steam_exit || { echo "Desktop Steam didn't quit, TV mode not started"; exit 1; }
          fi
          systemd-run --user --quiet --collect --unit="$unit" \
            --property=ExecStopPost="$(readlink -f "$0") relaunch-desktop" \
            -- ${pkgs.gamescope}/bin/gamescope --backend headless \
              -w 1920 -h 1080 -W 1920 -H 1080 -e -- ${steam}/bin/steam -pipewire -gamepadui
          echo "Steam TV mode started, connect from Steam Link"
          ;;
        stop)
          if ! systemctl --user -q is-active "$unit"; then
            echo "Steam TV mode isn't running"; exit 0
          fi
          # Not `steam -shutdown`: inside gamescope's gamepad UI steam.sh restarts
          # Steam whenever it quits. Stopping the unit ends gamescope and Steam
          # together; ExecStopPost then relaunches desktop Steam.
          systemctl --user --no-block stop "$unit"
          echo "Steam TV mode stopping, desktop Steam will start shortly"
          ;;
        relaunch-desktop)
          # Runs as ExecStopPost; its own transient unit so desktop Steam outlives
          # steam-tv. Named app-*.service so it lands in app.slice like a normal app.
          wait_for_steam_exit || true
          systemd-run --user --quiet --collect --slice=app.slice \
            --unit="app-steam@$(date +%s)" -- ${steam}/bin/steam
          ;;
        *)
          echo "usage: steam-tv start|stop" >&2; exit 2
          ;;
      esac
    '';
  };

  vicinaeScript = title: icon: keywords: arg: ''
    #!${pkgs.runtimeShell}
    # @vicinae.schemaVersion 1
    # @vicinae.title ${title}
    # @vicinae.mode compact
    # @vicinae.icon ${icon}
    # @vicinae.keywords ${builtins.toJSON keywords}
    exec ${steamTv}/bin/steam-tv ${arg}
  '';
in
{
  home.packages = with pkgs; [
    telegram-desktop
    discord
    steam
    steamTv
    blender
    freecad
    (pkgs.callPackage ../../custom-apps/lychee-slicer/default.nix { })
    (pkgs.callPackage ../../custom-apps/uvtools/default.nix { })
    (pkgs.callPackage ../../custom-apps/bambu-studio/default.nix { })
    (pkgs.callPackage ../../custom-apps/patreon-dl-gui/default.nix { })
    fstl
    obsidian
    exiftool
    f3d
    shared-mime-info
    desktop-file-utils
    ncdu
    inputs.antigravity-nix.packages.${pkgs.stdenv.hostPlatform.system}.google-antigravity-cli
    vlc
    prismlauncher
    gamescope
  ];

  xdg.desktopEntries.nvim-kitty = {
    name = "Neovim";
    genericName = "Text Editor";
    exec = "kitty -e nvim %F";
    terminal = false;
    categories = [
      "Utility"
      "TextEditor"
      "Development"
    ];
    mimeType = [
      "text/plain"
      "text/english"
      "text/x-makefile"
      "text/x-c++hdr"
      "text/x-c++src"
      "text/x-chdr"
      "text/x-csrc"
      "text/x-java"
      "text/x-pascal"
      "text/x-tcl"
      "text/x-tex"
      "application/x-shellscript"
      "text/x-c"
      "text/x-c++"
    ];
  };

  xdg.desktopEntries.fstl = {
    name = "fstl";
    genericName = "Fast STL Viewer";
    comment = "Ultra-fast viewer for 3D STL files";
    exec = "fstl %f"; # The %f tells the file manager to pass the file path
    terminal = false;
    categories = [
      "Graphics"
      "3DGraphics"
      "Viewer"
    ];
    mimeType = [
      "model/stl"
      "application/vnd.ms-pki.stl"
      "application/sla"
      "application/x-navistyle"
    ];
  };

  xdg.desktopEntries.lychee-slicer = {
    name = "Lychee Slicer";
    genericName = "3D Slicer";
    comment = "Lychee Slicer for resin 3D printing";
    exec = "lycheeslicer %U";
    terminal = false;
    icon = "lycheeslicer";
    categories = [
      "Graphics"
      "3DGraphics"
      "Engineering"
    ];
    mimeType = [
      "application/x-lychee-slicer" # .lys files
      "model/stl"
      "application/vnd.ms-pki.stl"
      "application/sla"
      "application/x-navistyle"
      "x-scheme-handler/lycheeslicer" # OAuth login callback
    ];
  };

  xdg.desktopEntries.bambu-studio = {
    name = "Bambu Studio";
    genericName = "3D Printing Software";
    comment = "A cutting-edge, feature-rich slicing software";
    exec = "bambu-studio %U";
    terminal = false;
    icon = "bambu-studio";
    categories = [
      "Graphics"
      "3DGraphics"
      "Engineering"
    ];
    mimeType = [
      "model/stl"
      "model/3mf"
      "application/vnd.ms-pki.stl"
      "application/vnd.ms-3mfdocument"
      "application/prs.wavefront-obj"
      "application/x-amf"
      "application/sla"
      "application/x-navistyle"
      "x-scheme-handler/bambustudio" # MakerWorld "Open in Bambu Studio"
      "x-scheme-handler/bambustudioopen" # MakerWorld "Open in Bambu Studio"
    ];
  };

  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      # STL files - fstl is default, but all three listed so handlr selector works
      "model/stl" = [
        "fstl.desktop"
        "lychee-slicer.desktop"
        "bambu-studio.desktop"
      ];
      "application/vnd.ms-pki.stl" = [
        "fstl.desktop"
        "lychee-slicer.desktop"
        "bambu-studio.desktop"
      ];
      "application/sla" = [
        "fstl.desktop"
        "lychee-slicer.desktop"
        "bambu-studio.desktop"
      ];
      "application/x-navistyle" = [
        "fstl.desktop"
        "lychee-slicer.desktop"
        "bambu-studio.desktop"
      ];

      # Lychee Slicer files
      "application/x-lychee-slicer" = "lychee-slicer.desktop";

      # Lychee Slicer OAuth login callback
      "x-scheme-handler/lycheeslicer" = "lychee-slicer.desktop";

      # MakerWorld "Open in Bambu Studio"
      "x-scheme-handler/bambustudio" = "bambu-studio.desktop";
      "x-scheme-handler/bambustudioopen" = "bambu-studio.desktop";

      # UVTools files
      "application/x-cxdlpv4" = "uvtools.desktop";

      # Web browser
      "x-scheme-handler/http" = "google-chrome.desktop";
      "x-scheme-handler/https" = "google-chrome.desktop";
      "text/html" = "google-chrome.desktop";
      "application/xhtml+xml" = "google-chrome.desktop";

      # PDF
      "application/pdf" = "google-chrome.desktop";
      "application/x-pdf" = "google-chrome.desktop";

      # File manager
      "inode/directory" = "yazi.desktop";

      # Text editor
      "text/plain" = "nvim-kitty.desktop";

      # Music — VLC
      "audio/mpeg" = "vlc.desktop";
      "audio/ogg" = "vlc.desktop";
      "audio/flac" = "vlc.desktop";
      "audio/x-flac" = "vlc.desktop";
      "audio/wav" = "vlc.desktop";
      "audio/x-wav" = "vlc.desktop";
      "audio/aac" = "vlc.desktop";
      "audio/mp4" = "vlc.desktop";
      "audio/x-m4a" = "vlc.desktop";
      "audio/opus" = "vlc.desktop";
      "audio/x-vorbis+ogg" = "vlc.desktop";
      "audio/x-opus+ogg" = "vlc.desktop";
      "audio/webm" = "vlc.desktop";
      "audio/x-pn-realaudio" = "vlc.desktop";

      # Video — VLC
      "video/mp4" = "vlc.desktop";
      "video/x-matroska" = "vlc.desktop";
      "video/mpeg" = "vlc.desktop";
      "video/webm" = "vlc.desktop";
      "video/quicktime" = "vlc.desktop";
      "video/x-msvideo" = "vlc.desktop";
      "video/ogg" = "vlc.desktop";
      "video/x-flv" = "vlc.desktop";
      "video/x-ms-wmv" = "vlc.desktop";
      "video/mp2t" = "vlc.desktop";
      "video/3gpp" = "vlc.desktop";
      "video/3gpp2" = "vlc.desktop";
      "video/x-ogm+ogg" = "vlc.desktop";
      "video/x-theora+ogg" = "vlc.desktop";
      "video/divx" = "vlc.desktop";

      # Photos — COSMIC Viewer
      "image/png" = "com.system76.CosmicViewer.desktop";
      "image/jpeg" = "com.system76.CosmicViewer.desktop";
      "image/gif" = "com.system76.CosmicViewer.desktop";
      "image/webp" = "com.system76.CosmicViewer.desktop";
      "image/bmp" = "com.system76.CosmicViewer.desktop";
      "image/tiff" = "com.system76.CosmicViewer.desktop";
      "image/svg+xml" = "com.system76.CosmicViewer.desktop";
    };

    # Additional associations allow multiple handlers for same file type
    associations.added = {
      "model/stl" = [
        "fstl.desktop"
        "lychee-slicer.desktop"
        "bambu-studio.desktop"
      ];
      "application/vnd.ms-pki.stl" = [
        "fstl.desktop"
        "lychee-slicer.desktop"
        "bambu-studio.desktop"
      ];
      "application/sla" = [
        "fstl.desktop"
        "lychee-slicer.desktop"
        "bambu-studio.desktop"
      ];
      "application/x-navistyle" = [
        "fstl.desktop"
        "lychee-slicer.desktop"
        "bambu-studio.desktop"
      ];
    };
  };

  # Vicinae script commands (~/.local/share/vicinae/scripts) for Steam TV mode.
  xdg.dataFile."vicinae/scripts/steam-tv-start.sh".text =
    vicinaeScript "Start Steam TV Mode" "📺" [ "start tv" "couch" "big picture" "steam link" ] "start";
  xdg.dataFile."vicinae/scripts/steam-tv-stop.sh".text =
    vicinaeScript "Exit Steam TV Mode" "🖥️" [ "exit tv" "stop tv" "desktop steam" ] "stop";

  xdg.dataFile."thumbnailers/f3d.thumbnailer".text = ''
    [Thumbnailer Entry]
    TryExec=${pkgs.f3d}/bin/f3d
    # Added azimuth (left/right) and elevation (up/down) angles for a 45-degree isometric view
    Exec=sh -c '${pkgs.f3d}/bin/f3d --rendering-backend=egl --camera-azimuth-angle=45 --camera-elevation-angle=45 --verbose=quiet --output="$1" --resolution="$2" "$3"' _ %o %s %i
    MimeType=model/stl;application/sla;model/x.stl-binary;model/x.stl-ascii;
  '';

  # Register .lys file extension for Lychee Slicer
  xdg.dataFile."mime/packages/lychee-slicer.xml".text = ''
    <?xml version="1.0" encoding="UTF-8"?>
    <mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
      <mime-type type="application/x-lychee-slicer">
        <comment>Lychee Slicer Project</comment>
        <glob pattern="*.lys"/>
        <icon name="lycheeslicer"/>
      </mime-type>
    </mime-info>
  '';

  # Register .cxdlpv4 file extension for UVTools (Creality/DLP format)
  xdg.dataFile."mime/packages/uvtools-cxdlpv4.xml".text = ''
    <?xml version="1.0" encoding="UTF-8"?>
    <mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
      <mime-type type="application/x-cxdlpv4">
        <comment>Creality DLP File</comment>
        <glob pattern="*.cxdlpv4"/>
        <icon name="uvtools"/>
      </mime-type>
    </mime-info>
  '';

  # Force MIME database update on activation
  home.activation.updateMimeDatabase = config.lib.dag.entryAfter [ "writeBoundary" ] ''
    run ${pkgs.shared-mime-info}/bin/update-mime-database $HOME/.local/share/mime
    run ${pkgs.desktop-file-utils}/bin/update-desktop-database $HOME/.local/share/applications
  '';
}
