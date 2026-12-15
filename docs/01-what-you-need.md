# What you need

A small computer at home, a real public IPv4 address, and a domain name. The VPN in this guide is the one already running on a Raspberry Pi 400.

## Hardware and system

- A Raspberry Pi 400 (the keyboard model is fine). It runs headless: power and a network cable, no monitor after the first setup.
- A power supply that can actually feed the Pi. A weak charger causes random reboots.
- Ethernet if you can run a cable. Wi-Fi works, Ethernet stays up more often.
- A microSD card with **Raspberry Pi OS 64-bit**, based on Debian 13 (trixie). The working Pi is `aarch64` and has Python 3.13.
- A computer you already use (Windows, Mac, or Linux) so you can SSH in.

## Network

- A router you can log in to. The steps later use an **AT&T BGW320** (home fiber) as the example. Other routers need the same two jobs: keep the Pi's address fixed, and forward TCP 443.
- A **real public IPv4 address**. Port forwarding does nothing if the ISP shares your address (CGNAT). [How to check](03-router-and-public-ip.md).
- A domain on Cloudflare, for a name that keeps working when the home IP changes. The working record is `home.<YOUR_DOMAIN>`, DNS-only, TTL 60 seconds.

## Later, for the phones

- One name per person (`alice`, `sam`). That person uses the same login on every device.
- An app: v2rayNG (Android), V2Box or Hiddify or sing-box (iPhone and computers), or Shadowrocket (iPhone, paid, different link).

## Optional

- A private GitHub repo if you want a daily traffic summary. The VPN runs without it.

**Check:** you can point at the Pi, the power supply, the router, and (if you have one) the domain. If you do not know whether the IP is public, that is the first job in [router and public IP](03-router-and-public-ip.md), after the Pi is online.
