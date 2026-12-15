#!/bin/bash
# Optional: daily private log upload. The VPN does not depend on this.
# Usage: sudo ./scripts/vpn-logs/install.sh git@github.com:<GITHUB_USER>/<LOGS_REPO>.git
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run this with sudo." >&2
  exit 1
fi
REPO=${1:-}
if [[ ! "$REPO" =~ ^git@github.com:[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\.git$ ]]; then
  echo "usage: sudo ./scripts/vpn-logs/install.sh git@github.com:<GITHUB_USER>/<LOGS_REPO>.git" >&2
  echo "Create that GitHub repo first, and set it to Private." >&2
  exit 1
fi

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y git python3 openssh-client

if ! getent group systemd-journal >/dev/null; then
  echo "The systemd-journal group is missing, so the log reader cannot be installed." >&2
  exit 1
fi
if ! id vpnlogs >/dev/null 2>&1; then
  useradd --system --home-dir /var/lib/vpn-logs --shell /usr/sbin/nologin vpnlogs
fi
usermod -aG systemd-journal vpnlogs
install -d -o vpnlogs -g vpnlogs -m 750 /var/lib/vpn-logs
install -d -o root -g vpnlogs -m 750 /etc/vpn-logs

if [[ ! -f /etc/vpn-logs/deploy_key ]]; then
  ssh-keygen -t ed25519 -f /etc/vpn-logs/deploy_key -N "" -C "pi-vpn-logs" -q
fi
chown vpnlogs:vpnlogs /etc/vpn-logs/deploy_key /etc/vpn-logs/deploy_key.pub
chmod 600 /etc/vpn-logs/deploy_key
chmod 644 /etc/vpn-logs/deploy_key.pub

python3 - /etc/vpn-logs/known_hosts <<'PY'
import base64, hashlib, json, sys, urllib.request
dest = sys.argv[1]
with urllib.request.urlopen("https://api.github.com/meta", timeout=30) as resp:
    meta = json.load(resp)
keys = meta["ssh_keys"]
fp = meta["ssh_key_fingerprints"]["SHA256_ED25519"].rstrip("=")
ed = next(key for key in keys if key.startswith("ssh-ed25519 "))
raw = base64.b64decode(ed.split()[1])
digest = base64.b64encode(hashlib.sha256(raw).digest()).decode().rstrip("=")
if digest != fp:
    raise SystemExit("GitHub SSH key does not match the published fingerprint")
with open(dest, "w") as fh:
    for key in keys:
        fh.write(f"github.com {key}\n")
PY
chown root:vpnlogs /etc/vpn-logs/known_hosts
chmod 644 /etc/vpn-logs/known_hosts

umask 077
printf 'VPN_LOGS_REPO=%s\n' "$REPO" > /etc/vpn-logs/repo.env
chown root:root /etc/vpn-logs/repo.env
chmod 600 /etc/vpn-logs/repo.env

install -d -m 0755 /usr/local/lib/vpn-logs
install -m 0755 "$ROOT/scripts/vpn-logs/vpn_logs.py" /usr/local/lib/vpn-logs/vpn_logs.py
install -m 0644 "$ROOT/scripts/vpn-logs/README.repo.md" /usr/local/lib/vpn-logs/README.repo.md
install -m 0644 "$ROOT/templates/systemd/vpn-logs.service" /etc/systemd/system/vpn-logs.service
install -d -m 0755 /etc/systemd/system/vpn-logs.service.d
install -m 0644 "$ROOT/templates/systemd/vpn-logs.service.d/retry.conf" \
  /etc/systemd/system/vpn-logs.service.d/retry.conf
install -m 0644 "$ROOT/templates/systemd/vpn-logs.timer" /etc/systemd/system/vpn-logs.timer
install -d -m 0755 /etc/systemd/journald.conf.d
install -m 0644 "$ROOT/templates/journald/50-vpn-logs.conf" \
  /etc/systemd/journald.conf.d/50-vpn-logs.conf

echo "Applying the 7-day / 200 MB journal cap (restarts journald)."
systemctl restart systemd-journald
systemctl daemon-reload
systemctl enable vpn-logs.timer
systemctl start vpn-logs.timer

echo
echo "Log upload is scheduled for about 00:10 in the Pi's timezone."
echo "The VPN keeps running even if this job fails."
echo
echo "Add this PUBLIC key to the private repo as a deploy key with write access."
echo "GitHub: Settings, Deploy keys, Add deploy key, Allow write access."
echo "Do not add it to your personal GitHub account."
echo
cat /etc/vpn-logs/deploy_key.pub
echo
echo "After the key is saved on GitHub, test the login (a 'successfully authenticated' line is success):"
echo "  sudo -u vpnlogs ssh -i /etc/vpn-logs/deploy_key -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/etc/vpn-logs/known_hosts -o HostName=ssh.github.com -o Port=443 -o HostKeyAlias=github.com -T git@github.com"
echo
echo "Then upload once:"
echo "  sudo systemctl start vpn-logs.service"
echo "  sudo systemctl status vpn-logs.service --no-pager"
