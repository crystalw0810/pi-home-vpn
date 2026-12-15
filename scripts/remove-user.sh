#!/bin/bash
# Remove one person from the VPN. Their old link stops working.
# Usage: sudo ./scripts/remove-user.sh <name>
set -euo pipefail

SB_DIR=${SB_DIR:-/etc/sing-box}
BACKUP_ROOT=${BACKUP_ROOT:-/var/backups/pi-home-vpn}
SINGBOX=${SINGBOX:-sing-box}
SYSTEMCTL=${SYSTEMCTL:-systemctl}
CONF="${SB_DIR}/config.json"
SECRETS="${SB_DIR}/secrets.env"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
PY="${SCRIPT_DIR}/lib/config.py"

if [[ "${1:-}" == "" || "${2:-}" != "" ]]; then
  echo "usage: sudo ./scripts/remove-user.sh <name>" >&2
  exit 1
fi
NAME=$1
if [[ ! "$NAME" =~ ^[a-z][a-z0-9_]{0,31}$ ]]; then
  echo "invalid name: ${NAME}" >&2
  exit 1
fi
if [[ "$SB_DIR" == /etc/sing-box && "$(id -u)" -ne 0 ]]; then
  echo "Run this with sudo." >&2
  exit 1
fi
if [[ ! -f "$CONF" || ! -f "$SECRETS" ]]; then
  echo "The VPN is not installed yet. Run sudo ./install.sh first." >&2
  exit 1
fi

exec 9>"${SB_DIR}/.lock"
flock 9

in_config=0
in_secrets=0
if python3 "$PY" has-user "$CONF" "$NAME"; then
  in_config=1
fi
if grep -q "^UUID_${NAME}=" "$SECRETS"; then
  in_secrets=1
fi
if [[ "$in_config" -eq 0 && "$in_secrets" -eq 0 ]]; then
  echo "user ${NAME} is not on this Pi"
  exit 0
fi

work=$(mktemp -d)
chmod 700 "$work"
trap 'rm -rf "$work"' EXIT
cp -a "$CONF" "$work/config.json"
cp -a "$SECRETS" "$work/secrets.env"
grep -v "^UUID_${NAME}=" "$work/secrets.env" > "$work/secrets.env.new" || true
mv "$work/secrets.env.new" "$work/secrets.env"
python3 "$PY" remove-user "$work/config.json" "$NAME" >/dev/null
if ! "$SINGBOX" check -c "$work/config.json" --disable-color; then
  rm -rf "$work"
  echo "sing-box rejected the new config. Nothing was changed." >&2
  exit 1
fi

stamp=$(date +%Y%m%d-%H%M%S)
dest="${BACKUP_ROOT}/${stamp}"
mkdir -p "$dest"
cp -a "$CONF" "$SECRETS" "$dest/"
chmod 700 "$BACKUP_ROOT" "$dest"
chmod 600 "$dest"/*
cp -a "$work/config.json" "$CONF"
cp -a "$work/secrets.env" "$SECRETS"
rm -rf "$work"

chmod 600 "$SECRETS"
if [[ "$(id -u)" -eq 0 ]] && getent group sing-box >/dev/null 2>&1; then
  chown root:sing-box "$CONF"
  chmod 640 "$CONF"
else
  chmod 600 "$CONF"
fi

if ! "$SINGBOX" check -C "$SB_DIR" --disable-color; then
  cp -a "$dest/config.json" "$CONF"
  cp -a "$dest/secrets.env" "$SECRETS"
  echo "sing-box rejected the config directory. The previous files were restored." >&2
  exit 1
fi

if ! "$SYSTEMCTL" restart sing-box; then
  echo "user ${NAME} was removed from the files, but sing-box did not restart." >&2
  echo "Backup: ${dest}" >&2
  journalctl -u sing-box -n 20 --no-pager --no-full >&2 || true
  exit 1
fi

echo "removed ${NAME}"
echo "Backup: ${dest}"
echo "Delete ~/vpn-clients/${NAME} for the account that made the links, and delete the server on each phone."
echo "The old link no longer works. Add the person again to make a new one."
