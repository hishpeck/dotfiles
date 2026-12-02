{ pkgs, ... }:

# Disk health summary on SSH login: SMART trends, kernel I/O/filesystem errors,
# near-full filesystems (see disk-health.py). The Pi runs the same script via
# /etc/update-motd.d. A failing USB disk went unnoticed for months; this is the
# early warning.
let
  disk-health = pkgs.writeShellApplication {
    name = "disk-health";
    runtimeInputs = with pkgs; [ python3 smartmontools util-linux systemd ];
    text = ''exec python3 ${./disk-health.py} "$@"'';
  };
in
{
  environment.systemPackages = [ disk-health pkgs.smartmontools ];

  # Self-tests make drives find weak sectors before data sits on them; results
  # land in SMART, which disk-health reads. Daily short test 02:00, long test
  # on Saturdays 03:00; sleeping disks aren't woken. No wall/mail spam.
  services.smartd = {
    enable = true;
    autodetect = true;
    defaults.autodetected = "-a -o on -S on -n standby,q -s (S/../.././02|L/../../6/03)";
    notifications.wall.enable = false;
  };

  systemd.services.disk-health = {
    description = "Collect disk health for the login banner";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${disk-health}/bin/disk-health check";
      StateDirectory = "disk-health";
    };
  };
  systemd.timers.disk-health = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "1h";
    };
  };

  environment.loginShellInit = ''
    if [ -n "$SSH_CONNECTION" ]; then ${disk-health}/bin/disk-health show; fi
  '';
}
