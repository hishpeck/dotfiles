{ pkgs, ... }:

let
  version = "8.0.8";
  pname = "lycheeslicer";

  src = pkgs.fetchurl {
    url = "https://mango-lychee.nyc3.cdn.digitaloceanspaces.com/LycheeSlicer-${version}-linux-x86_64.AppImage";
    hash = "sha256-TkKWMQ6OMfdjTHOXEohitqMun3jAo9pYHVpzyPhSV6k=";
  };

  appimageContents = pkgs.appimageTools.extract { inherit pname version src; };

  # Lychee regenerates this on every start (OAuth login callback) with Exec=
  # pointing at the unwrapped binary, which can't run outside the FHS env.
  urlHandler = pkgs.writeText "lycheeslicer-url-handler.desktop" ''
    [Desktop Entry]
    Type=Application
    Name=LycheeSlicer URL Handler
    Exec=lycheeslicer %u
    StartupNotify=false
    Terminal=false
    NoDisplay=true
    MimeType=x-scheme-handler/lycheeslicer;
  '';

  # "Reveal in explorer" waits for xdg-open to exit, and xdg-utils' generic mode
  # (COSMIC isn't a recognised DE) runs the file manager in the foreground, so
  # Lychee hangs until it closes. Detach it so xdg-open returns immediately.
  xdgOpenDetached = pkgs.lib.hiPrio (
    pkgs.writeShellScriptBin "xdg-open" ''
      exec ${pkgs.util-linux}/bin/setsid -f ${pkgs.xdg-utils}/bin/xdg-open "$@" >/dev/null 2>&1
    ''
  );
in
pkgs.appimageTools.wrapType2 {
  inherit pname version src;

  extraPkgs =
    pkgs: with pkgs; [
      libxshmfence
      wayland
      wayland-protocols
      xdgOpenDetached
    ];

  extraPreBwrapCmds = ''
    # Install the URL handler read-only, so Lychee can't overwrite it with a broken one.
    handler="$HOME/.local/share/applications/lycheeslicer-url-handler.desktop"
    ${pkgs.coreutils}/bin/rm -f "$handler"
    ${pkgs.coreutils}/bin/install -Dm444 ${urlHandler} "$handler"

    # The license check reads the machine UUID only from /var/lib/dbus/machine-id,
    # which NixOS doesn't have. The host /var is bind-mounted, so bwrap can't add it
    # there: put a tmpfs over /var/lib, rebind the host entries and add machine-id.
    varlib_mounts=(--tmpfs /var/lib)
    for d in /var/lib/*; do
      [[ $d == /var/lib/dbus ]] || varlib_mounts+=(--bind "$d" "$d")
    done
    varlib_mounts+=(--ro-bind /etc/machine-id /var/lib/dbus/machine-id)
  '';

  extraBwrapArgs = [ "\"\${varlib_mounts[@]}\"" ];

  extraInstallCommands = ''
    install -m 444 -D ${appimageContents}/usr/share/icons/hicolor/scalable/apps/LycheeSlicer.svg \
      $out/share/icons/hicolor/scalable/apps/lycheeslicer.svg
  '';
}
