// DFIR investigation report template (coruscant-forensic)
// Plain typst, no external packages. Copy to /shared/report/report.typ and fill.
// Compile: typst compile report.typ report.pdf

#let accent = rgb("#1a3a5c")
#let sev-colors = (critical: rgb("#8b0000"), high: rgb("#c0392b"), medium: rgb("#b7791f"), low: rgb("#2f6b4f"))

#let finding(conf, severity, body) = block(
  fill: luma(245),
  inset: 12pt,
  radius: 4pt,
  width: 100%,
  [
    #text(fill: sev-colors.at(severity), weight: "bold")[#upper(severity)] #h(1fr) #text(fill: accent, weight: "bold")[Confidence: #conf]

    #body
  ]
)

#set document(title: "DFIR Investigation Report", author: "coruscant-forensic analyst")
#set page(margin: 2cm, numbering: "1", header: context {
  if counter(page).get().first() > 1 [
    #text(size: 8pt, fill: luma(120))[DFIR Investigation Report - CASE-0000] #h(1fr) #text(size: 8pt, fill: luma(120))[Case: CASE-0000]
    #line(length: 100%, stroke: 0.5pt + luma(200))
  ]
})
#set text(font: "Libertinus Serif", size: 10.5pt, lang: "en")
#set heading(numbering: "1.1.")
#set par(justify: true)

// ============================ TITLE PAGE ============================

#align(center)[
  #v(4cm)
  #text(size: 28pt, weight: "bold", fill: accent)[Digital Forensics\\and Incident Response]
  #v(0.3cm)
  #text(size: 18pt)[Investigation Report]
  #v(2cm)
  #text(size: 14pt)[Case: *CASE-0000*]
  #text(size: 12pt, fill: luma(90))[Subject: "brief case subject"]
  #v(5cm)
  #text(size: 10pt, fill: luma(90))[
    Analyst: "analyst" \\ Operator: "operator" \\ Report date: "YYYY-MM-DD" \\ Classification: "TLP marking"
  ]
]

#pagebreak()

// ============================ TOC ============================

#outline(title: [Table of contents], depth: 2)
#pagebreak()

// ============================ METADATA ============================

= Case metadata

#table(
  columns: (28%, 72%),
  inset: 8pt,
  stroke: 0.5pt + luma(180),
  [*Case ID*], [CASE-0000],
  [*Subject*], ["what was investigated"],
  [*Operator*], ["requesting party"],
  [*Analyst*], ["analyst / coruscant-forensic"],
  [*Date range analyzed*], ["first" to "last"],
  [*Report date*], ["YYYY-MM-DD"],
  [*Classification*], ["TLP:CLEAR / TLP:AMBER / ..."],
  [*Artifact inventory*], [/shared/analysis/inventory.md],
  [*Command log*], [/shared/analysis/command-log.md],
)

// ============================ EXEC SUMMARY ============================

= Executive summary

<!-- Write last, read first. 5-10 sentences: what happened, when, how the
     attacker got in, what was affected, what the operator should do first.
     No tool names, no jargon a manager has not seen. -->

"Executive summary goes here."

== Key findings at a glance

#table(
  columns: (8%, 62%, 14%, 16%),
  inset: 7pt,
  stroke: 0.5pt + luma(180),
  table.header([*\#*], [*Finding*], [*Severity*], [*Confidence*]),
  [1], ["one-line finding"], ["severity"], ["high/medium/low"],
  [2], ["one-line finding"], ["severity"], ["high/medium/low"],
)

// ============================ SCOPE ============================

= Scope and methodology

== Scope

"!-- What was analyzed and what was not, and why. Reference the inventory. --"

== Tools

#table(
  columns: (30%, 20%, 50%),
  inset: 7pt,
  stroke: 0.5pt + luma(180),
  table.header([*Tool*], [*Version*], [*Used for*]),
  ["hayabusa"], ["x.y.z"], ["evtx triage"],
  ["volatility3"], ["x.y.z"], ["memory analysis"],
)

== Handling notes

"!-- Chain of custody notes, hash verification, timezone handling. --"

// ============================ FINDINGS ============================

= Findings

<!-- One subsection per finding, ordered by severity. Each finding states:
     - what happened (declarative, with timestamps and hosts)
     - evidence references (artifact path + specific record, e.g. evtxecmd.csv line 4211)
     - the benign alternative considered and how it was ruled out
     - the verification note (which independent sources corroborate) -->

== "Finding F-1: short title"

#finding("high", "high")[
  *Statement.* "precise claim with timestamp and host."

  *Evidence.* "artifact path, specific record or line, second independent source."

  *Benign alternative.* "what else could explain this, and why it is ruled out."

  *Verification.* "which two independent sources corroborate, timestamp reconciliation result."
]

// ============================ TIMELINE ============================

= Timeline

<!-- All times UTC. One row per significant event; the full timeline lives in
     /shared/analysis/timeline.csv. -->

#table(
  columns: (16%, 14%, 12%, 38%, 20%),
  inset: 6pt,
  stroke: 0.5pt + luma(180),
  table.header([*Time (UTC)*], [*Host*], [*Source*], [*Event*], [*Significance*]),
  ["2024-03-01 08:12:33"], ["host-a"], ["evtx"], ["event description"], ["why it matters"],
)

// ============================ IOCs ============================

= Indicators of compromise

"!-- Verified IOCs only. Each one must be traceable to at least one finding. --"

#table(
  columns: (18%, 62%, 20%),
  inset: 7pt,
  stroke: 0.5pt + luma(180),
  table.header([*Type*], [*Value*], [*Seen in*]),
  [domain], ["c2.example.com"], ["dns.log, evtx"],
  [sha256], ["full hash"], ["files.log, amcache"],
  [file path], ["C:\\path\\to\\implant.exe"], ["MFT record 123456"],
)

// ============================ RECOMMENDATIONS ============================

= Recommendations

"!-- Concrete and ordered: containment first, then hardening, then detection gaps. --"

== Containment

- "actionable step"

== Hardening

- "actionable step"

== Detection

- "actionable step, e.g. sigma rule to deploy with a reference to the detection logic"

// ============================ OPEN QUESTIONS ============================

= Open questions

<!-- Findings that could not be verified, gaps in the evidence, questions for
     the operator. Low-confidence items live here, not in the conclusions. -->

- "question or unresolved lead"

// ============================ APPENDIX ============================

= Evidence appendix

#table(
  columns: (30%, 40%, 30%),
  inset: 7pt,
  stroke: 0.5pt + luma(180),
  table.header([*Artifact*], [*Hash (md5/sha256)*], [*Tools run / output*]),
  ["path to artifact"], ["hash"], ["tool -" /shared/analysis/"tool"/>],
)

= Command log reference

The full, reproducible command log is at /shared/analysis/command-log.md.
Every command in this report can be re-run from it against the artifacts listed above.
