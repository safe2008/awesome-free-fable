#!/usr/bin/env bash
# Stop Cloudflare WARP: disconnect, quit the app, bootout the daemon, and disable
# it so it won't auto-start on boot. Start it again with scripts/start-cloulflare.sh.
#   bash scripts/stop-cloulflare.sh
# For Shortcuts "Run Shell Script": run once `sudo ./fix-cf-dns-proxy-failure.sh --install-shortcut`
# (passwordless sudo for the exact launchctl/killall commands below).
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

DAEMON=system/com.cloudflare.1dot1dot1dot1.macos.warp.daemon
notify() { osascript -e "display notification \"$1\" with title \"Cloudflare WARP\"" 2>/dev/null; }

if ! sudo -n -l /bin/launchctl disable "$DAEMON" >/dev/null 2>&1; then
  echo "Error: passwordless sudo not set up. Run once: sudo ./fix-cf-dns-proxy-failure.sh --install-shortcut" >&2
  notify "Setup needed: --install-shortcut"
  exit 1
fi

warp-cli disconnect 2>/dev/null
sudo killall "Cloudflare WARP" 2>/dev/null
sudo launchctl bootout "$DAEMON" 2>/dev/null
sudo launchctl disable "$DAEMON" 2>/dev/null
echo "Cloudflare WARP disconnected and disabled (won't auto-start on boot)."
notify "WARP off"
