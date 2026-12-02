#!/usr/bin/env bash
set -eu

if [ "$(id -u)" -ne 0 ]; then
    echo "Run this script with sudo in your terminal."
    exit 1
fi

CONFIG=/etc/keepalived/keepalived.conf
CHECK_SCRIPT=/usr/local/bin/check_traffic.sh
BACKUP_DIR="/var/backups/traffic-ha-$(date +%Y%m%d-%H%M%S)"
install -d -m 700 "$BACKUP_DIR"
cp -p "$CONFIG" "$BACKUP_DIR/keepalived.conf"
cp -p "$CHECK_SCRIPT" "$BACKUP_DIR/check_traffic.sh"

python3 - "$CONFIG" "$BACKUP_DIR/keepalived.conf.new" <<'PY'
from pathlib import Path
import re
import sys

source = Path(sys.argv[1]).read_text()
pattern = r"vrrp_script\s+chk_traffic_app\s*\{[^{}]*\}"
matches = list(re.finditer(pattern, source))
if len(matches) != 1:
    raise SystemExit("Expected one chk_traffic_app block. Configuration was not installed.")
match = matches[0]
block = match.group(0)
for name, value in (("interval", 5), ("timeout", 5), ("fall", 3), ("rise", 3)):
    setting = r"(?m)^(\s*)" + name + r"\s+\d+[^\n]*$"
    replacement = lambda item: item.group(1) + name + " " + str(value)
    block, count = re.subn(setting, replacement, block)
    if count != 1:
        raise SystemExit("Expected one {} setting. Configuration was not installed.".format(name))
Path(sys.argv[2]).write_text(source[:match.start()] + block + source[match.end():])
PY

cat > "$BACKUP_DIR/check_traffic.sh.new" <<'SH'
#!/bin/sh
pending=""
for url in \
    http://127.0.0.1:8000/health \
    http://127.0.0.1:3000/ \
    http://127.0.0.1:8002/health
do
    /usr/bin/curl --fail --silent --connect-timeout 1 --max-time 3 "$url" >/dev/null 2>&1 &
    pending="$pending $!"
done
status=0
for process in $pending; do
    wait "$process" || status=1
done
exit "$status"
SH

sh -n "$BACKUP_DIR/check_traffic.sh.new"
keepalived -t -f "$BACKUP_DIR/keepalived.conf.new"
install -m 755 "$BACKUP_DIR/check_traffic.sh.new" "$CHECK_SCRIPT"
install -m 644 "$BACKUP_DIR/keepalived.conf.new" "$CONFIG"

if ! systemctl reload keepalived; then
    cp -p "$BACKUP_DIR/keepalived.conf" "$CONFIG"
    cp -p "$BACKUP_DIR/check_traffic.sh" "$CHECK_SCRIPT"
    systemctl reload keepalived || true
    echo "Reload failed. Restored the saved configuration."
    exit 1
fi

echo "Updated Keepalived health checks."
echo "Saved backups to $BACKUP_DIR"
