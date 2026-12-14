{ pkgs, ... }:
{
  systemd.user.services.dualsense-idle = {
    description = "Disconnect DualSense controllers when no Steam game is running";
    wantedBy = [ "default.target" ];
    path = with pkgs; [ bluez procps gawk ];
    serviceConfig.Restart = "on-failure";
    script = ''
      idle=0
      while sleep 30; do
        pads=$(bluetoothctl devices Connected | awk '/DualSense/ { print $2 }')
        if [ -z "$pads" ] || pgrep -f 'SteamLaunch AppId=' >/dev/null; then
          idle=0
          continue
        fi
        idle=$((idle + 30))
        if [ "$idle" -ge 300 ]; then
          for pad in $pads; do bluetoothctl disconnect "$pad"; done
          idle=0
        fi
      done
    '';
  };
}
