# Prepare the Pi

Install the OS, find the Pi on your home network, and log in with SSH. Windows, macOS, and Linux all use the same `ssh` command. Later pages are typed **on the Pi**, in that SSH window, unless a step says "on your computer".

## 1. Write the SD card

On your computer, install [Raspberry Pi Imager](https://www.raspberrypi.com/software/).

1. Choose **Raspberry Pi OS (64-bit)**. The working system is Debian 13 (trixie).
2. Choose the SD card.
3. Open the settings (the gear, or "Edit settings") before you write:
   - hostname: `pi-vpn`
   - username: the account you want, called `<PI_USER>` in this guide
   - a password you can type
   - enable SSH (password is fine for this first boot; keys come next)
   - your timezone (the working Pi uses `America/Los_Angeles`; use the timezone of the house)
   - Wi-Fi only if you are not plugging in Ethernet
4. Write the card, put it in the Pi, connect Ethernet and power.

**Check:** the Pi has power and a link light on the network port. Give it two minutes for the first boot.

## 2. Find the Pi's address

On the router, open the device list and look for `pi-vpn`. On an AT&T BGW320 that page is `http://<ROUTER_IP>` → **Home Network** → **IP Allocation**. Write down the address. This guide calls it `<PI_LAN_IP>`.

**Check:** from your computer, this prints replies (the command is `ping` on Mac and Linux; on Windows PowerShell use the second line).

```bash
ping -c 3 <PI_LAN_IP>
```

```powershell
ping <PI_LAN_IP>
```

## 3. Log in

The command is the same on Windows PowerShell (OpenSSH is included), macOS Terminal, and Linux:

```bash
ssh <PI_USER>@<PI_LAN_IP>
```

Type `yes` if it asks to trust the host key, then the password from Imager.

**Check:** the prompt shows your username and `pi-vpn`. These two commands show the system this guide expects:

```bash
uname -m
python3 --version
```

`uname -m` prints `aarch64`. `python3 --version` prints Python 3.13.x.

## 4. Update and set the clock

```bash
sudo apt-get update
sudo apt-get upgrade -y
timedatectl
```

If the timezone is wrong:

```bash
timedatectl list-timezones
sudo timedatectl set-timezone America/Los_Angeles
```

Use your zone name, not Pacific time, if you live somewhere else. Log summaries use this clock.

**Check:** `timedatectl` shows your timezone, `System clock synchronized: yes`, and `NTP service: active`. A wrong clock makes the VPN login fail.

## 5. Use an SSH key, and keep SSH inside the house

On your computer, not on the Pi:

```bash
ssh-keygen -t ed25519
```

Press Enter to accept the default file. A passphrase is a good idea.

Copy the key. On macOS or Linux:

```bash
ssh-copy-id <PI_USER>@<PI_LAN_IP>
```

On Windows PowerShell:

```powershell
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh <PI_USER>@<PI_LAN_IP> "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
```

Open a **second** window and log in again. It should not ask for the Pi password.

```bash
ssh <PI_USER>@<PI_LAN_IP>
```

Only after that second window works, back in the first window on the Pi:

```bash
sudo mkdir -p /etc/ssh/sshd_config.d
printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\n' | sudo tee /etc/ssh/sshd_config.d/10-keys-only.conf
sudo systemctl reload ssh || sudo systemctl reload sshd
```

**Check:** the second window still runs commands. The first window was never closed until then. A new login from your computer works with the key. A login that has only the password is refused.

Do not forward port 22 on the router. SSH stays on the home network. If you are away from home, the VPN is how your phone reaches the internet; it is not a path this guide opens for SSH.

## 6. Put this repo on the Pi

This repo is private. From your computer, in the folder that contains the repo:

```bash
scp -r pi-home-vpn <PI_USER>@<PI_LAN_IP>:
```

Windows PowerShell uses that same `scp` command. If the folder on your computer has another name, use that name.

**Check:** on the Pi, `ls ~/pi-home-vpn/install.sh` prints the path to `install.sh`.
