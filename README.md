# A home VPN on a Raspberry Pi 400

This is a guide and a set of scripts for a VPN that runs on a Raspberry Pi at home. Phones and laptops connect to the Pi. Websites then see your normal home internet address. The steps match a setup that is already running: a headless Raspberry Pi 400, Debian 13 (trixie, 64-bit), sing-box 1.14.6, a Cloudflare hostname, and optional private logs. It is written for a family, and for an assistant following the steps for them.

```mermaid
flowchart LR
  phone[Phone or laptop] --> net[Internet]
  net --> router[Home router]
  router --> pi[Raspberry Pi 400]
  pi --> sites[Internet and websites]
```

The phone reaches your home router over the internet. The router forwards only TCP port 443 to the Pi. The Pi checks the login and opens the rest of the connection out through your home internet.

## Quick start

Do these in order. Each page has a **Check** line so you know it worked before you continue.

1. [What you need](docs/01-what-you-need.md) — Pi, power, a real public IPv4, a domain.
2. [Prepare the Pi](docs/02-prepare-the-pi.md) — install the OS, then `ssh <PI_USER>@<PI_LAN_IP>` from Windows, Mac, or Linux.
3. [Router and public IP](docs/03-router-and-public-ip.md) — reserve the Pi's address. Forward TCP 443 only after the VPN is installed.
4. [Install the VPN](docs/04-install-vpn.md) — `sudo ./install.sh`
5. [Domain and dynamic DNS](docs/05-domain-and-ddns.md) — grey cloud, token saved with `read -rsp`.
6. [Add people and phones](docs/06-add-users-and-devices.md) — one login per person, same login on all their devices.
7. [Optional logs](docs/07-logging-optional.md) — a private GitHub repo. The VPN does not need this.
8. [Speed, long distances, moving house](docs/08-speed-and-moving.md)

If something fails, use [troubleshooting](docs/troubleshooting.md). If an assistant is doing the typing, start at [AI-HANDOFF.md](AI-HANDOFF.md).

## Why a home VPN? (vs commercial VPNs)

**Pros**

- The exit address is a normal home address used only by your family. REALITY makes the login look like ordinary TLS to a large site (`www.microsoft.com`). On a network that blocks specific IPs, domains, or protocols, that is much harder to detect or block than the shared addresses of a commercial VPN.
- Banks, streaming sites, and Google see a normal home connection, so you get fewer captchas and fewer "VPN blocked" pages.
- The logs are yours, in a private repo if you turn that on. You do not have to trust a company's "we keep no logs" promise.
- After the Pi and the domain, the running cost is about zero. One setup covers the whole family.

**Cons**

- On a long-distance or congested international route, speed at busy hours is limited by your home ISP's path. Commercial VPNs buy faster routes. A relay VPS in a region with a good route to your users closes most of that gap. See [speed](docs/08-speed-and-moving.md).
- Everyone exits in one place: your house.
- If the power, the home internet, or the Pi goes down, everyone loses the VPN at once.
- Family traffic shares your home upload speed.
- You are the admin. Updates and security are your job.
- All VPN traffic leaves from your home IP address. That address is tied to your house.

## Security notes

- On the router, forward **TCP 443 only**. Leave SSH (port 22) inside the house. Use SSH keys.
- `/etc/sing-box/secrets.env` and `/etc/sing-box/cloudflare.env` are mode `600`. The VPN config holds the REALITY private key; the installer makes it mode `640` and owned by `root:sing-box`. Clients receive the public key, never the private key.
- One random id (a UUID) per person. Use it on all of that person's devices. If a phone is lost, remove that person and add them again so the old link dies.
- The Cloudflare token is allowed to edit DNS in this one zone and nothing else. The hostname stays DNS-only (grey cloud). An orange cloud breaks the VPN.
- Port 443 will collect thousands of rejected probes. That is normal. Leave 443 out of fail2ban; a ban would lock out your own family on a bad connection.
- The log repo, if you use one, stays private. This git repo stays free of secrets too. `.gitignore` blocks env files, keys, and the generated QR codes.

## What is in this repo

| Path | What it is |
| --- | --- |
| `install.sh` | Installs sing-box 1.14.6, keys, config, and BBR. Safe to run again. |
| `scripts/add-user.sh`, `scripts/remove-user.sh` | Add or remove a person. Backs up first, checks the config, restarts. |
| `scripts/vpn-client-link` | Writes a normal link, a Shadowrocket link, and QR codes. |
| `scripts/cf-ddns` | Updates the Cloudflare A record. |
| `scripts/vpn-logs/` | Optional daily summary uploader. |
| `templates/` | Config, env examples, and the systemd units from the working Pi. |
| `docs/` | The step-by-step guide. |

sing-box itself is not in this repo. `install.sh` installs it from the SagerNet apt repo. sing-box has its own license.

## Credit

The shape of this setup was inspired by [casavpn](https://github.com/zaitsew/casavpn) and by the [sing-box](https://github.com/SagerNet/sing-box) project.

## License

[MIT](LICENSE).
