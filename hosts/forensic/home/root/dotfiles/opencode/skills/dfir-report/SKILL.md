---
name: dfir-report
description: Producing the final typst report for the case. Use at the end of the workflow, after findings-verification passed. Covers template setup, section filling, compilation and verification of the pdf.
---

# DFIR report

## Setup

```bash
mkdir -p /shared/report
cp /etc/dfir/report-template.typ /shared/report/report.typ
```

The template is plain typst, no external packages: title page, case metadata, table of contents, section scaffolding. Do not restructure it, fill it.

## Sections to fill

1. **Executive summary**: 5 to 10 sentences, written last, read first. What happened, when, how the attacker got in, what was affected, what the operator should do first. No tool names, no jargon a manager has not seen.
2. **Case metadata**: case id, operator, analyst, date range analyzed, pointer to inventory.md.
3. **Scope and methodology**: what was analyzed and what was not, with the reason for gaps. Tools and versions (from dfir-inventory) in a table.
4. **Findings**: one subsection per finding, ordered by severity. Each carries: statement, confidence (high/medium/low), severity, evidence references (artifact path plus the specific record, e.g. evtxecmd.csv line 4211 or MFT record 123456), the benign alternative you ruled out, and the verification note.
5. **Timeline**: table of correlated events in UTC, one row per event: timestamp, host, source (evtx/mft/pcap/...), event, significance. Keep only the events that matter; the full timeline lives in /shared/analysis/timeline.csv.
6. **IOCs**: table of domains, IPs, hashes, file paths, registry keys. Only verified ones.
7. **Recommendations**: concrete and ordered, containment first, then hardening, then detection gaps.
8. **Evidence appendix**: per artifact, path, hash, tools run on it, output location. This is what makes the report reproducible.

## Compile and verify

```bash
cd /shared/report
typst compile report.typ report.pdf
```

Verify: the command exits 0, report.pdf exists, and pdfinfo reports a page count above 0. If typst reports an error it names the file and line; the usual causes are unbalanced brackets in table cells and missing commas in arrays. Never ship a report.pdf you have not compiled in this session.

## Style rules for the analyst voice

- Declarative sentences. Findings say what happened, with timestamps and hosts.
- Every number in the report (event counts, machines, accounts) must be reproducible from the analysis files.
- Uncertainty is stated, not hidden: "clock skew of 2h observed between host A and host B" is report content.
- No scanner output dumps in the body; the appendix references them by path.
