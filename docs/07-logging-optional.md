# Optional daily logs

A separate job reads the sing-box journal, writes a short summary, and pushes it to a **private** GitHub repo. It does not change the VPN. If it fails, phones keep working.

What a summary contains, per person: connection counts, source IPs, top destination names, failures, and unknown probes. Domain names appear only when the client sends them. A connection to a bare IP is listed as that IP. sing-box does not log byte counts, and the summary does not contain page contents, the private key, or UUIDs.

The job runs as user `vpnlogs` (also in the `systemd-journal` group) at about **00:10** in the Pi's timezone, plus up to two minutes of delay. It is low priority: nice 19, idle disk, 20% CPU, 256 MB memory, 300 second timeout. It skips the run if the disk has under 200 MB free. It skips a day that had no traffic and no probes. It looks back 7 days, so a day missed because the Pi was off still gets uploaded. The journal itself is capped at about 7 days and 200 MB. That cap is for the whole Pi, not only the VPN. The GitHub repo is the long-term copy.

A failed upload retries every 20 minutes, at most 4 times in 6 hours.

## 1. Create a private repo

On GitHub, create a new repository. Set it to **Private**. No need to add a README. This guide calls it `<GITHUB_USER>/<LOGS_REPO>`.

## 2. Install the job

On the Pi:

```bash
cd ~/pi-home-vpn
sudo ./scripts/vpn-logs/install.sh git@github.com:<GITHUB_USER>/<LOGS_REPO>.git
```

The script creates user `vpnlogs`, a write-only deploy key at `/etc/vpn-logs/deploy_key` (no passphrase, so the timer can use it), GitHub's current SSH host keys, and the systemd timer. SSH to GitHub uses `ssh.github.com` port **443**, because some networks block port 22. The script prints the **public** key. It does not print the private key.

The script also restarts `systemd-journald` so the 7-day / 200 MB cap in `templates/journald/50-vpn-logs.conf` takes effect.

**Check:** `systemctl is-enabled vpn-logs.timer` prints `enabled`. `ls -l /etc/vpn-logs/deploy_key` shows mode `-rw-------` and owner `vpnlogs`.

## 3. Allow that key to write to the repo

GitHub → the logs repo → **Settings** → **Deploy keys** → **Add deploy key**. Title: `pi-vpn-logs`. Paste the public key the script printed. Check **Allow write access**. Save.

Do not add this key to your personal GitHub account. It should only be able to write to this one private repo.

**Check:** this should say you authenticated, then refuse a shell (that refusal is the success text):

```bash
sudo -u vpnlogs ssh -i /etc/vpn-logs/deploy_key -o IdentitiesOnly=yes -o BatchMode=yes \
  -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/etc/vpn-logs/known_hosts \
  -o HostName=ssh.github.com -o Port=443 -o HostKeyAlias=github.com -T git@github.com
```

You want `successfully authenticated` and the name of the logs repo. `Permission denied` means the deploy key is missing or write access was not checked.

## 4. Upload once, then let the timer do it

A dry run writes files on the Pi and does not touch GitHub:

```bash
sudo python3 /usr/local/lib/vpn-logs/vpn_logs.py --dry-run
sudo find /var/lib/vpn-logs/preview -type f
```

If the VPN has never had a connection or a probe, the command prints nothing and the preview folder is absent. That is a skip, not a failure. After port 443 has been open, probes alone are enough to make a summary.

When the dry run looks right:

```bash
sudo systemctl start vpn-logs.service
sudo systemctl status vpn-logs.service --no-pager
```

**Check:** the status says it uploaded a date, or it exited 0 because there was nothing new. The private repo contains `logs/YYYY/MM/YYYY-MM-DD/summary.md` and `raw.log.gz`, plus a `README.md` from `scripts/vpn-logs/README.repo.md`.

A mid-day snapshot (replaced that night) is:

```bash
sudo python3 /usr/local/lib/vpn-logs/vpn_logs.py --today
```

The summary's first lines say which timezone the clock is in. Set that with `timedatectl` ([prepare the Pi](02-prepare-the-pi.md)). The working Pi uses `America/Los_Angeles`.

Leave sing-box's log level at `info` with timestamps on. A quieter log makes these summaries empty.
