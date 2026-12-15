#!/bin/bash
# Add one person to the VPN. Safe to run again: an existing name is left as it is.
# Usage: sudo ./scripts/add-user.sh <name>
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
  echo "usage: sudo ./scripts/add-user.sh <name>" >&2
  echo "name: a letter, then letters, numbers, or underscore (alice, sam_2)" >&2
  exit 1
fi
NAME=$1
if [[ ! "$NAME" =~ ^[a-z][a-z0-9_]{0,31}$ ]]; then
  echo "invalid name: ${NAME}" >&2
  echo "use a letter, then letters, numbers, or underscore, up to 32 characters" >&2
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
if [[ "$in_config" -eq 1 && "$in_secrets" -eq 1 ]]; then
  echo "user ${NAME} already exists"
  exit 0
fi
if [[ "$in_config" -ne "$in_secrets" ]]; then
  echo "user ${NAME} is only half saved. Run: sudo ${SCRIPT_DIR}/remove-user.sh ${NAME}" >&2
  echo "Then add them again." >&2
  exit 1
fi

UUID=$("$SINGBOX" generate uuid | tr -d '[:space:]')
if [[ ! "$UUID" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
  echo "sing-box did not return a usable id. Nothing was changed." >&2
  exit 1
fi

work=$(mktemp -d)
chmod 700 "$work"
trap 'rm -rf "$work"' EXIT
cp -a "$CONF" "$work/config.json"
cp -a "$SECRETS" "$work/secrets.env"
printf "UUID_%s='%s'\n" "$NAME" "$UUID" >> "$work/secrets.env"
added=$(python3 "$PY" add-user "$work/config.json" "$NAME" "$UUID")
if [[ "$added" != added ]]; then
  rm -rf "$work"
  echo "could not add ${NAME}. Nothing was changed." >&2
  exit 1
fi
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
unset UUID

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
  echo "user ${NAME} was saved, but sing-box did not restart." >&2
  echo "Backup: ${dest}" >&2
  journalctl -u sing-box -n 20 --no-pager --no-full >&2 || true
  exit 1
fi
if ! "$SYSTEMCTL" is-active --quiet sing-box; then
  echo "user ${NAME} was saved, but sing-box is not running." >&2
  exit 1
fi

echo "added ${NAME}"
echo "Backup: ${dest}"
echo "Next, as your normal user (not sudo): vpn-client-link ${NAME}"
