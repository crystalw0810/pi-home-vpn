# Domain and dynamic DNS

Phones should use a name (`home.example.com`), not a raw IP. When your ISP changes the home IP, the Pi updates Cloudflare and the phones keep working.

The cloud icon for this record stays **grey** (DNS only). An orange cloud sends people to Cloudflare and breaks REALITY. Cloudflare's proxy cannot sit in front of this VPN.

`<YOUR_DOMAIN>` is the domain you bought, such as `example.com`. `<YOUR_HOSTNAME>` is the full name, such as `home.example.com`.

## 1. Create the DNS record

In the Cloudflare dashboard:

1. Add `<YOUR_DOMAIN>` to Cloudflare and use the nameservers Cloudflare gives you.
2. Open the domain → **DNS** → **Add record**.
3. Type **A**. Name: `home`. IPv4 address: `192.0.2.1` is fine for now; the script replaces it. Proxy status: **DNS only** (grey cloud). TTL: 1 minute if you can set it; otherwise Auto. The script sets TTL 60.
4. Save. Click the cloud until it is grey if it came up orange.

**Check:** the record `home.<YOUR_DOMAIN>` is listed, the cloud icon is grey, and the type is A.

## 2. Create a token that can only edit DNS

1. Cloudflare profile → **API Tokens** → **Create Token**.
2. Use the **Edit zone DNS** template, or a custom token with permission **Zone / DNS / Edit**, and only the zone for `<YOUR_DOMAIN>`.
3. Create it and copy the token. Cloudflare shows it once. Do not paste it into chat.
4. On the domain overview page, copy the **Zone ID** (a 32-character hex string). The zone id is not the token.

## 3. Save the token on the Pi without echoing it

Paste this into the SSH window. The token prompt does not show what you type. `read -rsp` is what keeps it off the screen and out of shell history.

```bash
umask 077
read -rsp 'Cloudflare token: ' CF_TOKEN
echo
read -rp 'Zone ID: ' CF_ZONE_ID
read -rp 'DNS name: ' CF_RECORD
export CF_TOKEN CF_ZONE_ID CF_RECORD
if [[ -z "$CF_TOKEN" || -z "$CF_ZONE_ID" || -z "$CF_RECORD" ]]; then
  echo "A value was empty. Nothing was saved."
elif [[ "$CF_TOKEN" == *[\'\"\$\`]* || "$CF_ZONE_ID" == *[\'\"\$\`]* || "$CF_RECORD" == *[\'\"\$\`]* ]]; then
  echo "Unexpected character. Nothing was saved."
else
  tmp=$(mktemp)
  python3 - "$tmp" <<'PY'
import os, sys
path = sys.argv[1]
with open(path, "w") as fh:
    fh.write(
        "CF_TOKEN='%s'\nCF_ZONE_ID='%s'\nCF_RECORD='%s'\n"
        % (os.environ["CF_TOKEN"], os.environ["CF_ZONE_ID"], os.environ["CF_RECORD"])
    )
PY
  sudo install -m 600 -o root -g root "$tmp" /etc/sing-box/cloudflare.env
  rm -f "$tmp"
  printf '%s\n' "$CF_RECORD" | sudo tee /etc/sing-box/public_host >/dev/null
  sudo chmod 644 /etc/sing-box/public_host
  echo "saved"
fi
unset CF_TOKEN CF_ZONE_ID CF_RECORD
```

When it asks for the DNS name, type your real full hostname, such as `home.example.com`. That example name is only an illustration. The update script refuses names under `example.com`, so a copied placeholder cannot be published.

**Check:** this prints `ready`, your hostname, `token=set`, and `zone=set`. It does not print the token.

```bash
sudo python3 ~/pi-home-vpn/scripts/lib/config.py ddns-status /etc/sing-box/cloudflare.env
cat /etc/sing-box/public_host
sudo stat -c '%a %U %G' /etc/sing-box/cloudflare.env
```

The mode is `600 root root`.

## 4. Start the timer

```bash
cd ~/pi-home-vpn
sudo ./install.sh
```

The second run keeps your keys. It installs `cf-ddns` and a timer: one minute after boot, then every five minutes.

**Check:**

```bash
systemctl is-enabled cf-ddns.timer
systemctl is-active cf-ddns.timer
systemctl start cf-ddns.service
systemctl status cf-ddns.service --no-pager
```

You want `enabled`, `active`, and a status line like `unchanged home.example.com = 203.0.113.10` or `updated ...`. The address should match:

```bash
curl -4 -fsS https://ifconfig.me
echo
getent ahostsv4 "$(cat /etc/sing-box/public_host)"
```

DNS can take a minute. If `getent` shows the old address, wait one minute and try again. In Cloudflare the A record matches the `curl` address, TTL is 60, and the cloud is still grey.

The timer comes back after a power cut. When you move house, the same timer publishes the new public IP. Phones that use the hostname do not need a new link. Phones that were given a raw IP do. See [moving](08-speed-and-moving.md).
