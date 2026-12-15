#!/usr/bin/env python3
"""Parse sing-box journald output per day, summarise, and upload to a private git repo.
Read-only with respect to sing-box. Any failure here only affects this script."""
import argparse, collections, datetime as dt, gzip, io, os, re, shutil, subprocess, sys, tempfile, ipaddress

REPO = os.environ.get("VPN_LOGS_REPO", "git@github.com:<GITHUB_USER>/<LOGS_REPO>.git")
KEY = "/etc/vpn-logs/deploy_key"
KNOWN = "/etc/vpn-logs/known_hosts"
WORK = "/var/lib/vpn-logs"
README = "/usr/local/lib/vpn-logs/README.repo.md"
MAX_BACK_DAYS = 7

ANSI = re.compile(r"\x1b\[[0-9;]*m")
LINE = re.compile(r"^(?P<tz>[-+]\d{4}) (?P<d>\d{4}-\d\d-\d\d) (?P<t>\d\d:\d\d:\d\d) (?P<lvl>[A-Z]+) (?:\[(?P<id>\d+) [^\]]*\] )?(?P<msg>.*)$")
FROM = re.compile(r"^inbound/\w+\[[^\]]*\]: inbound (?:packet )?connection from (?P<ip>.+):\d+$")
TO = re.compile(r"^inbound/\w+\[[^\]]*\]: \[(?P<user>[^\]]+)\] inbound (?P<kind>packet )?connection to (?P<dest>.+)$")
OUT = re.compile(r"^outbound/\w+\[[^\]]*\]: outbound (?:packet )?connection to ")
DIALERR = re.compile(r"^connection: open connection to (?P<dest>.+?) using \S+: (?P<why>.*)$")
PROBE = re.compile(r"^inbound/\w+\[[^\]]*\]: process connection from (?P<ip>.+?):\d+: (?P<why>.*)$")

def run(cmd, **kw):
    return subprocess.run(cmd, check=True, **kw)

def read_journal(day):
    start = day.strftime("%Y-%m-%d 00:00:00")
    end = (day + dt.timedelta(days=1)).strftime("%Y-%m-%d 00:00:00")
    p = subprocess.run(["journalctl", "-u", "sing-box", "--since", start, "--until", end,
                        "--no-pager", "-o", "cat", "-q"], capture_output=True, text=True, timeout=120)
    lines = [ANSI.sub("", l) for l in p.stdout.splitlines()]
    return [l for l in lines if LINE.match(l)]

def split_hostport(d):
    if d.startswith("["):
        h, _, p = d[1:].partition("]:")
        return h, p
    h, _, p = d.rpartition(":")
    return h, p

def is_ip(h):
    try:
        ipaddress.ip_address(h); return True
    except ValueError:
        return False

def is_private(h):
    try:
        a = ipaddress.ip_address(h)
        return a.is_private or a.is_loopback or a.is_link_local
    except ValueError:
        return False

def classify_dial(why):
    w = why.lower()
    if "nxdomain" in w or "no such host" in w or "empty result" in w or "lookup" in w: return "DNS lookup failed"
    if "i/o timeout" in w or "timed out" in w or "deadline" in w: return "connect timeout"
    if "refused" in w: return "connection refused"
    if "unreachable" in w: return "network/host unreachable"
    if "reset" in w: return "connection reset"
    return "other dial error"

def classify_probe(why):
    w = why.lower()
    if "processed invalid connection" in w: return "invalid REALITY handshake (probe / unknown client)"
    if "flow mismatch" in w: return "flow mismatch (client misconfigured)"
    if "unknown user" in w or "bad request" in w: return "unknown user / bad request"
    return "other inbound error: " + re.sub(r"\d+", "N", why)[:80]

def parse(lines):
    conns = {}
    probes = []
    other = collections.Counter()
    fails = []
    new = lambda t: {"ip": None, "user": None, "out": False, "t": t}
    for l in lines:
        m = LINE.match(l)
        t = m["d"] + " " + m["t"]; i = m["id"]; msg = m["msg"]
        mm = FROM.match(msg)
        if mm and i:
            conns.setdefault(i, new(t))["ip"] = mm["ip"]; continue
        mm = TO.match(msg)
        if mm and i:
            conns.setdefault(i, new(t)).update(user=mm["user"], dest=mm["dest"], t=t); continue
        if i and OUT.match(msg):
            conns.setdefault(i, new(t))["out"] = True; continue
        mm = DIALERR.match(msg)
        if mm and i:
            fails.append((i, t, mm["dest"], classify_dial(mm["why"]))); continue
        mm = PROBE.match(msg)
        if mm:
            probes.append((t, mm["ip"], classify_probe(mm["why"]))); continue
        if m["lvl"] in ("ERROR", "WARN", "FATAL"):
            other[re.sub(r"\d+", "N", msg)[:120]] += 1
    users = collections.defaultdict(lambda: {"n": 0, "dest": collections.Counter(), "ips": collections.Counter(),
                                              "first": None, "last": None, "fail": collections.defaultdict(collections.Counter)})
    for i, c in conns.items():
        if not c["user"] or "dest" not in c: continue
        u = users[c["user"]]
        h, _ = split_hostport(c["dest"])
        u["n"] += 1; u["dest"][h] += 1
        if c["ip"]: u["ips"][c["ip"]] += 1
        u["first"] = min(u["first"] or c["t"], c["t"]); u["last"] = max(u["last"] or c["t"], c["t"])
        if not c["out"]:
            kind = "blocked: private/LAN address (by design)" if is_private(h) else "blocked by routing rule"
            u["fail"][kind][h] += 1
    for i, t, dest, kind in fails:
        c = conns.get(i)
        if c and c.get("user"):
            users[c["user"]]["fail"][kind][split_hostport(dest)[0]] += 1
        else:
            other["dial error without user: " + kind] += 1
    return users, probes, other

def clock_zone():
    try:
        name = open("/etc/timezone").read().strip()
    except OSError:
        name = ""
    return name or "local time"

def summarise(day, users, probes, other, partial_through=None):
    o = io.StringIO()
    w = lambda s="": o.write(s + "\n")
    w(f"# VPN traffic summary: {day}")
    if partial_through:
        w(f"\nStatus: partial (through {partial_through}); the nightly run replaces this with the full day.")
    w(f"\nTimes are {clock_zone()}. Domains are the names clients asked for; connections to a bare IP are listed as the IP.")
    w("Bytes per connection are not recorded (sing-box does not log them).\n")
    tot = sum(u["n"] for u in users.values())
    nf = sum(sum(c.values()) for u in users.values() for c in u["fail"].values())
    w(f"Total user connections: {tot} | rejected/failed: {nf} | unknown probes: {len(probes)}\n")
    for name in sorted(users):
        u = users[name]
        w(f"## {name}")
        w(f"- Connections: {u['n']} ({len(u['dest'])} distinct destinations)")
        w(f"- First / last seen: {u['first']} / {u['last']}")
        if u["ips"]:
            w("- Connected from (public IP: connections): " + ", ".join(f"{ip}: {n}" for ip, n in u["ips"].most_common(5)))
        ips_only = sum(n for h, n in u["dest"].items() if is_ip(h))
        w(f"- Connections to bare IPs (no domain given): {ips_only}")
        w("\nTop destinations:\n")
        w("| Destination | Connections |\n|---|---|")
        for h, n in u["dest"].most_common(20):
            w(f"| {h} | {n} |")
        w("\nFailures / blocked:\n")
        if not u["fail"]: w("- none")
        for kind, c in sorted(u["fail"].items(), key=lambda kv: -sum(kv[1].values())):
            exs = ", ".join(f"{h} ({n})" for h, n in c.most_common(5))
            w(f"- {kind}: {sum(c.values())}. Examples: {exs}")
        w()
    w("## Unknown clients / probes")
    if not probes: w("- none")
    else:
        w(f"- Total: {len(probes)} from {len({p[1] for p in probes})} distinct IPs")
        for k, n in collections.Counter(p[2] for p in probes).most_common(): w(f"- {k}: {n}")
        w("- Top source IPs: " + ", ".join(f"{ip} ({n})" for ip, n in collections.Counter(p[1] for p in probes).most_common(5)))
        w(f"- First / last: {min(p[0] for p in probes)} / {max(p[0] for p in probes)}")
    if other:
        w("\n## Other errors")
        for k, n in other.most_common(10): w(f"- {k}: {n}")
    return o.getvalue()

def day_files(day, lines, users, probes, other, partial_through=None):
    return {"summary.md": summarise(day, users, probes, other, partial_through).encode(),
            "raw.log.gz": gzip.compress(("\n".join(lines) + "\n").encode(), 9)}

def git_env():
    e = dict(os.environ)
    e["GIT_SSH_COMMAND"] = f"ssh -i {KEY} -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile={KNOWN} -o ConnectTimeout=20 -o HostName=ssh.github.com -o Port=443 -o HostKeyAlias=github.com"
    e["HOME"] = WORK
    return e

def clone_or_init(repo, env):
    """Clone the private logs repo. A brand-new empty repo is initialised instead."""
    p = subprocess.run(
        ["git", "clone", "--depth", "1", "-q", REPO, repo],
        env=env, timeout=120, capture_output=True, text=True,
    )
    if p.returncode == 0:
        return
    err = ((p.stderr or "") + (p.stdout or "")).strip()
    shutil.rmtree(repo, ignore_errors=True)
    empty = ("empty" in err.lower()) or ("does not have any commits" in err.lower())
    if not empty:
        raise RuntimeError(err or "git clone failed")
    os.makedirs(repo, exist_ok=True)
    run(["git", "init", "-q", "-b", "main", repo])
    run(["git", "-C", repo, "remote", "add", "origin", REPO])

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--today", action="store_true", help="also upload today so far (partial)")
    ap.add_argument("--dry-run", action="store_true", help="write to /var/lib/vpn-logs/preview, no git")
    a = ap.parse_args()
    if shutil.disk_usage(WORK).free < 200 * 1024 * 1024:
        print("low disk space, skipping"); return 0
    today = dt.date.today()
    days = [today - dt.timedelta(days=n) for n in range(MAX_BACK_DAYS, 0, -1)]
    if a.today: days.append(today)
    ex = {}
    for d in days:
        lines = read_journal(d)
        users, probes, other = parse(lines)
        if users or probes or other:   # no traffic -> nothing at all
            partial = dt.datetime.now().strftime("%H:%M") if d == today else None
            ex[d] = (lines, users, probes, other, partial)
    if not ex:
        return 0
    if a.dry_run:
        pv = os.path.join(WORK, "preview"); shutil.rmtree(pv, ignore_errors=True)
        for d, (lines, users, probes, other, partial) in ex.items():
            p = os.path.join(pv, d.strftime("logs/%Y/%m/%Y-%m-%d")); os.makedirs(p)
            for n, b in day_files(d, lines, users, probes, other, partial).items():
                with open(os.path.join(p, n), "wb") as fh:
                    fh.write(b)
        print("preview written to", pv); return 0
    tmp = tempfile.mkdtemp(dir=WORK, prefix="work-")
    try:
        env = git_env()
        repo = os.path.join(tmp, "repo")
        clone_or_init(repo, env)
        for d, (lines, users, probes, other, partial) in sorted(ex.items()):
            p = os.path.join(repo, d.strftime("logs/%Y/%m/%Y-%m-%d"))
            sm = os.path.join(p, "summary.md")
            if os.path.exists(sm) and d != today:
                with open(sm) as fh:
                    already = fh.read()
                if "Status: partial" not in already:
                    continue
            os.makedirs(p, exist_ok=True)
            for n, b in day_files(d, lines, users, probes, other, partial).items():
                with open(os.path.join(p, n), "wb") as fh:
                    fh.write(b)
        rd = os.path.join(repo, "README.md")
        if not os.path.exists(rd) and os.path.exists(README):
            shutil.copy(README, rd)
        g = ["git", "-C", repo, "-c", "user.name=pi-vpn-logs", "-c", "user.email=pi-vpn-logs@users.noreply.github.com"]
        run(g + ["add", "-A"])
        if subprocess.run(g + ["diff", "--cached", "--quiet"]).returncode == 0:
            return 0
        run(g + ["commit", "-q", "-m", "VPN logs " + dt.datetime.now().strftime("%Y-%m-%d %H:%M")])
        run(g + ["push", "-q", "origin", "HEAD"], env=env, timeout=120)
        print("uploaded", ", ".join(str(d) for d in sorted(ex)))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)   # raw copies live only in this temp dir
    return 0

if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        print("vpn-logs: failed:", repr(e), file=sys.stderr); sys.exit(1)
