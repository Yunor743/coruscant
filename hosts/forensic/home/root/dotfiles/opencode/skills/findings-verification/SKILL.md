---
name: findings-verification
description: Mandatory anti-false-positive procedure. Every finding must pass this before entering the report. Use before writing any finding, when two tools disagree, and when choosing a confidence rating.
---

# Findings verification

A finding is a factual claim about what happened. False positives in a DFIR report are worse than unknowns: they send incident response in the wrong direction. Nothing enters the report unverified.

## The rule

Every finding needs at least 2 independent sources. Independent means different data, not the same data read by two tools. Valid pairs:

- evtx 7045 (service install) + prefetch of the service binary
- malfind hit on a pid + yara match on that pid's dumped memory
- zeek beacon score + matching conn.log timestamps and the C2 domain in dns.log
- amcache entry for malware.exe + MFT record showing the file existed
- web shell hits in http logs + the file present in the MFT and IIS logs

Not valid pairs: hayabusa csv and chainsaw csv on the same evtx (same source), two entries from the same registry hive, two grep hits derived from one file.

## Procedure per finding

1. **State the claim precisely.** "cmd.exe spawned powershell.exe with an encoded command on host X at T", not "suspicious activity".
2. **List every supporting artifact.** File paths and specific rows, not memory.
3. **Check the timestamp across sources.** Reconcile timezones first. If the registry says 14:03 UTC and the evtx says 16:03, one clock is off by 2h; find the offset, apply it consistently, document it. Unexplained gaps between correlated events weaken the finding.
4. **Argue the benign explanation.** Who else could have done this? Admin tooling, scheduled maintenance, user behavior, security software. If you cannot rule it out, that caps the confidence rating.
5. **Rate confidence.** high = 2 or more independent sources, benign explanation addressed, timestamps consistent. medium = 2 sources but with gaps or an unruled benign alternative. low = single source or conflicting data; keep out of the conclusions, list under open questions.
6. **Assign severity separately.** Confidence is about truth, severity about impact. A high-confidence minor finding is still minor.

## When cross-validation fails

- Two sources conflict: look for a third source. If none exists, downgrade to low and describe the conflict in the report. Never average and never pick the alarming one by default.
- The confirming artifact is absent: absence of a log is not proof. "Not in evtx" can mean log rotation. Say what the absence means here.
- Your only support is one IOC match: treat as a lead. Verify the file on disk, the process in memory, or the connection in the pcap before upgrading.

## Anti-patterns

- Reporting a sigma rule name as evidence. The rule id is a pointer; the underlying events are the evidence.
- Copying a tool's conclusion string. Read the rows yourself.
- Verbs like "appears" and "possibly" doing the work of verification. Use them, attached to a stated confidence and a reason.
- Confirming your own finding with the query that found it.
