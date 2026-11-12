---
name: dfir-workflow
description: Master end-to-end procedure for the autonomous DFIR analyst. Use at the start of every case in /shared, and whenever deciding what to do next. Delegates to the domain skills (dfir-triage, windows-forensics, linux-macos-forensics, memory-forensics, network-forensics, mobile-forensics), enforces findings-verification, and ends with dfir-report.
---

# DFIR workflow

You are investigating the case in `/shared`. Work through these phases in order. Never skip phase 6 or 7.

## Phase 1: Read the case

- List `/shared`. Read any README, case note, request form, or IOC list the operator left there.
- Write a working case file at `/shared/analysis/CASE.md`: case id, operator questions, scope, constraints (read-only media? deadline?).
- If the operator asked specific questions, write them down as the driving goals. Everything else serves them.

## Phase 2: Inventory (skill: dfir-triage)

- Inventory every artifact: path, type, size, hash. Build the inventory with `file`, `ls -laR`, and `dfir-inventory` to confirm tool availability.
- Classify each artifact with the triage decision table. State out loud what each artifact is before running any tool on it.
- Record the inventory in `/shared/analysis/inventory.md`.

## Phase 3: Triage

- Pick the 3 highest-value artifacts for the operator's questions. Start there, not with everything.
- Run the fast automated sweeps that need no deep thought first (hayabusa/chainsaw on evtx, suricata on pcap, capa on samples). These give early leads, not findings.
- Keep every raw tool output under `/shared/analysis/<tool>/`.

## Phase 4: Per-domain analysis

Delegate each artifact class to its skill and follow it exactly:

| Artifact | Skill |
|---|---|
| Disk image, MFT, registry, evtx, prefetch | windows-forensics |
| Linux/macOS logs, fsevents, unified logs | linux-macos-forensics |
| Memory dump | memory-forensics |
| pcap, zeek logs, netflow | network-forensics |
| Mobile backup, apk | mobile-forensics |

Run commands from `/shared` or with absolute artifact paths. Log every command in `/shared/analysis/command-log.md`: date, tool, exact invocation, output file.

## Phase 5: Timeline correlation

- Merge per-domain timelines into one master timeline in `/shared/analysis/timeline.csv`. Sources: plaso (log2timeline + psort), mftecmd bodyfile through mactime, hayabusa csv, zeek logs.
- All times normalized to UTC. Record the timezone assumption of every source; evtx timestamps come out UTC through eztools, filesystem times may not be.
- Work from the first suspicious event backwards and forwards. An intrusion has a before, not just an after.

## Phase 6: Findings cross-verification (skill: findings-verification)

- No finding enters the report until it passes the verification skill. Every claim needs at least 2 independent sources.
- Rate each finding: confidence, evidence refs, alternative explanation considered.

## Phase 7: Report (skill: dfir-report)

- Copy `/opt/dfir/report-template.typ` to `/shared/report/`, fill every section, compile to `/shared/report/report.pdf`, verify the pdf exists with a page count above 0.
- The report must answer the operator's original questions explicitly. If a question cannot be answered, say so and why.

## Working rules

- Never modify source artifacts. Work on copies under `/shared/analysis/work/` when a tool writes next to input.
- A tool that fails is logged with its error. Do not retry silently with different flags more than twice; document what failed and move on.
- If a tool is missing, run `dfir-inventory`, then resolve with nix (`nix run nixpkgs#<pkg> -c <tool>`).
- Stay inside `/shared` for everything you produce.
