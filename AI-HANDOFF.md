# AI handoff

You are setting up the home VPN in this repo on a Raspberry Pi 400. The human may not know Linux. Do one step, run the check, read the output, then go on. The docs are written for that pace: [01](docs/01-what-you-need.md) through [08](docs/08-speed-and-moving.md), then [troubleshooting](docs/troubleshooting.md).

The protocol is already decided. Do not redesign it.

- sing-box 1.14.6 from the SagerNet apt repo (`templates/sagernet.sources`)
- VLESS, REALITY, flow `xtls-rprx-vision`, TCP 443, SNI and handshake `www.microsoft.com`, client fingerprint `chrome`
- Private and LAN destinations rejected (`ip_is_private` → `reject`)
- One UUID per person, reused on all of that person's devices
- Secrets only on the Pi: `/etc/sing-box/secrets.env` and `/etc/sing-box/cloudflare.env`, mode `600`
- Hostname in `/etc/sing-box/public_host`, Cloudflare A record, grey cloud, TTL 60
- BBR (`fq` + `bbr`)
- Logs are optional and must not be required for the VPN to run

## Safety rules

Never print, quote, commit, screenshot, or log these:

- `/etc/sing-box/secrets.env`
- `/etc/sing-box/config.json` (it contains the REALITY private key and the UUIDs)
- `/etc/sing-box/cloudflare.env`
- `/etc/vpn-logs/deploy_key` (the `.pub` file is fine)
- `~/vpn-clients/` and any `vless://` link or QR

Forbidden commands (they dump secrets):

- `cat`, `less`, `head`, `tail`, or an editor on the files above
- `bash -x` on `install.sh`, `cf-ddns`, `vpn-client-link`, or the token prompt
- `journalctl` without a small `-n` limit, dumped in full into the chat
- `git add` of any env file, key, PNG, or client link

Safe checks:

```bash
python3 ~/pi-home-vpn/scripts/lib/config.py classify /etc/sing-box/config.json
python3 ~/pi-home-vpn/scripts/lib/config.py list /etc/sing-box/config.json
sudo python3 ~/pi-home-vpn/scripts/lib/config.py secret-names /etc/sing-box/secrets.env
sudo python3 ~/pi-home-vpn/scripts/lib/config.py ddns-status /etc/sing-box/cloudflare.env
sudo sing-box check -C /etc/sing-box --disable-color
systemctl is-active sing-box
sing-box version
```

`secret-names` and `ddns-status` print names and the words `set` / `missing`. They do not print values. `ddns-status` does print the hostname. That is OK.

More rules:

- The human types the Cloudflare token into the Pi prompt (`read -rsp`). Do not ask them to paste the token into the chat.
- Prefer a QR on the Pi's terminal, or `scp` of the PNG to the human's computer. Do not reprint a `vless://` link.
- Leave Cloudflare proxy off (grey cloud). Do not set `proxied` to true.
- Leave port 443 out of fail2ban and any IP ban list.
- Do not forward SSH. Do not set SSH to listen on the public internet.
- Do not open extra ports. The only forward is TCP 443 to the Pi.
- `install.sh` must replace the package's sample config before sing-box starts. If `classify` prints `stock-sample` or `template`, do not leave the service running; run `sudo ./install.sh` again.
- Backups in `/var/backups/pi-home-vpn/` contain secrets. Do not copy them off the Pi or print them.
- If a command fails, stop. Show the error. Do not keep going and do not "fix" it by weakening a check.
- Confirm with the human before rebooting the router, rebooting the Pi, or removing a person.
- Do not set up the relay VPS unless the human asks. It costs money and is not part of the tested install.
- Do not invent a UUID, a REALITY key, a short id, or a token. The scripts generate the first three. Cloudflare issues the token.

## Ask the human first

1. What is `<PI_USER>` (the account created in Raspberry Pi Imager)?
2. Is the Pi powered on and on the home network? If they do not know `<PI_LAN_IP>`, find it in the router device list (`pi-vpn`).
3. What router is it? The steps use an AT&T BGW320. Another router still needs a DHCP reservation and a TCP 443 forward.
4. Can they open the router admin page? You need that for the reservation and the forward.
5. Do they already have a domain on Cloudflare? What should `<YOUR_HOSTNAME>` be? Suggest `home.<YOUR_DOMAIN>`.
6. The first names or nicknames for each person. One name each. Same name on all of that person's devices.
7. Timezone of the house. The working Pi uses `America/Los_Angeles`.
8. Do they want optional logs? If yes, you need `<GITHUB_USER>/<LOGS_REPO>` as a new **private** repo.
9. Which devices (Android, iPhone, Windows, Mac), and whether any iPhone uses Shadowrocket.

Do not ask for the token, the zone id pasted into chat, or existing keys. Zone ID may be typed into the Pi prompt in the same step as the token.

## Order of work

Run commands on the Pi over SSH unless the line says "on the computer". SSH from Windows PowerShell, macOS, and Linux is the same:

```bash
ssh <PI_USER>@<PI_LAN_IP>
```

### A. Pi is reachable

Follow [02-prepare-the-pi.md](docs/02-prepare-the-pi.md).

**Check:** `uname -m` is `aarch64`, `python3 --version` is 3.13.x, `timedatectl` shows the right zone and `System clock synchronized: yes`. A second SSH window works with a key before you turn off password login. `ls ~/pi-home-vpn/install.sh` finds the script.

### B. Public IP, then reserve the Pi

Follow [03-router-and-public-ip.md](docs/03-router-and-public-ip.md) sections 1 and 2 only. Do the port forward in step E, after sing-box is the program on port 443.

**Check:** `curl -4 -fsS https://ifconfig.me` equals the router's WAN address, and that address is not `10.*`, `192.168.*`, `172.16.*`–`172.31.*`, or `100.64.*`–`100.127.*`. After a reboot, `hostname -I` is still `<PI_LAN_IP>`.

If the address is shared (CGNAT), stop. Tell the human a port forward will not work until the ISP gives a public IPv4. Do not pretend the VPN is reachable.

### C. Install

```bash
cd ~/pi-home-vpn
sudo ./install.sh
```

**Check:** version `1.14.6`, `systemctl is-active sing-box` is `active`, `classify` prints `ours`, congestion control is `bbr`, qdisc is `fq`, `ss -lnt` shows `:443`, `secret-names` lists `PRIVATE_KEY`, `PUBLIC_KEY`, `SHORT_ID`, `SNI`.

### D. Domain

Follow [05-domain-and-ddns.md](docs/05-domain-and-ddns.md). The human creates the grey-cloud A record and the token in the browser. They type the token at the Pi's `read -rsp` prompt.

Then:

```bash
sudo ./install.sh
```

**Check:** `ddns-status` prints `ready`, `token=set`, `zone=set`, and the real hostname. `systemctl is-enabled cf-ddns.timer` is `enabled`. `systemctl status cf-ddns.service --no-pager` says `unchanged` or `updated` or `created`, and the address matches `curl -4 -fsS https://ifconfig.me`. The Cloudflare cloud icon is grey.

### E. Forward TCP 443

Router: TCP 443 only, to `<PI_LAN_IP>` port 443. BGW320 details are in [03-router-and-public-ip.md](docs/03-router-and-public-ip.md). No UDP. No port 22.

**Check:** `ss -lnt | grep ':443'` on the Pi.

### F. People and phones

```bash
sudo ./scripts/add-user.sh <name>
```

Then, as the normal user (this will sudo itself):

```bash
vpn-client-link <name>
```

Have the human scan the QR. Shadowrocket uses the second QR. Test on mobile data: `https://ifconfig.me` shows the home public IP.

**Check:** `list` prints the name, `systemctl is-active sing-box` is `active`, the human confirms the IP test. You do not need to see the link.

### G. Logs, only if they asked

Follow [07-logging-optional.md](docs/07-logging-optional.md).

```bash
sudo ./scripts/vpn-logs/install.sh git@github.com:<GITHUB_USER>/<LOGS_REPO>.git
```

The human adds the printed **public** key as a deploy key with write access on the private repo. Then the SSH test, then `sudo systemctl start vpn-logs.service`.

**Check:** the service status is success, and the private repo has `logs/.../summary.md`. A dry run that prints nothing, before anyone has connected and before any probe has been logged, is a skip, not a failure.

## Done

All of these are true:

- `classify` prints `ours`
- `sing-box` version is `1.14.6` and `systemctl is-active sing-box` is `active`
- `systemctl is-enabled sing-box` and `systemctl is-enabled cf-ddns.timer` are `enabled`
- BBR is `bbr` / `fq`
- Each person the human named is in `list`
- The human has completed the mobile-data IP test on at least one phone
- The Cloudflare record is grey-cloud and matches the public IP
- No secret file is in `git status` on the computer that holds this repo

After a power cut the Pi should come back without you doing anything. You can confirm later with `systemctl is-active sing-box`.

## If you are unsure

Stop and ask. Do not guess a public IP, a zone id, a key, or a person's name. Do not switch SNI away from `www.microsoft.com`. Do not add a second inbound. Do not turn the log level below `info` if logs are installed.
