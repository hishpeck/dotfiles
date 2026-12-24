{ config, pkgs, lib, ... }:

let
  # Official yazi flavors; catppuccin-{latte,mocha} live here.
  yaziFlavors = pkgs.fetchFromGitHub {
    owner = "yazi-rs";
    repo = "flavors";
    rev = "4c8d7064eabd6b991218845c90e8cdd6b0092c85";
    hash = "sha256-RmFlZbveaR0Z1lBRtj6k2u/zH5M1yGnyyDXw/MRziI0=";
  };
in
{
  # handlr-regex config: enable fzf selector for "open with" picker
  xdg.configFile."handlr/handlr.toml".text = ''
    enable_selector = true
    selector = "${pkgs.fzf}/bin/fzf"
  '';

  programs.yazi = {
    enable = true;
    shellWrapperName = "y";

    # Enable shell integrations
    enableZshIntegration = true;

    # Follow the COSMIC light/dark mode: kitty swaps its palette with it, and
    # yazi picks the matching flavor from the terminal background at startup
    # (already-open instances don't switch).
    flavors = {
      catppuccin-latte = "${yaziFlavors}/catppuccin-latte.yazi";
      catppuccin-mocha = "${yaziFlavors}/catppuccin-mocha.yazi";
    };
    theme.flavor = {
      light = "catppuccin-latte";
      dark = "catppuccin-mocha";
    };

    # Use packaged plugins from nixpkgs
    plugins = {
      inherit (pkgs.yaziPlugins) git chmod smart-enter piper;

      # nixpkgs' relative-motions is pinned to a commit still using the
      # `ya.mgr_emit` API, which was removed upstream (unified into `ya.emit`).
      # Patch it until nixpkgs/upstream catches up.
      relative-motions = pkgs.yaziPlugins.relative-motions.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + ''
          substituteInPlace "$out/main.lua" --replace-quiet "ya.mgr_emit" "ya.emit"
        '';
      });

      # yamb (Yet another bookmarks) - manually fetched
      yamb = pkgs.fetchFromGitHub {
        owner = "h-hg";
        repo = "yamb.yazi";
        rev = "main";
        sha256 = "sha256-3Cp3+v0laSVsDdTyG26EOh2xt18ER8P9Nla9vtRuj9k=";
      };

      # sudo - Call sudo in yazi
      sudo = pkgs.fetchFromGitHub {
        owner = "TD-Sky";
        repo = "sudo.yazi";
        rev = "main";
        sha256 = "sha256-mpQLij+Sg88RarCC+0u7JfZ2EqcX4gB7jvy8bfBt90w=";
      };
    };

    # Initialize plugins
    initLua = ''
      require("git"):setup()

      -- Setup relative-motions plugin
      require("relative-motions"):setup({
        show_numbers = "relative_absolute",
        show_motion = true 
      })

      -- Setup yamb (Yet another bookmarks) plugin
      local bookmarks = {}
      local path_sep = package.config:sub(1, 1)
      local home_path = os.getenv("HOME")

      table.insert(bookmarks, {
        tag = "Desktop",
        path = home_path .. path_sep .. "Desktop" .. path_sep,
        key = "d"
      })

      table.insert(bookmarks, {
        tag = "Pi5",
        path = path_sep .. "mnt" .. path_sep .. "pi5" .. path_sep,
        key = "p"
      })

      table.insert(bookmarks, {
        tag = "USB Media",
        path = path_sep .. "run" .. path_sep .. "media" .. path_sep .. "ac" .. path_sep,
        key = "u"
      })

      require("yamb"):setup({
        bookmarks = bookmarks,
        jump_notify = true,
        cli = "fzf",
        keys = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ",
        path = home_path .. "/.config/yazi/bookmark",
      })
    '';

    settings = {
      manager = {
        show_hidden = true;
        ratio = [ 1 4 3 ];
      };

      preview = {
        cache_dir = "";  # "" = $XDG_CACHE_HOME/yazi; set an absolute path to pin it
      };

      plugin = {
        prepend_fetchers = [{
          id = "git";
          url = "*";
          run = "git";
          group = "git";
        }];
        prepend_previewers = [{
          url = "*.md";
          # piper needs the command after `--`; a bare "piper" makes it run
          # `sh -c` with nothing. $t is yazi's detected terminal mode
          # (light/dark), which glow ships styles for.
          run = ''piper -- CLICOLOR_FORCE=1 glow -w=$w -s="$t" "$1"'';
        }];
      };

      opener = {
        fstl = [{
          run = "${pkgs.fstl}/bin/fstl %s";
          orphan = true;
          desc = "fstl (STL Viewer)";
        }];
        lychee-slicer = [{
          run = "setsid lycheeslicer %s";
          orphan = true;
          desc = "Lychee Slicer";
        }];
        bambu-studio = [{
          run = "bambu-studio %s";
          orphan = true;
          desc = "Bambu Studio";
        }];
        xdg_default = [{
          run = "${pkgs.handlr-regex}/bin/handlr open %s";
          orphan = true;
          desc = "Open (default)";
        }];
        xdg_open_with = [{
          run = "${pkgs.writeShellScript "yazi-open-with" ''
            files=("$@")
            [ ''${#files[@]} -eq 0 ] && exit 1

            # Collect the distinct mime types across all selected files
            declare -A mime_seen
            mimes=()
            for f in "''${files[@]}"; do
              m=$(${pkgs.xdg-utils}/bin/xdg-mime query filetype "$f" 2>/dev/null)
              [ -z "$m" ] && continue
              if [ -z "''${mime_seen[$m]:-}" ]; then
                mime_seen[$m]=1
                mimes+=("$m")
              fi
            done
            [ ''${#mimes[@]} -eq 0 ] && exit 1

            # Only offer apps that declare support for every selected mime type
            entries=""
            IFS=: read -ra dirs <<< "$XDG_DATA_DIRS"
            for dir in "''${dirs[@]}"; do
              appdir="$dir/applications"
              [ -d "$appdir" ] || continue
              for desktop in "$appdir"/*.desktop; do
                [ -f "$desktop" ] || continue
                supports_all=1
                for m in "''${mimes[@]}"; do
                  grep -q "MimeType=.*$m" "$desktop" 2>/dev/null || { supports_all=0; break; }
                done
                [ "$supports_all" -eq 1 ] || continue
                name=$(grep "^Name=" "$desktop" | head -1 | cut -d= -f2-)
                exec_line=$(grep "^Exec=" "$desktop" | head -1 | cut -d= -f2-)
                entries="$entries$name\t$exec_line\n"
              done
            done
            entries=$(printf "%b" "$entries" | sort -u | sort -t$'\t' -k1,1 --stable | awk -F'\t' '!seen[$1]++')
            [ -z "$entries" ] && exit 1

            hint=$(IFS=,; echo "''${mimes[*]}")
            chosen=$(printf "%b" "$entries" | ${pkgs.fzf}/bin/fzf --with-nth=1 --delimiter=$'\t' --prompt="Open ''${#files[@]} file(s) [$hint] with: ")
            [ -z "$chosen" ] && exit 0

            exec_line=$(printf "%s" "$chosen" | cut -f2)
            cmd=$(printf "%s" "$exec_line" | sed -E 's/ %[fFuUdDnNickvm]//g')
            if printf "%s" "$exec_line" | grep -qE '%[FU]'; then
              # App declares support for multiple files: launch once with all of them
              setsid $cmd "''${files[@]}" > /dev/null 2>&1 &
            else
              # App only takes a single file: launch one instance per file
              for f in "''${files[@]}"; do
                setsid $cmd "$f" > /dev/null 2>&1 &
              done
            fi
            # Clear terminal so Yazi redraws cleanly after block returns
            clear
          ''} %s";
          block = true;
          desc = "Open with...";
        }];
      };

      open = {
        prepend_rules = [
          { url = "*/";                                                                                                                                    use = [ "edit" "open" "reveal" "xdg_open_with" ]; }
          { mime = "text/*";                                                                                                                               use = [ "edit" "reveal" "xdg_open_with" ]; }
          { mime = "image/*";                                                                                                                              use = [ "open" "reveal" "xdg_open_with" ]; }
          { mime = "{audio,video}/*";                                                                                                                      use = [ "play" "reveal" "xdg_open_with" ]; }
          { mime = "application/{zip,rar,7z*,tar,gzip,xz,zstd,bzip*,lzma,compress,archive,cpio,arj,xar,ms-cab*}";                                        use = [ "extract" "reveal" "xdg_open_with" ]; }
          { mime = "application/{json,ndjson}";                                                                                                            use = [ "edit" "reveal" "xdg_open_with" ]; }
          { mime = "*/javascript";                                                                                                                          use = [ "edit" "reveal" "xdg_open_with" ]; }
          { mime = "inode/empty";                                                                                                                           use = [ "edit" "reveal" "xdg_open_with" ]; }
          { url = "*";                                                                                                                                      use = [ "open" "reveal" "xdg_open_with" ]; }
        ];
        append_rules = [
          { url = "*.{stl,STL}"; use = [ "fstl" "lychee-slicer" "bambu-studio" ]; }
          { url = "*.{3mf,3MF}"; use = [ "bambu-studio" "lychee-slicer" ]; }
          { url = "*.{lys,LYS}"; use = [ "lychee-slicer" ]; }
          { url = "*";           use = [ "xdg_default" ]; }
        ];
      };
    };

    # Keybindings (Using the correct Yazi 0.3+ argument syntax)
    keymap = {
      mgr.prepend_keymap = [
        # relative-motions number keybindings
        {
          on = [ "1" ];
          run = "plugin relative-motions 1";
          desc = "Move in relative steps";
        }
        {
          on = [ "2" ];
          run = "plugin relative-motions 2";
          desc = "Move in relative steps";
        }
        {
          on = [ "3" ];
          run = "plugin relative-motions 3";
          desc = "Move in relative steps";
        }
        {
          on = [ "4" ];
          run = "plugin relative-motions 4";
          desc = "Move in relative steps";
        }
        {
          on = [ "5" ];
          run = "plugin relative-motions 5";
          desc = "Move in relative steps";
        }
        {
          on = [ "6" ];
          run = "plugin relative-motions 6";
          desc = "Move in relative steps";
        }
        {
          on = [ "7" ];
          run = "plugin relative-motions 7";
          desc = "Move in relative steps";
        }
        {
          on = [ "8" ];
          run = "plugin relative-motions 8";
          desc = "Move in relative steps";
        }
        {
          on = [ "9" ];
          run = "plugin relative-motions 9";
          desc = "Move in relative steps";
        }

        # Built-in integrations (no explicit plugin package needed)
        {
          on = [ "z" ];
          run = "plugin zoxide";
          desc = "Jump to a directory using zoxide";
        }
        {
          on = [ "f" ];
          run = "plugin fzf";
          desc = "Jump to a file using fzf";
        }
        {
          on = [ "S" ];
          run = "plugin rg";
          desc = "Search files by content using ripgrep";
        }

        # Third-party plugins
        {
          on = [ "l" ];
          run = "plugin smart-enter";
          desc = "Smart enter: open files or enter directories";
        }
        {
          on = [ "c" "m" ];
          run = "plugin chmod";
          desc = "Change file permissions";
        }

        # yamb (Yet another bookmarks) plugin
        {
          on = [ "b" "a" ];
          run = "plugin yamb -- save";
          desc = "Add bookmark";
        }
        {
          on = [ "b" "g" ];
          run = "plugin yamb -- jump_by_key";
          desc = "Jump to bookmark by key";
        }
        {
          on = [ "b" "G" ];
          run = "plugin yamb -- jump_by_fzf";
          desc = "Jump to bookmark with fzf";
        }
        {
          on = [ "b" "d" ];
          run = "plugin yamb -- delete_by_key";
          desc = "Delete bookmark by key";
        }
        {
          on = [ "b" "D" ];
          run = "plugin yamb -- delete_by_fzf";
          desc = "Delete bookmark with fzf";
        }
        {
          on = [ "b" "A" ];
          run = "plugin yamb -- delete_all";
          desc = "Delete all bookmarks";
        }
        {
          on = [ "b" "r" ];
          run = "plugin yamb -- rename_by_key";
          desc = "Rename bookmark by key";
        }
        {
          on = [ "b" "R" ];
          run = "plugin yamb -- rename_by_fzf";
          desc = "Rename bookmark with fzf";
        }

        # sudo.yazi plugin - Call sudo in yazi
        {
          on = [ "s" "p" ];
          run = "plugin sudo -- paste";
          desc = "Sudo paste";
        }
        {
          on = [ "s" "P" ];
          run = "plugin sudo -- paste --force";
          desc = "Sudo paste (force)";
        }
        {
          on = [ "s" "r" ];
          run = "plugin sudo -- rename";
          desc = "Sudo rename";
        }
        {
          on = [ "s" "l" ];
          run = "plugin sudo -- link";
          desc = "Sudo link (absolute path)";
        }
        {
          on = [ "s" "L" ];
          run = "plugin sudo -- link --relative";
          desc = "Sudo link (relative path)";
        }
        {
          on = [ "s" "h" ];
          run = "plugin sudo -- hardlink";
          desc = "Sudo hardlink";
        }
        {
          on = [ "s" "a" ];
          run = "plugin sudo -- create";
          desc = "Sudo create (touch/mkdir)";
        }
        {
          on = [ "s" "d" ];
          run = "plugin sudo -- remove";
          desc = "Sudo trash";
        }
        {
          on = [ "s" "D" ];
          run = "plugin sudo -- remove --permanently";
          desc = "Sudo delete permanently";
        }
        {
          on = [ "s" "m" ];
          run = "plugin sudo -- chmod";
          desc = "Sudo chmod";
        }

        # Unmount device (safe removal) - pick from a list of mounted removable devices
        {
          on = [ "u" "m" ];
          run = "shell '${pkgs.writeShellScript "yazi-unmount" ''
            entries=""
            while IFS= read -r line; do
              eval "$line"
              case "$TARGET" in
                /run/media/*|/media/*) ;;
                *) continue ;;
              esac
              label=$(${pkgs.util-linux}/bin/lsblk -no LABEL "$SOURCE" 2>/dev/null)
              name="''${label:-$(basename "$TARGET")}"
              entries="$entries$name ($TARGET)\t$SOURCE\n"
            done < <(${pkgs.util-linux}/bin/findmnt -P -no SOURCE,TARGET)

            if [ -z "$entries" ]; then
              ${pkgs.libnotify}/bin/notify-send "Yazi" "No removable devices mounted"
              exit 0
            fi

            chosen=$(printf "%b" "$entries" | ${pkgs.fzf}/bin/fzf --with-nth=1 --delimiter=$'\t' --prompt="Unmount: ")
            [ -z "$chosen" ] && exit 0

            device=$(printf "%s" "$chosen" | cut -f2)
            udisksctl unmount -b "$device" && ${pkgs.libnotify}/bin/notify-send "Yazi" "Device unmounted successfully"
            clear
          ''}' --block";
          desc = "Unmount a device (pick from list)";
        }

        # Tab navigation
        {
          on = [ "<C-PageUp>" ];
          run = "tab_switch -1 --relative";
          desc = "Switch to previous tab";
        }
        {
          on = [ "<C-PageDown>" ];
          run = "tab_switch 1 --relative";
          desc = "Switch to next tab";
        }

        # Open file with XDG interactive menu (mimeopen)
        {
          on = [ "O" ];
          run = "open --interactive";
          desc = "Open with XDG interactive menu";
        }
      ];
    };
  };

  # Yazi dependencies
  home.packages = with pkgs; [
    file # Required for file type detection
    glow # Required for markdown preview
    zoxide # For zoxide plugin
    fzf # For fzf plugin
    ripgrep # For ripgrep plugin
    nushell # Required for sudo.yazi plugin
    libnotify # For notifications (notify-send)
    handlr-regex # For default XDG file opening
  ];
}
