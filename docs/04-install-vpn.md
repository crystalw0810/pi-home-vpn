# Install the VPN

This installs sing-box **1.14.6** from the SagerNet apt repo, writes keys if they are missing, writes the config, turns on BBR, and starts the service. It does not open any firewall port. Running it again keeps existing keys and existing people.

The package also ships a sample config (a different proxy, on port 8080). `install.sh` replaces that sample before it starts the service. Do not start `sing-box` by hand before this script finishes.

## 1. Run the installer

On the Pi:

```bash
cd ~/pi-home-vpn
sudo ./install.sh
```

The script is finished when it prints `sing-box 1.14.6 is running.` and a short "Next" list. The first run has no people yet. That is expected. The port can be open while every login is still rejected.

**Check:**

```bash
sing-box version
systemctl is-active sing-box
python3 ~/pi-home-vpn/scripts/lib/config.py classify /etc/sing-box/config.json
sysctl net.ipv4.tcp_congestion_control
sysctl net.core.default_qdisc
ss -lnt | grep ':443'
sudo python3 ~/pi-home-vpn/scripts/lib/config.py secret-names /etc/sing-box/secrets.env
```

You want:

- `sing-box version 1.14.6`
- `active`
- `ours` (this means the config is the VPN, not the package sample)
- `bbr`
- `fq`
- a listening line with `:443`
- the names `PRIVATE_KEY`, `PUBLIC_KEY`, `SHORT_ID`, and `SNI`, with no values printed

`apt-mark showhold` includes `sing-box`. The hold is there so a casual `apt upgrade` does not swap the VPN version. To move off 1.14.6 later: `sudo apt-mark unhold sing-box`, install the new version, then `sudo sing-box check -C /etc/sing-box` before you restart.

Do not `cat` the config or the secrets file into chat, email, or a screenshot. The private key is in both the config and `secrets.env`.

## 2. What the installer did

- Added `/etc/apt/sources.list.d/sagernet.sources` and installed sing-box 1.14.6.
- Wrote `/etc/sing-box/secrets.env` (mode `600`) with `PRIVATE_KEY`, `PUBLIC_KEY`, `SHORT_ID`, and `SNI=www.microsoft.com`, if that file was missing.
- Wrote `/etc/sing-box/config.json` from `templates/config.json.template`.
- The service is the package unit: user `sing-box`, config directory `/etc/sing-box`. It loads every `.json` file in that directory, so secrets stay in `.env` files, not in extra JSON.
- Turned on BBR (`fq` + `bbr`) for long, lossy paths and congested international routes. Details are in [speed](08-speed-and-moving.md).
- Copied `vpn-client-link` and `cf-ddns` to `/usr/local/bin/`.
- Enabled `sing-box` so it comes back after a power cut.

Keys are created on the Pi:

- `sing-box generate reality-keypair` for the REALITY key pair
- `openssl rand -hex 8` for the short id
- `sing-box generate uuid` later, one per person

`SNI` stays `www.microsoft.com`. The login is disguised as a normal visit to that site. Changing it means making new phone links.

## 3. What you do next

Forward TCP 443 if you have not yet ([router](03-router-and-public-ip.md)), then [the domain](05-domain-and-ddns.md), then [a person](06-add-users-and-devices.md).
