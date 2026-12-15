# Router and public IP

The Pi has to keep one address inside the house, and the internet has to be able to reach TCP port 443 on your public address. Check the public address **before** you spend time on port forwarding.

## 1. Is there a real public IPv4?

On the Pi:

```bash
curl -4 -fsS https://ifconfig.me
echo
```

On the router status page, find the WAN / Broadband IPv4 address. On an AT&T BGW320: `http://<ROUTER_IP>` (`<ROUTER_IP>` is the router's own LAN address, the "default gateway" your computer shows, also printed on the router label), then the status or broadband page. The access code is on the sticker on the gateway. It is not the Wi-Fi password.

The two addresses must be the **same**.

These ranges are not a public address you can forward:

| Address starts with | What it is |
| --- | --- |
| `10.` | private |
| `192.168.` | private |
| `172.16.` through `172.31.` | private |
| `100.64.` through `100.127.` | CGNAT (a shared ISP address) |

**Check:** the Pi's `curl` address and the router's WAN address are the same, and they are not in the table above. If the router shows a public address but `curl` shows a different one, you are still behind another NAT. Forwarding on your router will not be enough.

If you are in the table, ask the ISP for a public IPv4. This VPN cannot be reached from outside without one.

## 2. Keep the Pi's address fixed

Do this after the Pi is online. The forward you add later must point at an address that does not change.

**AT&T BGW320**

1. Open `http://<ROUTER_IP>`.
2. **Home Network** → **IP Allocation**.
3. Find `pi-vpn`.
4. Choose **Allocate**, and pick the address the Pi already has (`<PI_LAN_IP>`).

On another router this is called a DHCP reservation or a fixed allocation. Use that. A "static IP" typed only on the Pi, with no reservation, is easy to get wrong. The reservation is the method this setup uses.

**Check:** reboot the Pi (`sudo reboot`), SSH in again, and `hostname -I` still shows `<PI_LAN_IP>`.

## 3. Forward TCP 443

Do this **after** [install](04-install-vpn.md), so the program listening on 443 is the VPN and not a sample config.

**AT&T BGW320**

The gateway splits this into two steps.

1. **Firewall** → **NAT/Gaming**. Enter the Device Access Code from the sticker if asked.
2. **Custom Services**. Name: `vpn`. Global port range: `443` to `443`. Base host port: `443`. Protocol: **TCP**. Add.
3. Return to NAT/Gaming. Service: `vpn`. Needed by device: the Pi. Add, then Save.

If your firmware shows **Networking** → **Port forwarding** instead, add one rule: protocol TCP, external port 443, internal address `<PI_LAN_IP>`, internal port 443.

Forward **only** TCP 443. Do not add UDP. Do not add port 22.

**Check:** on the Pi, after install:

```bash
ss -lnt | grep ':443'
```

You should see a line with `:443`. From a phone on mobile data (Wi-Fi off), the real test is in [add people](06-add-users-and-devices.md): the phone connects and a "what is my IP" page shows the home public address.

## IPv6

The VPN listens on IPv4 and IPv6 (`::`). The forward above is the IPv4 path. If the Pi also has a public IPv6 address, port 443 is reachable over IPv6 with the same login check. You do not have to set that up for this guide.
