{ pkgs, ... }: {
  imports = [
    ../../modules/home/cli/default.nix
    ../../modules/home/gui/default.nix
    ../../modules/home/private.nix
  ];

  # 4K at 200% + 1080p at 100%: native-resolution Xwayland so games see real 4K.
  cosmic.descaleXwayland = true;

  xresources.properties = {
    "Xft.dpi" = 192;
  };

  home.stateVersion = "24.05";
}
