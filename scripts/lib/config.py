#!/usr/bin/env python3
"""Edit sing-box config and report status without printing secrets.

Used by install.sh, add-user.sh, and remove-user.sh.
Print names and status words only. Never print key material, UUIDs, or tokens.
"""
import json
import re
import sys
from pathlib import Path

NAME_RE = re.compile(r"^[a-z][a-z0-9_]{0,31}$")
UUID_RE = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"
)
SECRET_KEYS = ("PRIVATE_KEY", "PUBLIC_KEY", "SHORT_ID", "SNI")


def parse_env(text):
    out = {}
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
            value = value[1:-1]
        out[key.strip()] = value
    return out


def load_json(path):
    return json.loads(Path(path).read_text())


def write_json(path, cfg):
    dest = Path(path)
    dest.write_text(json.dumps(cfg, indent=2) + "\n")


def inbounds(cfg):
    value = cfg.get("inbounds")
    return value if isinstance(value, list) else []


def classify(path):
    dest = Path(path)
    if not dest.exists():
        return "missing"
    try:
        cfg = load_json(dest)
    except (OSError, json.JSONDecodeError):
        return "unknown"
    items = inbounds(cfg)
    if not items:
        return "empty"
    if (
        len(items) == 1
        and items[0].get("type") == "vless"
        and items[0].get("tag") == "vless-in"
    ):
        private_key = (
            items[0].get("tls", {}).get("reality", {}).get("private_key", "")
        )
        if private_key in ("", "REPLACE_ME"):
            return "template"
        return "ours"
    if (
        len(items) == 1
        and items[0].get("type") == "shadowsocks"
        and items[0].get("listen_port") == 8080
    ):
        return "stock-sample"
    return "unknown"


def users_of(cfg):
    items = inbounds(cfg)
    if not items:
        return []
    users = items[0].get("users")
    return users if isinstance(users, list) else []


def cmd_render(template, secrets, dest):
    cfg = load_json(template)
    env = parse_env(Path(secrets).read_text())
    for key in ("PRIVATE_KEY", "SHORT_ID", "SNI"):
        if not env.get(key):
            raise SystemExit(f"secrets file is missing {key}")
    kind = classify(dest)
    if kind == "ours":
        existing = users_of(load_json(dest))
        if existing:
            raise SystemExit("refusing to overwrite a config that already has users")
    reality = cfg["inbounds"][0]["tls"]["reality"]
    cfg["inbounds"][0]["tls"]["server_name"] = env["SNI"]
    reality["handshake"]["server"] = env["SNI"]
    reality["private_key"] = env["PRIVATE_KEY"]
    reality["short_id"] = [env["SHORT_ID"]]
    cfg["inbounds"][0]["users"] = []
    write_json(dest, cfg)
    print("rendered")


def cmd_add_user(config, name, uuid):
    if not NAME_RE.match(name):
        raise SystemExit("invalid name")
    if not UUID_RE.match(uuid):
        raise SystemExit("invalid uuid")
    cfg = load_json(config)
    users = users_of(cfg)
    cfg["inbounds"][0]["users"] = users
    for user in users:
        if user.get("name") == name:
            print("present")
            return
    users.append({"name": name, "uuid": uuid, "flow": "xtls-rprx-vision"})
    write_json(config, cfg)
    print("added")


def cmd_remove_user(config, name):
    if not NAME_RE.match(name):
        raise SystemExit("invalid name")
    cfg = load_json(config)
    users = users_of(cfg)
    kept = [user for user in users if user.get("name") != name]
    if len(kept) == len(users):
        print("absent")
        return
    cfg["inbounds"][0]["users"] = kept
    write_json(config, cfg)
    print("removed")


def cmd_has_user(config, name):
    cfg = load_json(config)
    found = any(user.get("name") == name for user in users_of(cfg))
    raise SystemExit(0 if found else 1)


def cmd_list(config):
    cfg = load_json(config)
    for user in users_of(cfg):
        name = user.get("name")
        if isinstance(name, str):
            print(name)


def cmd_secret_names(path):
    env = parse_env(Path(path).read_text())
    for key in env:
        if key in SECRET_KEYS or key.startswith("UUID_"):
            print(key)


def cmd_ddns_status(path):
    dest = Path(path)
    if not dest.exists():
        print("missing")
        print("record=-")
        print("token=missing")
        print("zone=missing")
        return
    env = parse_env(dest.read_text())
    token = env.get("CF_TOKEN", "")
    zone = env.get("CF_ZONE_ID", "")
    name = env.get("CF_RECORD", "")
    ready = bool(token) and bool(zone) and bool(name)
    print("ready" if ready else "incomplete")
    print(f"record={name or '-'}")
    print("token=" + ("set" if token else "missing"))
    print("zone=" + ("set" if zone else "missing"))


def cmd_self_check(template):
    cfg = load_json(template)
    inbound = cfg["inbounds"][0]
    reality = inbound["tls"]["reality"]
    problems = []
    if inbound.get("type") != "vless" or inbound.get("tag") != "vless-in":
        problems.append("inbound is not vless-in")
    if inbound.get("listen") != "::" or inbound.get("listen_port") != 443:
        problems.append("listener is not [::]:443")
    if inbound.get("users") != []:
        problems.append("template users must be empty")
    if inbound["tls"].get("server_name") != "www.microsoft.com":
        problems.append("server_name changed")
    if reality["handshake"].get("server") != "www.microsoft.com":
        problems.append("handshake server changed")
    if reality["handshake"].get("server_port") != 443:
        problems.append("handshake port changed")
    if reality.get("private_key") != "REPLACE_ME":
        problems.append("private_key placeholder changed")
    if reality.get("short_id") != ["REPLACE_ME"]:
        problems.append("short_id placeholder changed")
    rule = cfg["route"]["rules"][0]
    if rule.get("ip_is_private") is not True or rule.get("action") != "reject":
        problems.append("private-address reject rule changed")
    if cfg["route"].get("final") != "direct":
        problems.append("final route changed")
    if cfg["log"].get("level") != "info" or cfg["log"].get("timestamp") is not True:
        problems.append("log settings changed")
    if classify(template) != "template":
        problems.append("template file classifies as " + classify(template))
    blob = json.dumps(cfg)
    if UUID_RE.search(blob):
        problems.append("template contains a uuid")
    if problems:
        raise SystemExit("template: " + "; ".join(problems))
    print("template ok")


def main(argv):
    if not argv:
        raise SystemExit("usage: config.py <command> ...")
    cmd, rest = argv[0], argv[1:]
    if cmd == "classify" and len(rest) == 1:
        print(classify(rest[0]))
    elif cmd == "render" and len(rest) == 3:
        cmd_render(*rest)
    elif cmd == "add-user" and len(rest) == 3:
        cmd_add_user(*rest)
    elif cmd == "remove-user" and len(rest) == 2:
        cmd_remove_user(*rest)
    elif cmd == "has-user" and len(rest) == 2:
        cmd_has_user(*rest)
    elif cmd == "list" and len(rest) == 1:
        cmd_list(rest[0])
    elif cmd == "secret-names" and len(rest) == 1:
        cmd_secret_names(rest[0])
    elif cmd == "ddns-status" and len(rest) == 1:
        cmd_ddns_status(rest[0])
    elif cmd == "self-check" and len(rest) == 1:
        cmd_self_check(rest[0])
    else:
        raise SystemExit("unknown command")


if __name__ == "__main__":
    main(sys.argv[1:])
