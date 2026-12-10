# Dotfiles — Agent Context

NixOS + Home Manager dotfiles for user `ac`. Flake-based. Three named hosts, two generic arch profiles.

## Repository Structure

```
hosts/                        Per-machine configurations
  <hostname>/
    default.nix               NixOS system config — imports nix/ modules
    home.nix                  Home Manager config — imports home/ modules
    hardware-configuration.nix
  aarch64/default.nix         Generic HM-only profile (non-NixOS Linux, aarch64)
  x84_64/default.nix          Generic HM-only profile (non-NixOS Linux, x86_64)

modules/
  nix/                        NixOS (system-level) modules — imported in hosts/*/default.nix
    system/
      default.nix             Base system config: nix settings, boot, networking, pipewire, docker, locale
      amd.nix                 AMD GPU drivers + ROCm
      intel.nix               Intel GPU drivers + kernel params
      laptop.nix              Bluetooth, TLP, libinput, fprintd, fwupd
    gui/
      default.nix             System-level GUI: nix-ld, 1password service + polkit
    desktop/
      de/*.nix                Desktop Environments
      dm/*.nix                Display Managers
      wm/*.nix                Window Managers
    work.nix                  System-level work config

  home/                       Home Manager modules — imported in hosts/*/home.nix
    cli/
      default.nix             Base HM config: git, btop, fzf, lazygit, dev tools (PHP, Node, Rust, Go, Python)
      nvim.nix                Neovim
      tmux.nix                tmux
      yazi.nix                yazi file manager
      zsh.nix                 zsh
    gui/
      default.nix             User-level GUI: fonts, chrome, pavucontrol, udiskie, 1password autostart
      kitty.nix               Kitty terminal emulator config
    desktop/
      launcher/*.nix          Launchers
      shell/*.nix             Desktop shells
    theme.nix                 System wide Stylix + Catppuccin theming (flavor, accent, fonts, cursor)
    desktop/
      cosmic-theme.nix        COSMIC DE appearance — Catppuccin Builder config files (light + dark)
    private.nix               Personal apps: telegram, discord, steam, blender, 3D printing tools
    work.nix                  Work apps: slack, notion
```

## Key Design Decisions

- **`modules/nix/` vs `modules/home/`**: Hard split between NixOS system modules and Home Manager modules. Never mix them. If a domain (e.g. `gui`, `work`) needs both, there are two separate files at the same path under each tree.
- **`nixosHosts` list in `flake.nix`**: Single source of truth for NixOS machines. `nixosConfigurations` is derived from it via `builtins.listToAttrs`. Adding a new NixOS host means adding one entry here only. Non-NixOS generic profiles (`x84_64`, `aarch64`) are added to `homeConfigurations` separately.
- **`niup`** (`pkg-update && nh os switch --update ~/dotfiles`): The only way to apply changes on NixOS machines — rebuilds the full NixOS system including the Home Manager module, and updates all flake inputs. Use `niup` in instructions, never `nix-update`.
- **`nisw`** (`nh os switch ~/dotfiles`): Same as `niup` but without `--update` — keeps `flake.lock` pinned. Use this instead of `niup` when iterating on a broken build, since bumping `nixpkgs` changes the derivation hash of every locally-built package (custom `fetchFromGitHub`-sourced apps in particular) and forces them to rebuild from scratch even if unrelated to the fix.
- **`hms`** (`nh home switch ~/dotfiles`): standalone Home Manager switch — must not be run on NixOS hosts where HM is managed as a NixOS module. `hms-update` also updates flake inputs before switching.

## Package sourcing priority

When adding or updating any app, prefer in this order:

1. **nixpkgs**, if the package is actually substitutable (cached prebuilt binary). Presence in nixpkgs is not enough — unfree-licensed packages (e.g. `bambu-studio`) generally aren't built by Hydra and would compile from source locally despite being "in nixpkgs". Verify before switching: `nix build --dry-run` should show it being fetched, not built; or check `https://cache.nixos.org/<store-path-hash>.narinfo` returns 200, not 404.
2. **A prebuilt binary from the project's own releases** (GitHub Releases, AppImage, vendor download) — see `custom-apps/` for the wrapping pattern (`appimageTools.wrapType2`, `fetchurl` + `dpkg`/`fetchzip`, etc.).
   **`pkg-update`** (`modules/home/cli/pkg-update.sh`, run automatically at the start of `niup`) finds every installed package defined in `custom-apps/` whose `src` is a GitHub release asset, and offers to bump it in an fzf picker (Esc skips). For it to see an app, the derivation must expose `version` and `src` (add `passthru = { inherit version src; };` if it's wrapped, e.g. in `symlinkJoin`), the file must contain `version = "…"`, and the URL must be written with `${version}`.
3. **Building from source** (`fetchFromGitHub` + `buildRustPackage`/`stdenv.mkDerivation`/etc.) — last resort, only when no prebuilt option exists anywhere.

## Hosts Summary

| Host            | Arch    | GPU   | Form factor   | Notes                                          |
| --------------- | ------- | ----- | ------------- | ---------------------------------------------- |
| ac-main-pc      | x86_64  | AMD   | Desktop       | sshfs Pi5 mount, zerotierone, private only                   |
| ac-zenbook-2025 | x86_64  | Intel | Laptop        | cloudflare-warp, work only                                  |
| ac-zenbook-2022 | x86_64  | AMD   | Laptop        | zerotierone, private only                                   |
| aarch64         | aarch64 | —     | Generic Linux | HM-only, genericLinux target                   |
| x84_64          | x86_64  | —     | Generic Linux | HM-only, genericLinux target                   |

## Theme

- Catppuccin **Latte** (light) throughout — `flavor` and `accent` are set once in `modules/theme-values.nix` as plain Nix values and imported by both `modules/home/theme.nix` (HM) and `modules/nix/system/default.nix` (NixOS). They propagate automatically to all programs via `catppuccin/nix` modules.
- Current accent: **peach**
- Font: **Lato** (sans), **FiraCode Nerd Font** (mono)
- Cursor: **Bibata-Modern-Ice**
- Wallpaper: `wallpapers/autumn.jpg` (COSMIC background + Stylix image)

### Theming architecture

- `modules/theme-values.nix` — single source of truth for `flavor` and `accent` (plain Nix attrset, not a module). Imported by both `theme.nix` and `system/default.nix`.
- `modules/home/theme.nix` — HM theming: reads flavor/accent from `theme-values.nix`, sets Stylix base16 scheme, fonts, cursor. Imports `cosmic-theme.nix`.
- `catppuccin/nix` HM module propagates flavor+accent to: bat, btop, fzf, kitty, tmux, yazi, lazygit, chromium automatically.
- Programs that need special handling:
  - **nvim** — flavor+accent injected as `_G.catppuccin_flavor` / `_G.catppuccin_accent` Lua globals in `nvim.nix`; read in `config/nvim/lua/hishpeck/plugins/colorscheme.lua`
  - **tmux** — accent used as `@thm_${accent}` token in status bar config in `tmux.nix`
  - **bat** — fully managed by `catppuccin.bat` module; no manual config needed
  - **sddm** — NixOS module reads `config.catppuccin.flavor` directly (system-level catppuccin module)
  - **herdr** — `config/herdr/config.toml` is a writable out-of-store symlink, so it can't be templated; `home.activation.herdrTheme` in `herdr.nix` sed-patches its `name = "catppuccin-…"` and `accent = "#…"` lines from the catppuccin palette on every switch
- `modules/home/desktop/cosmic-theme.nix` — generates COSMIC Builder config files (`CosmicTheme.{Light,Dark}.Builder/v2/*`) for both Light (Latte) and Dark (Mocha) themes via `home.file`, then runs `cosmic-build-theme` via `home.activation.buildCosmicTheme` (after `writeBoundary`) to regenerate the computed theme (`CosmicTheme.{Light,Dark}/v2/*`) from them. COSMIC 1.9's Theme/ThemeBuilder are config **version 2**: each key is read from `v2/` first, falling back to `v1/` — so Builder files must be written to `v2/`, or stale keys left there by COSMIC Settings shadow them. Imported directly in each COSMIC host's `home.nix` (not in `theme.nix`, since `theme.nix` is a shared module loaded on all hosts including non-COSMIC ones). User-facing knobs (gaps, activeHint, frosted*) are local vars at the top of the file. `CosmicTheme.Mode` (light/dark toggle) is intentionally NOT managed — user controls it via COSMIC Settings at runtime.
- `custom-apps/cosmic-build-theme` — tiny headless theme builder (ThemeBuilder → `build()` → write Theme, light + dark), compiled as an extra bin inside `cosmic-settings-daemon`'s source tree reusing its `cargoDeps`, so it always matches the installed COSMIC's theme schema. Replaced `cosmic-ctl`, whose `build-theme` was stuck on pre-v2 libcosmic and only wrote `v1/` (which v2 keys silently override).
- **catppuccin/nix does not yet have a COSMIC module** — tracked in catppuccin/nix PR #549 (draft, blocked on upstream). When it lands, `cosmic-theme.nix` can be replaced with a single `catppuccin.cosmic.enable = true` line.
- `noctalia.nix` hardcodes Catppuccin Latte hex values for Material 3 color roles — these are overridden at runtime by `colorSchemes.useWallpaperColors = true`, so they're cosmetically moot and left as-is.

## Live-symlinked configs (no rebuild needed)

Some app configs are wired via `mkOutOfStoreSymlink` instead of being copied into the Nix store, so editing the file under `config/` in this repo takes effect immediately — no `niup`/`nisw`/`hms` required:

- **nvim** (`modules/home/cli/nvim.nix`): `config/nvim/lua`, `config/nvim/after`, `config/nvim/spell`, `config/nvim/lazy-lock.json`, `config/.vimrc`
- **mcphub** (`modules/home/cli/default.nix`): `config/mcphub`
- **vicinae** (`modules/home/desktop/launcher/vicinae.nix`): `config/vicinae/settings.json`

A rebuild is still needed the first time the symlink itself is created/changed (e.g. adding a new `xdg.configFile` entry), or for any other Home Manager–managed file that isn't in this list — those are realized as real files/symlinks into the Nix store and only pick up changes on `niup`/`nisw`/`hms`.

## Conventions

- All relative import paths in `hosts/` go `../../modules/nix/...` or `../../modules/home/...`
- Host `default.nix` = NixOS system config only
- Host `home.nix` = Home Manager config only (passed to home-manager via flake)
- `stateVersion = "24.05"` on all hosts
- User is always `ac`
