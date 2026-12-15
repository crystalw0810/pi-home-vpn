# Add people and devices

One person gets one login. Every phone and computer that person uses shares that login. A second person gets their own name.

Names are short: a letter, then letters, numbers, or underscore. `alice` is good. `Alice` and `sam phone` are not.

## 1. Add the person

On the Pi:

```bash
cd ~/pi-home-vpn
sudo ./scripts/add-user.sh alice
```

The script backs up the current files to `/var/backups/pi-home-vpn/`, adds `UUID_alice` to the secrets file, adds the person to the config with flow `xtls-rprx-vision`, runs `sing-box check`, and restarts. Running it again prints `user alice already exists` and changes nothing.

**Check:**

```bash
systemctl is-active sing-box
python3 ~/pi-home-vpn/scripts/lib/config.py list /etc/sing-box/config.json
sudo python3 ~/pi-home-vpn/scripts/lib/config.py secret-names /etc/sing-box/secrets.env
```

`list` prints `alice`. `secret-names` includes `UUID_alice` and does not print the id.

## 2. Make the links and QR codes

As your **normal user**, not sudo:

```bash
vpn-client-link alice
```

It asks for your password so it can read the secrets file, then writes:

- `~/vpn-clients/alice/alice.txt` and `.png` — standard link for v2rayNG, sing-box, V2Box, and Hiddify
- `~/vpn-clients/alice/alice-shadowrocket.txt` and `.png` — Shadowrocket only

It also prints two QR codes in the terminal. A third word is an optional label, still the same login:

```bash
vpn-client-link alice "$(cat /etc/sing-box/public_host)" phone
```

That writes `alice-phone.txt` with a label, still the same login. Leave the host out and the command reads `/etc/sing-box/public_host` on its own.

**Check:** `ls -l ~/vpn-clients/alice` shows the four files, mode `-rw-------`.

To copy a PNG to your computer:

```bash
scp <PI_USER>@<PI_LAN_IP>:vpn-clients/alice/alice.png .
```

These files are the keys to that person's VPN. They stay on the Pi and on that person's phone. They do not go in this git repo, in email, or in a shared chat log.

## 3. Put it on a device

Use the **standard** QR or `.txt` link unless the app is Shadowrocket.

**Android, v2rayNG.** Install v2rayNG. Tap `+`, import from the clipboard or scan the QR. Connect. Turn Wi-Fi off so the phone uses mobile data.

**iPhone, V2Box or Hiddify.** Import the standard link or scan the QR. Connect on mobile data.

**Computers, sing-box.** Import the standard link.

**iPhone, Shadowrocket.** Use the Shadowrocket QR or `.txt`, not the standard one. Shadowrocket is a paid app. If a server will not delete because it says it is in use, select a different server first, then delete.

The link says `fp=chrome` (client fingerprint) and uses REALITY with `www.microsoft.com`. You do not type those by hand if you scan the QR.

**Check:** Wi-Fi off, VPN on, open `https://ifconfig.me` in the phone's browser. The address is your home public IPv4 (the same one `curl -4 -fsS https://ifconfig.me` prints on the Pi). Then turn the VPN off and reload; the address should change to the phone's mobile address.

## 4. Remove a person

Lost phone, or someone who should no longer have access:

```bash
sudo ./scripts/remove-user.sh alice
```

The old link stops working as soon as sing-box restarts. Delete `~/vpn-clients/alice` on the account that created it, and delete the server inside the apps. Add them again if they still need access; that creates a new id.

**Check:** `python3 ~/pi-home-vpn/scripts/lib/config.py list /etc/sing-box/config.json` no longer prints that name, and `systemctl is-active sing-box` still prints `active`.
