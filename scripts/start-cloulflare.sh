#!/usr/bin/env bash
# Start Cloudflare WARP: enable the boot daemon, open the app, connect, and wait
# until the tunnel is up (or 30s). Stop it with scripts/stop-cloulflare.sh.
#   bash scripts/start-cloulflare.sh
# For Shortcuts "Run Shell Script": run once `sudo ./fix-cf-dns-proxy-failure.sh --install-shortcut`
# (passwordless sudo for the exact launchctl/killall commands below).
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

DAEMON=system/com.cloudflare.1dot1dot1dot1.macos.warp.daemon
PLIST=/Library/LaunchDaemons/com.cloudflare.1dot1dot1dot1.macos.warp.daemon.plist
notify() { osascript -e "display notification \"$1\" with title \"Cloudflare WARP\"" 2>/dev/null; }

if ! sudo -n -l /bin/launchctl enable "$DAEMON" >/dev/null 2>&1; then
  echo "Error: passwordless sudo not set up. Run once: sudo ./fix-cf-dns-proxy-failure.sh --install-shortcut" >&2
  notify "Setup needed: --install-shortcut"
  exit 1
fi

sudo launchctl enable "$DAEMON" 2>/dev/null
sudo launchctl bootstrap system "$PLIST" 2>/dev/null
open -a "Cloudflare WARP.app"
sleep 2
warp-cli connect 2>/dev/null

tries=0
while (( tries < 30 )); do
  cur_status=$(warp-cli status 2>&1)
  [[ "$cur_status" == *"Connected"* && "$cur_status" != *"Disconnected"* ]] && break
  sleep 1
  tries=$((tries + 1))
done

if [[ "$cur_status" == *"Connected"* && "$cur_status" != *"Disconnected"* ]]; then
  echo "Cloudflare WARP connected."
  notify "WARP connected"
else
  echo "Cloudflare WARP did not connect within 30s (status: ${cur_status})." >&2
  notify "WARP not connected"
  exit 1
fi
