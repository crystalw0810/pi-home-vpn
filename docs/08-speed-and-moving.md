# Speed, long distances, and moving house

## BBR

`install.sh` turns on BBR congestion control (`fq` + `tcp_bbr`). It helps on long paths that drop packets, including long-distance or congested international routes. It is already part of the working setup.

**Check:**

```bash
sysctl net.ipv4.tcp_congestion_control
sysctl net.core.default_qdisc
```

You want `bbr` and `fq`. The files are `/etc/sysctl.d/90-bbr.conf` and `/etc/modules-load.d/bbr.conf`.

## Speed on a long or congested route

At busy hours, speed for someone far from the house is limited by the route between their network and your home connection. The Pi is not the bottleneck. Commercial VPN companies buy better routes for this reason.

Try them in this order:

1. **BBR.** Already on. It helps a lossy path. It does not buy a better route.
2. **Hysteria2.** A UDP-based protocol. It is not installed here. On some routes UDP is throttled during the same busy hours when the TCP path is slow, so it may not help at the worst time. This guide does not open UDP.
3. **A relay VPS** in a region with a good route to your users, about $11–40 a month. The VPS only forwards TCP 443 to the home Pi. Phones connect to the VPS. Websites still see your **home** address, because the VPN ends at the Pi. This closes most of the gap. Cloudflare's CDN cannot do this job for REALITY.

The relay was not part of the tested Pi install. Skip it unless speed on that route is actually a problem. A minimal forward, on the VPS, looks like this and is not started by `install.sh`:

```bash
sudo apt-get install -y socat
sudo socat TCP-LISTEN:443,reuseaddr,fork TCP:<YOUR_HOSTNAME>:443
```

Then make the phone link with the VPS name:

```bash
vpn-client-link alice <VPS_HOSTNAME>
```

The home hostname must already point at the house, and TCP 443 must already be forwarded to the Pi. Put `socat` under systemd if you keep the relay; the command above stops when you log out.

## Moving house

- `cf-ddns` publishes the new public IP. Phones that use `<YOUR_HOSTNAME>` keep the same link.
- You need a real public IPv4 at the new place, a DHCP reservation for the Pi, and TCP 443 forwarded again. [Same checks as before](03-router-and-public-ip.md).
- Links that were built with a raw IP must be remade: `vpn-client-link <name> <YOUR_HOSTNAME>`.

## After a power cut

`sing-box` is enabled, and the DNS timer is enabled. When power and internet return, they start on their own. The log timer is enabled too, if you installed it, and it will catch up days that are still in the 7-day journal.

**Check:**

```bash
systemctl is-enabled sing-box
systemctl is-enabled cf-ddns.timer
systemctl is-active sing-box
```

You want `enabled`, `enabled`, and `active`.
