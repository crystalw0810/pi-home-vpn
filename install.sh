#!/bin/bash
# Install the home VPN on the Raspberry Pi. Safe to run more than once.
# It does not open ports and it does not print secrets.
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run this with sudo." >&2
  exit 1
fi

ROOT=$(cd "$(dirname "$0")" && pwd)
SB_DIR=${SB_DIR:-/etc/sing-box}
SINGBOX=${SINGBOX:-sing-box}
SYSTEMCTL=${SYSTEMCTL:-systemctl}
PY="${ROOT}/scripts/lib/config.py"
CONF="${SB_DIR}/config.json"
SECRETS="${SB_DIR}/secrets.env"
CF_ENV="${SB_DIR}/cloudflare.env"

umask 077
export DEBIAN_FRONTEND=noninteractive

if [[ "$(uname -m)" != "aarch64" ]]; then
  echo "This guide was written for a Raspberry Pi 400 (aarch64). This machine is $(uname -m)." >&2
fi

apt-get update
apt-get install -y ca-certificates curl gnupg openssl qrencode python3
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://sing-box.app/gpg.key -o /etc/apt/keyrings/sagernet.asc
chmod a+r /etc/apt/keyrings/sagernet.asc
install -m 0644 "$ROOT/templates/sagernet.sources" /etc/apt/sources.list.d/sagernet.sources
apt-get update
hash -r

if apt-cache madison sing-box | awk '{print $3}' | grep -qx '1.14.6'; then
  apt-get install -y sing-box=1.14.6
  apt-mark hold sing-box >/dev/null
  echo "sing-box 1.14.6 is installed and held, so a later apt upgrade will not change it."
else
  echo "sing-box 1.14.6 is no longer in the SagerNet repo." >&2
  echo "Installing the current sing-box. This guide was written for 1.14.6." >&2
  apt-get install -y sing-box
fi
hash -r

if ! id sing-box >/dev/null 2>&1; then
  if [[ -f /usr/lib/sysusers.d/sing-box.conf ]]; then
    systemd-sysusers /usr/lib/sysusers.d/sing-box.conf || true
  fi
fi
if ! id sing-box >/dev/null 2>&1; then
  echo "The sing-box user was not created. The service was not started." >&2
  exit 1
fi

install -d -m 0755 "$SB_DIR"

if [[ ! -s "$SECRETS" ]]; then
  kp=$(mktemp)
  chmod 600 "$kp"
  "$SINGBOX" generate reality-keypair > "$kp"
  PRIV=$(sed -n 's/^PrivateKey: //p' "$kp" | tr -d '[:space:]')
  PUB=$(sed -n 's/^PublicKey: //p' "$kp" | tr -d '[:space:]')
  rm -f "$kp"
  SID=$(openssl rand -hex 8 | tr -d '[:space:]')
  key_re='^[A-Za-z0-9_-]{40,50}$'
  if [[ ! "$PRIV" =~ $key_re || ! "$PUB" =~ $key_re || ! "$SID" =~ ^[0-9a-f]{16}$ ]]; then
    unset PRIV PUB SID
    echo "Could not generate REALITY keys. No secrets file was written." >&2
    exit 1
  fi
  cat > "$SECRETS" <<EOF
PRIVATE_KEY='${PRIV}'
PUBLIC_KEY='${PUB}'
SHORT_ID='${SID}'
SNI='www.microsoft.com'
EOF
  unset PRIV PUB SID
  chmod 600 "$SECRETS"
  echo "New REALITY keys were written to ${SECRETS}."
else
  echo "Keeping the existing secrets file."
fi

kind=$(python3 "$PY" classify "$CONF")
case "$kind" in
  ours)
    echo "Keeping the existing VPN config."
    ;;
  missing|empty|stock-sample|template)
    if [[ "$kind" == "stock-sample" ]]; then
      echo "Replacing the sample config that came with the sing-box package."
    fi
    python3 "$PY" render "$ROOT/templates/config.json.template" "$SECRETS" "$CONF"
    ;;
  *)
    echo "Refusing to overwrite ${CONF}. It is not the package sample and not this VPN." >&2
    exit 1
    ;;
esac

if getent group sing-box >/dev/null 2>&1; then
  chown root:sing-box "$CONF"
  chmod 640 "$CONF"
else
  chmod 600 "$CONF"
fi
chmod 600 "$SECRETS"

shopt -s nullglob
for extra in "$SB_DIR"/*.json; do
  if [[ "$(basename "$extra")" != "config.json" ]]; then
    echo "Move this extra JSON file out of ${SB_DIR} before starting: ${extra}" >&2
    echo "sing-box loads every JSON file in that directory." >&2
    exit 1
  fi
done
shopt -u nullglob

if ! "$SINGBOX" check -C "$SB_DIR" --disable-color; then
  echo "sing-box rejected the config. The service was not started." >&2
  exit 1
fi

install -d -m 0755 /etc/sysctl.d /etc/modules-load.d
install -m 0644 "$ROOT/templates/sysctl/90-bbr.conf" /etc/sysctl.d/90-bbr.conf
install -m 0644 "$ROOT/templates/modules-load/bbr.conf" /etc/modules-load.d/bbr.conf
if ! modprobe tcp_bbr; then
  echo "tcp_bbr did not load. The VPN still runs. Speed tuning was skipped." >&2
fi
modprobe sch_fq >/dev/null 2>&1 || true
if ! sysctl -p /etc/sysctl.d/90-bbr.conf >/dev/null; then
  echo "Could not turn on BBR. The VPN still runs." >&2
fi

install -m 0755 "$ROOT/scripts/vpn-client-link" /usr/local/bin/vpn-client-link
install -m 0755 "$ROOT/scripts/cf-ddns" /usr/local/bin/cf-ddns

"$SYSTEMCTL" enable sing-box
if ! "$SYSTEMCTL" restart sing-box; then
  echo "sing-box did not start. Last log lines:" >&2
  journalctl -u sing-box -n 20 --no-pager --no-full >&2 || true
  exit 1
fi
"$SYSTEMCTL" is-active --quiet sing-box

ddns_ready=0
if [[ -f "$CF_ENV" ]]; then
  ddns_out=$(python3 "$PY" ddns-status "$CF_ENV")
  ddns_line=${ddns_out%%$'\n'*}
  ddns_name=$(printf '%s\n' "$ddns_out" | sed -n 's/^record=//p')
  if [[ "$ddns_line" == "ready" ]]; then
    case "$ddns_name" in
      ""|-|example.com|*.example.com|*.example|*"<"*|*"YOUR_"*|*"REPLACE_ME"*)
        echo "Cloudflare file is present, but the hostname is not ready. DNS timer not started." >&2
        ;;
      *)
        install -m 0644 "$ROOT/templates/systemd/cf-ddns.service" /etc/systemd/system/cf-ddns.service
        install -m 0644 "$ROOT/templates/systemd/cf-ddns.timer" /etc/systemd/system/cf-ddns.timer
        "$SYSTEMCTL" daemon-reload
        "$SYSTEMCTL" enable cf-ddns.timer
        "$SYSTEMCTL" start cf-ddns.timer
        if "$SYSTEMCTL" start cf-ddns.service; then
          ddns_ready=1
        else
          echo "cf-ddns failed. The VPN is still running. Check the token, zone id, and hostname." >&2
        fi
        ;;
    esac
  fi
fi

if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  echo "ufw is on. This installer did not change firewall rules." >&2
  echo "The VPN needs TCP 443 allowed. Keep SSH limited to your home network." >&2
fi

ver=$("$SINGBOX" version | awk 'NR==1 {print $3}')
echo
echo "sing-box ${ver} is running."
echo "People already added:"
names=$(python3 "$PY" list "$CONF" || true)
if [[ -z "$names" ]]; then
  echo "  (none yet)"
else
  printf '%s\n' "$names" | sed 's/^/  /'
fi
echo
echo "Next:"
echo "  1. On the router, reserve the Pi's address and forward TCP 443 only. See docs/03-router-and-public-ip.md"
echo "  2. Create the Cloudflare hostname (grey cloud) and save the token. See docs/05-domain-and-ddns.md"
if [[ "$ddns_ready" -eq 0 ]]; then
  echo "     Then run: sudo ./install.sh"
  echo "     That second run starts the DNS timer. It does not replace existing keys."
fi
echo "  3. Add a person: sudo ${ROOT}/scripts/add-user.sh alice"
echo "  4. As your normal user, not sudo: vpn-client-link alice"
echo
echo "Do not paste ${SECRETS} or ${CONF} into chat or email. They contain the private key."
