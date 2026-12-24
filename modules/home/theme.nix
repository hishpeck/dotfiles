{ pkgs, inputs, osConfig ? null, ... }:
let
  inherit (import ../theme-values.nix) flavor accent;
  upstreamSources = inputs.catppuccin.packages.${pkgs.stdenv.hostPlatform.system};
in
{
  imports = [ ./desktop/cosmic-theme.nix ];
  stylix = {
    enable = true;
    # Stylix's master tracks nixos-unstable but its release label still says
    # 26.11 while unstable Home Manager is 27.05, so the check warns on every
    # build. Re-enable if we ever pin a stable nixpkgs/HM release.
    enableReleaseChecks = false;
    image = ../../wallpapers/autumn.jpg;
    base16Scheme = "${pkgs.base16-schemes}/share/themes/catppuccin-${flavor}.yaml";
    targets = {
      # Not used; Stylix's river module still sets the option Home Manager renamed
      # to river-classic, which warns on every build.
      river.enable = false;
      neovim.enable = false;
      gtk.enable = false;
      yazi.enable = false;
      swaync.enable = false;
      bat.enable = false;
      kitty.enable = false;
      tmux.enable = false;
      fzf.enable = false;
      btop.enable = false;
      kde.enable = false;
      qt.enable = false;
      vicinae.enable = false;
      rofi.enable = false; # unused; still sets the renamed programs.rofi.font
    };

    cursor = {
      package = pkgs.bibata-cursors;
      name = "Bibata-Modern-Ice";
      size = 24;
    };

    fonts = {
      sansSerif = {
        package = pkgs.lato;
        name = "Lato";
      };
      monospace = {
        package = pkgs.nerd-fonts.fira-code;
        name = "FiraCode Nerd Font";
      };
    };
  };

  catppuccin = {
    enable = true;
    autoEnable = true;
    # On NixOS hosts the NixOS catppuccin module already adds the cache to the
    # system nix.conf. The HM option writes extra-trusted-public-keys to the user
    # nix.conf, which an untrusted user can't set, so every nix command warned
    # "ignoring the client-specified setting 'trusted-public-keys'".
    cache.enable = osConfig == null;
    inherit flavor accent;

    # Prebuilt ports from catppuccin's pinned nixpkgs (what catppuccin.cachix serves);
    # the default builds them against our nixpkgs, recompiling whiskers on every update.
    sources = upstreamSources;

    chromium.enable = true;
    lazygit.enable = true;
    btop.enable = true;
    kitty.enable = false;
    nvim.enable = false;
    tmux.enable = true;
    bat.enable = true;
    fzf.enable = true;
    # Off: the port hard-codes one flavor's colors (incl. the background), so
    # yazi ignored kitty's light/dark switch. cli/yazi.nix picks latte/mocha
    # from the terminal background instead.
    yazi.enable = false;
    zsh-syntax-highlighting.enable = true;
    opencode.enable = true;
  };
}
