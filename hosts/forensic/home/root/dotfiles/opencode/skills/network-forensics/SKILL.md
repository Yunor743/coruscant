---
name: network-forensics
description: pcap and flow analysis with tshark, zeek, suricata, snort and rita. Beaconing, C2, exfiltration, file carving from traffic. Use when the case contains network captures or zeek logs.
---

# Network forensics

## First pass

```bash
capinfos /shared/artifacts/traffic.pcap
tshark -r /shared/artifacts/traffic.pcap -q -z conv,ip > /shared/analysis/tshark/conv-ip.txt
tshark -r /shared/artifacts/traffic.pcap -q -z io,phs > /shared/analysis/tshark/proto-hierarchy.txt
```

The protocol hierarchy tells you whether this is clean web traffic or something odd (non-standard ports, huge DNS, raw tcp payloads).

## Zeek (run it even on small pcaps)

```bash
zeek -r /shared/artifacts/traffic.pcap -C /opt/zeek/share/zeek/site/local.zeek
```

Read the logs in this order: conn.log (volume and duration outliers), dns.log (long random subdomains, rare TLDs), http.log (user agents, weird methods, POSTs to odd paths), files.log (md5 of every transferred file, feed to capa/yara), ssl.log (cert chains and SNI), weird.log and notice.log.

```bash
zeek-cut files.md5 files.filename files.mime_type conn_uid_s /shared/analysis/zeek/files.log
```

## IDS

```bash
suricata -r /shared/artifacts/traffic.pcap -l /shared/analysis/suricata/ -c /etc/suricata/suricata.yaml
```

Suricata alerts are rule-based leads. Group eve.json alerts by signature and src/dest pair before drawing conclusions; one noisy rule firing 5000 times is usually a misconfiguration, not 5000 events.

## Beaconing with rita

Rita needs a zeek log directory and its analysis database:

```bash
rita import case-zeek /shared/analysis/zeek/
rita show-beacons case-zeek
rita show-long-connections case-zeek --limit 20
rita show-dns-messages case-zeek
```

Rita scores beacons by regularity and jitter. A scored beacon still needs confirmation in conn.log timestamps before it becomes a finding.

## Manual deep dives

- Follow streams: `tshark -q -z follow,tcp,ascii,<n>`; carve objects: `--export-objects http,dir`.
- TLS: extract SNI (tls.handshake.extensions_server_name) and cert CNs, build the C2 domain list.
- DNS exfil: query-name length distribution, TXT record volumes.
- Do not treat "suspicious port" alone as a signal: long 443 connections to a CDN are usually nothing. Match domains and IPs against the IOC list and against other artifacts.

## Correlation

For every flagged connection: which process (memory netscan), which file (http/ssl objects), which alert (suricata). Two sources minimum, per findings-verification.
