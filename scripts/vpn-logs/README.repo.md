# pi-vpn-logs

Private archive of traffic logs from my home Raspberry Pi VPN (sing-box). Written automatically by the Pi; do not edit by hand.

## Layout

    logs/YYYY/MM/YYYY-MM-DD/
        summary.md    per-user connections, top destinations, failures, probes
        raw.log.gz    the raw sing-box log lines for that day (no keys or UUIDs)

- A day with no traffic and no failures/probes gets no folder.
- The Pi uploads the previous day at about 00:10 in the Pi's local timezone (the machine this was built on uses America/Los_Angeles). A folder whose summary says "Status: partial" was a mid-day snapshot and is replaced by the full day.
- The Pi keeps about 7 days of logs locally; this repo is the long-term archive.
- Not recorded: bytes per connection, page contents (traffic is encrypted; only destination names/IPs are logged).
