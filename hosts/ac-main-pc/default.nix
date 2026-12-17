{ config, pkgs, lib, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nix/system/amd.nix
    ../../modules/nix/gui/default.nix
    ../../modules/nix/system/default.nix
    ../../modules/nix/desktop/de/cosmic.nix
    ../../modules/nix/private.nix
  ];

  networking.hostName = "ac-main-pc";

  boot.loader.systemd-boot.enable = lib.mkForce false;

  boot.loader.limine = {
    enable = true;
    maxGenerations = 3;
    # Even with timeout 0 Limine clears the screen to the Catppuccin Latte
    # term_background (near-white) and prints load messages top-left before
    # handing off, which flashes between the POST logo and Plymouth. Quiet
    # mode suppresses all output except panics/important warnings.
    extraConfig = "quiet: yes";
    secureBoot = {
      enable = true;
      sbctl = pkgs.sbctl.override { databasePath = "/var/lib/sbctl"; };
    };
    # BIOS updates wipe NVRAM boot entries; firmware then falls back to the
    # removable path, so keep the signed Limine there too (overwrites old systemd-boot).
    extraInstallCommands = ''
      ${pkgs.coreutils}/bin/install -D ${config.boot.loader.efi.efiSysMountPoint}/EFI/limine/BOOTX64.EFI \
        ${config.boot.loader.efi.efiSysMountPoint}/EFI/BOOT/BOOTX64.EFI
    '';
  };

  environment.systemPackages = [ (pkgs.sbctl.override { databasePath = "/var/lib/sbctl"; }) ];

  # Audio outputs: only the two monitors' speakers, both selectable at once.
  # The GPU card stays on Pro Audio (the normal HDMI profiles expose one port
  # at a time); its unused PCMs are hidden and the two live ones get real
  # names. PCM numbers follow the GPU connector, so if the monitor cables are
  # swapped between ports, swap the two names below (check the monitor_name in
  # /proc/asound/card*/eld#*). Onboard audio has nothing plugged in — disabled.
  services.pipewire.wireplumber.extraConfig."51-audio-outputs" = {
    "device.profile.priority.rules" = [
      {
        matches = [ { "device.name" = "alsa_card.pci-0000_08_00.1"; } ];
        actions.update-props.priorities = [ "pro-audio" ];
      }
    ];
    "monitor.alsa.rules" = [
      {
        matches = [ { "device.name" = "alsa_card.pci-0000_0a_00.4"; } ];
        actions.update-props."device.disabled" = true;
      }
      {
        matches = [
          { "node.name" = "alsa_output.pci-0000_08_00.1.pro-output-3"; }
          { "node.name" = "alsa_output.pci-0000_08_00.1.pro-output-7"; }
        ];
        actions.update-props."node.disabled" = true;
      }
      {
        matches = [ { "node.name" = "alsa_output.pci-0000_08_00.1.pro-output-8"; } ];
        actions.update-props."node.description" = "MPG 274URF QD";
      }
      {
        matches = [ { "node.name" = "alsa_output.pci-0000_08_00.1.pro-output-9"; } ];
        actions.update-props."node.description" = "Acer H276HL";
      }
    ];
  };

  # 128GB RAM and no hibernation — skip the shared /var/lib/swapfile.
  swapDevices = lib.mkForce [ ];

  # Extra data disks. nofail so a missing/dirty disk never blocks boot.
  # NTFS disks are shared with Windows — disable Windows Fast Startup/hibernation,
  # otherwise ntfs3 refuses to mount them read-write.
  # x-gvfs-show: list them in file manager sidebars (GIO hides fstab mounts outside /media by default).
  # Proton prefixes must not live here: ntfs3 parses "name:stream" as an alternate
  # data stream, so creating "d::" fails with EINVAL (a bare trailing "x:" works).
  # Wine's mountmgr creates "<letter>::" device links for every removable drive
  # that's mounted (USB stick, new disk), and spins at 100% CPU retrying if that
  # fails, so a game won't start while any such drive is mounted.
  # Fix (done 2026-12-28 for /mnt/big-boi and /mnt/big-quick-boi): each NTFS Steam
  # library's steamapps/compatdata is a symlink to the ext4 one at
  # ~/.local/share/Steam/steamapps/compatdata, so new games' prefixes land on ext4
  # automatically. Games themselves stay on NTFS.
  # Exception: /mnt/windows (has Battlefield 6, played from Windows only) keeps a
  # real compatdata dir for Windows Steam; instead each Linux game's prefix in it,
  # compatdata/<appid>, is a symlink into the ext4 compatdata. Steam creates a new
  # game's prefix there as a real dir on first launch, so after installing a new
  # Proton game on /mnt/windows, move and link its prefix the same way.
  # For a new NTFS library (Steam idle):
  #   mv <lib>/steamapps/compatdata/* ~/.local/share/Steam/steamapps/compatdata/
  #   rmdir <lib>/steamapps/compatdata
  #   ln -s ~/.local/share/Steam/steamapps/compatdata <lib>/steamapps/compatdata
  # (mv warns "setting attributes ... Operation not supported": harmless NTFS xattrs.)
  fileSystems =
    let
      ntfs = uuid: {
        device = "/dev/disk/by-uuid/${uuid}";
        fsType = "ntfs3";
        options = [ "uid=1000" "gid=100" "umask=022" "nofail" "x-systemd.device-timeout=5s" "x-gvfs-show" ];
      };
    in
    {
      "/mnt/big-boi" = ntfs "EE5CA0545CA018FB";
      "/mnt/big-quick-boi" = ntfs "2CF23475F234457C";
      "/mnt/ntfs-1tb" = ntfs "70C497AAC49770D8";
      "/mnt/windows" = ntfs "0E5ECEEB5ECECB23";
      "/mnt/data" = {
        device = "/dev/disk/by-uuid/2270ce9f-0f40-4ff4-9d98-9d5d56b3623c";
        fsType = "ext4";
        options = [ "nofail" "x-systemd.device-timeout=5s" "x-gvfs-show" ];
      };
      # Steam records to big-boi (Settings > Game Recording > location), but its
      # rolling background buffer lives in RAM: no constant disk writes, and room
      # for a long buffer. Saved clips go to the sibling clips/ folder and stay
      # on disk; only the unsaved buffer is lost on reboot.
      "/mnt/big-boi/Steam Capture/video" = {
        device = "tmpfs";
        fsType = "tmpfs";
        options = [ "size=32G" "mode=0700" "uid=1000" "gid=100" "nofail" ];
      };
    };

  system.stateVersion = "24.05";
}
