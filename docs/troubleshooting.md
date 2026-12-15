# Troubleshooting

Run the check from the page you were on before you change anything. Do not paste `config.json`, `secrets.env`, `cloudflare.env`, or the files in `~/vpn-clients/` into chat.

## sing-box is not active

```bash
systemctl status sing-box --no-pager
journalctl -u sing-box -n 30 --no-pager --no-full
python3 ~/pi-home-vpn/scripts/lib/config.py classify /etc/sing-box/config.json
sudo sing-box check -C /etc/sing-box --disable-color
```

`classify` must print `ours`. `stock-sample` means the package sample is still in place. `template` means the placeholder config was never filled in. For either one, run `sudo ./install.sh` again and do not start the service until it prints `ours`.

`sing-box check` prints nothing when the config is valid. `FATAL` means stop and read the line. A backup of the last edit is in `/var/backups/pi-home-vpn/`. Those backups contain secrets. Leave them on the Pi.

If port 443 is already taken:

```bash
sudo ss -lptn 'sport = :443'
```

## The phone will not connect

- The phone must be on mobile data for the test, not the home Wi-Fi. From inside the house you are testing a different path.
- `timedatectl` shows the clock synchronized. A clock that is off by more than a couple of minutes fails the REALITY login.
- Cloudflare cloud icon is grey. Orange breaks this VPN.
- The link was made for the right app. Shadowrocket needs the Shadowrocket file, not the standard one.
- The hostname in the link matches `cat /etc/sing-box/public_host`.
- `systemctl is-active sing-box` is `active`, and `ss -lnt | grep ':443'` shows a listener.
- The router's forward still points at the Pi's current address, TCP 443 only.

## DNS did not update

```bash
systemctl status cf-ddns.service --no-pager
```

A line that says `cloudflare error` with code `10000` usually means the token is wrong or lacks **Zone / DNS / Edit**. Save a new token with the `read -rsp` steps in [domain and dynamic DNS](05-domain-and-ddns.md). The script refuses names that still look like examples (`example.com`).

`unchanged <YOUR_HOSTNAME> = <ip>` means Cloudflare already has the right address.

## Thousands of rejected connections

Within hours of opening 443, the journal fills with rejected probes: Shodan and other scanners, cloud hosts, and active probes from many networks. REALITY rejects them. They are not a break-in.

Leave port 443 out of fail2ban and out of any "ban this IP" list. On a lossy link your own family's retries look like bad clients, and a ban locks them out.

The optional log summary counts these under "Unknown clients / probes".

## Slow on a long or congested route

That matches the path between your users and your home ISP, not a broken Pi. Read [speed](08-speed-and-moving.md). Confirm BBR is on before you rent a relay.

## Shadowrocket says the server is in use

Select a different server, then delete the one you wanted to remove.

## You cannot SSH

You need to be on the home network (or on the home Wi-Fi). Port 22 is not forwarded, on purpose. If a key login fails, the router device list still shows the Pi. A monitor and keyboard on the Pi 400 can log in locally and fix `/etc/ssh/sshd_config.d/10-keys-only.conf`.

## Logs did not upload

The VPN can be healthy while this fails.

```bash
systemctl status vpn-logs.service --no-pager
```

`low disk space, skipping` means free space on `/var/lib/vpn-logs` was under 200 MB. `Permission denied` from git means the deploy key is not on the private repo, or write access is off. A day with no traffic and no probes produces no folder. The service retries a failure every 20 minutes, up to 4 times in 6 hours, then stops until the next scheduled day.

```bash
sudo python3 /usr/local/lib/vpn-logs/vpn_logs.py --dry-run
```

## You want a new sing-box version

```bash
sudo apt-mark unhold sing-box
sudo apt-get update
sudo apt-get install sing-box
sudo sing-box check -C /etc/sing-box --disable-color
sudo systemctl restart sing-box
```

If the check prints `FATAL`, reinstall `1.14.6` (`sudo apt-get install sing-box=1.14.6`) and hold it again. This guide was written against 1.14.6.
