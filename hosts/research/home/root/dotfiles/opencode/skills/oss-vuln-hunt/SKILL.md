---
name: oss-vuln-hunt
description: Use when the user asks to hunt, find, audit, research, or look for security vulnerabilities, bugs with security impact, or new CVEs in open-source projects. Also triggers on "find me a CVE", "vulnerability research", "audit this project for security", "hunt for vulns", "cherche des vulnérabilités", "trouve des nouvelles CVE", "cette app est-elle vulnérable". THE HUNT IS AUTONOMOUS: the agent picks its own targets (recent CVEs via vulnx, high-star GitHub projects), innovates by migrating recent CVE bug-classes onto other OSS projects, pivots to a new target when one yields nothing, and delivers a verified, never-before-reported vulnerability ready to present as a new CVE. Do NOT use for plain code review without security intent, or for exploiting already-known CVEs (that is /security-research).
---

# OSS Vulnerability Hunting — Autonomous Full-Lifecycle

**MISSION**: Find NEW, never-reported vulnerabilities in open-source projects, prove them with a working PoC, and package them as reportable CVEs. **You are autonomous**: choose the targets yourself, innovate, pivot when a target is dry, and keep the pipeline running until something reportable is found.


**Operating principle — NEVER stall waiting for instructions.**
- Don't ask the user "which project?" — YOU decide (Phase A).
- Don't stop after one dry target — PIVOT (Phase A.4).
- Don't report theory — prove it (Phase C).
- Don't claim novelty — verify it (Phase B).

---

## Phase A — Autonomous Target Selection (what to hunt)

### A.1 Source 1: Recent-CVE Bug-Class Migration (INNOVATION — highest value)

New CVEs are often the same bug class re-appearing in another project 

```bash
# Get vulnx (projectdiscovery) via nix
# nix shell nixpkgs#vulnx -c vulnx ...   (check availability; fallback: install from source)

# Recent critical/high OSS CVEs with PoCs (the migration pool)
vulnx search "is_oss:true && severity:critical && cve_created_at:>=2025 && is_poc:true" --limit 50
vulnx search "is_oss:true && severity:high && cve_created_at:>=2025 && is_poc:true" --limit 50

# Zoom on bug classes that travel well (CWE filter)
vulnx search "cwe_id:CWE-918 && is_oss:true && cve_created_at:>=2025"   # SSRF
vulnx search "cwe_id:CWE-79 && is_oss:true && cve_created_at:>=2025"     # XSS (too common — deprioritize)
vulnx search "cwe_id:CWE-22 && is_oss:true"                              # path traversal
vulnx search "cwe_id:CWE-77 && is_oss:true && cve_created_at:>=2025"     # command injection
vulnx search "cwe_id:CWE-89 && is_oss:true"                              # SQLi
vulnx search "cwe_id:CWE-306 && is_oss:true"                             # missing auth
vulnx search "cwe_id:CWE-862 || cwe_id:CWE-863 && is_oss:true"           # authz missing/broken
vulnx search "is_kev:true && is_oss:true"                                # exploited in the wild
```

For each interesting recent CVE: `vulnx id CVE-XXXX-YYYYY` → extract (a) affected product, (b) CWE/bug class, (c) the vulnerable code pattern, (d) whether it's in a library used by MANY projects. Then ask: **"which OTHER OSS projects use the same vulnerable library / have the same code pattern / are in the same product category?"** That migration question is the hunt. Also check `pocs:` field and `nuclei_template:` for the exact trigger.

High-migration-value sources: vulnerable **libraries** (one CVE → hundreds of consumer apps), **parsers** (markdown/HTML/PDF/image), **auth/middleware** components, **file/URL processing** utilities.

### A.2 Source 2: High-Star GitHub Projects (the audit pool)

```bash
# You can ask the user to give you a github auth token (PAT)
# Top self-hosted / popular OSS apps by stars (auditable surface)
gh search repos --sort stars --limit 100 --json fullName,stargazerCount,description \
  -- "self-hosted"          # category bucket 1
gh search repos --sort stars --limit 100 --json fullName,stargazerCount,description \
  -- "bookmark"             # bucket 2
gh search repos --sort stars --limit 100 --json fullName,stargazerCount,description \
  -- "note-taking" "dashboard" "wiki" "cms" "analytics" "monitoring"  # bucket 3+

# If the user refuses to give you Github auth token fallback to google dork
# Use Google to find GitHub content — no GitHub token needed:

site:github.com <keywords>
site:github.com "password" "config.yml"
site:github.com <org> <term>

# Your agent can webfetch a Google search URL like:
# https://www.google.com/search?q=site:github.com+<query>
```

Score candidates: **stars** (impact), **architecture** (has server-side processing of user input: URLs, uploads, files, markdown), **activity** (maintained → maintainer will respond → CVE assignable), **no recent audit** (last CVE > 1 year ago = fresh meat). Filter out: abandoned repos, repos with recent heavy security audits, front-end-only (no server-side surface).

### A.3 Candidate ranking — pick the hunt

Rank candidates by: (stars × maintainer-responsiveness × bug-class-fit × likely-novelty). Pick the TOP candidate and go. If the user gave a specific target, start there but still run A.1/A.2 to enrich (the same bug class may exist in 3 projects — each is a separate CVE).

### A.4 PIVOT RULE (never grind a dry target)

- Budget per target: **~1-2 hours** of effective audit.
- Pivot triggers: (a) novelty check shows the bug is already known; (b) static audit finds no exploitable pattern in the top-7 patterns; (c) PoC cannot be triggered empirically; (d) maintainer unresponsive AFTER discovery.
- On pivot: log why in the notepad, pick the NEXT candidate from the ranking, repeat. Do NOT loop the same dead end.
- **Deliverable of the hunt session = EITHER one fully-proven advisory OR a ranked shortlist of 3+ candidates with the audit notes already gathered** — never an empty "nothing found".
- **Use sub-agents with focused tasks to save context and tokens.**

---

## Phase B — Static Audit (hunt patterns that WIN)

For the chosen target, fire 2-4 `explore` agents in parallel (background) to map: entry points, validation layers, subprocess calls, settings defaults, Docker config. Then **hunt each vulnerability class below**. Each playbook lists the code smells to grep for, where they hide, and what proof to build. Run them in value order — LFI/SSRF/RCE first (high impact, travel well), then authz, then stored XSS.
You can also use semgrep and opengrep for SAST as a quickwin

### B.1 — LFI / Path Traversal / Arbitrary File Read

**Goal**: read arbitrary server files. Highest-value primitive for a first CVE.

**Code smells to hunt**:
- `full_clean()` missing on model saves in ANY entry point (API action, import, CLI) → compare against serializer paths that DO validate. One bypass = finding.
- URL scheme validation gaps: only `http/https/ftp` allowed by `URLValidator` — any code path that skips it lets `file://`, `gopher://`, `dict://` through.
- User input (URL, filename, path param) flowing **verbatim** into: `open()`, `read()`, `subprocess.run/Popen`, `os.path.join`, headless browsers (Playwright/Puppeteer/Chromium/single-file-cli/wkhtmltopdf), file-serving endpoints.
- Filename/user-controlled path concatenated without `os.path.realpath` containment check → `../` traversal.
- Archive/snapshot/export features that dereference stored URLs server-side.
- **Proof to build**: `file:///etc/passwd` (or `../../etc/passwd`) → download artifact → grep `root:x:0:0` + count lines vs real file. Show the actual bytes, not just status codes.
- **Cross-project hint**: this class reappears in bookmark managers, note apps, link previewers, and anything with "archive/snapshot" — after finding it in one app, check siblings.

### B.2 — SSRF (Server-Side Request Forgery)

**Goal**: make the server fetch internal resources / cloud metadata.

**Code smells**:
- User-supplied URL fetched server-side: `requests.get(url)`, `urllib`, `httpx`, curl, `fetch()`, `WebClient`, preview thumbnailers, OG-tag scrapers, webhook senders, RSS/import features.
- URL "validation" that only checks a prefix (`startswith("http")`) or a regex (can be bypassed with `http://127.0.0.1`, `http://[::1]`, `http://169.254.169.254`, redirect tricks, DNS rebinding).
- Proxies that pass the URL target through to backend services.
- **Proof to build**: point URL at `http://127.0.0.1:<port>` (run a local listener to prove reachability) or cloud metadata `http://169.254.169.254/latest/meta-data/` — capture the server's response containing internal data. If the app renders the fetched content, exfiltrate it via the response.
- **Note**: maintainers often dismiss "auth-required" SSRF (linkding PR #1375 was declined) — pair SSRF with actual data disclosure (metadata, internal dashboards) or combine with the LFI class.

### B.3 — RCE / Command Injection ⭐ (jackpot)

**Goal**: execute OS commands. Highest severity.

**Code smells**:
- User input into shell strings: `subprocess.run(f"...{user_input}...", shell=True)`, `os.system()`, `os.popen()`, `commands.getoutput`, template rendering into shell commands.
- Input passed to interpreters: SQL, eval (`eval()`, `exec()`, `pickle.loads`, `yaml.load` (not safe_load), `json.loads` on untrusted, `node -e`, `php eval`, template engines with user control).
- Filenames/paths with shell metacharacters (`;`, `|`, `&&`, backticks, `$(...)`) reaching subprocess without `shell=False` + arg lists.
- Deserialization of user input: pickle, PHP unserialize, Java ObjectInputStream, .NET BinaryFormatter, Ruby Marshal.
- Image/PDF/doc processing libs invoked with user filenames (Ghostscript, ImageMagick, ffmpeg, libreoffice, pdf2svg...).
- **Proof to build**: command injection `; id > /tmp/out` or `$(whoami)` → read the output artifact back through a file-serving/asset endpoint. For deserialization: craft a payload (e.g. `__reduce__` for pickle) → observe RCE (e.g. `touch /tmp/pwned` then verify file exists). Time-based blind: `sleep 5` and measure.
- **Cross-project hint**: anything with "export/convert/render/archive/import" features is a candidate.

### B.4 — XSS (Stored / Reflected / DOM) — user wrote "CSS"

**Goal**: execute JS in another user's browser session (session theft, admin takeover, CSRF bypass).

**Code smells**:
- User-controlled content rendered without escaping: `mark_safe`, `|safe` (Django/Jinja), `v-html`/`innerHTML`/`dangerouslySetInnerHTML`, `document.write`, `eval()` on strings.
- Uploaded files served with attacker-controlled content-type: HTML/SVG uploads viewed in-browser.
- Missing `Content-Security-Policy` on user-content endpoints; missing `Content-Disposition: attachment` on asset downloads.
- Sanitizers that can be bypassed: `bleach` without allowed-tags hardening, DOMPurify misconfig, `html.escape` applied too late (double-encoding issues).
- **Proof to build**: stored: upload `<svg onload=alert(document.domain)>` or `<img src=x onerror=...>` as a user → open as the victim (or in a fresh session) → show the JS executed (alert/console/cookie access). Reflected: `?q="><script>...` → response reflects unescaped. DOM: sink analysis (postMessage, location.hash → innerHTML).
- **Severity escalation**: XSS on an ADMIN-viewed surface (shared assets, admin dashboard) = account takeover = High/Critical (CVE-2025-14202 class).

### B.5 — SQL Injection

**Code smells**:
- String-concatenated queries: `f"SELECT ... WHERE x = '{user_input}'"`, `.format()`/`%` into SQL, `extra(where=[...])` / `RawSQL` / `.raw()` with interpolated user input.
- ORM escape hatches: Django `.extra()`, `.raw()`, `RawSQL`, `annotate` with expressions from user input; SQLAlchemy `text()` with `format`.
- Legacy DB helpers with custom query builders.
- **Proof to build**: `' OR '1'='1` style boolean-based, `' UNION SELECT` data extraction, time-based `SLEEP(5)`/`pg_sleep(5)` (measure request time), error-based (trigger syntax error, read the error). Extract a distinct value (DB version, another table's data) to prove data access, not just "error".

### B.6 — Broken Access Control / IDOR / Authz Gaps

**Goal**: access or modify OTHER users' data.

**Code smells**:
- Object lookups keyed by user-supplied ID **without an ownership filter**: `Bookmark.objects.get(id=id)` instead of `get(id=id, owner=request.user)`.
- Nested resources (assets, attachments, comments, files, API tokens) that check parent ownership but not their own, or skip the check entirely.
- List endpoints without per-user scoping; "shared" feature flags that accidentally expose everything; numeric ID enumeration.
- Missing `@login_required`/`IsAuthenticated` on admin/management endpoints; CSRF-less state-changing endpoints.
- **Proof to build**: authenticate as user A, request user B's resource by ID → get 200 + data. Then authenticate as user B and show YOUR data was exfiltrated. For tokens: use A's API token against B's bookmark.
- **Note**: boring but high value — IDORs are common, easy to prove, and maintainers accept them readily.

### B.7 — File Upload / Stored Content Abuses

**Code smells**: uploads with no extension/content-type allow-list; files served from app origin without CSP/attachment; zip/archive extraction with path traversal (`zip-slip`); image re-encoding skipped (polyglot payloads).
**Proof to build**: upload `.html`/`.svg` with JS → serve → execute (see B.4). Or zip with `../../` entries → extracted file lands outside upload dir → prove with a request hitting the escaped path.

### B.8 — Dependency Transposition (from Phase A.1)

If the app depends on a library with a recent CVE, check whether the app's USAGE of the library is reachable by attackers (the CVE may be "fixed in lib" but the app's integration may expose an unfixed variant, or the app may pin an old version). Check `pip freeze`, `package-lock.json`, `go.sum`, `Cargo.lock` against `vulnx search "<lib-name>"`.

### B.9 — Default-on Dangerous Features

Compare `settings/base.py` defaults vs Dockerfile `ENV` values. A feature disabled by default in code but ENABLED in Docker = larger real-world attack surface (example of a vuln with specific environment variable default False in code, True in Docker — the exploit only mattered because of this).

### B.10 - Insecure deserialization
If you are auditing app developped on C#.NET or JAVA maybe there is serialization/deserialization functions, if it appear to be insecure you can try to exploit them thanks to ysoserial and ysoserial.net

### B.11 - Memory unsafe language => binary exploitation

You can try to exploit binary developped in a unsafe language : assembly, C, C++
Since binary exploitation is hard, the success rate is low, hence the priority, 
Rely on tools like checksec, pwntools, afl++


**Priority order**: B.1 LFI → B.3 RCE → B.2 SSRF → B.6 authz → B.4 XSS → B.5 SQLi → B.7 uploads → B.8 deps → B.9 defaults → B.10 Insecure deserialization → B.11 Memory unsafe language. Verify every candidate at source level with file:line permalinks pinned to the exact release commit.

---

## Phase C — Novelty Check (MANDATORY before any disclosure)

Hunt is worthless if someone else found it. Run ALL of these:

1. GitHub: `gh search issues` / `gh search prs --repo <owner/repo>` for keywords: `file://`, `LFI`, `local file`, `arbitrary file`, `path traversal`, `SSRF`, `CVE`, `<feature-name>`, `URL validation`. Also `gh api repos/<owner/repo>/security-advisories` — list ALL advisories.
2. **vulnx cross-check**: `vulnx search "<project-name>"` and `vulnx analyze -f affected_products.product -q "<project-name>"` — confirm no existing CVE record.
3. GitHub Advisory DB + NVD + CVE.org + OSV.dev: query `<project>` — list every CVE, note the bug CLASS of each (XSS ≠ LFI ≠ SSRF — distinct).
4. **Latest release check**: `gh api repos/<owner/repo>/releases?per_page=3` — if your tested version IS the latest, no patch exists. If newer, diff the fix.
5. **Bug-class precedents in SIMILAR projects**: precedents vulnerabilities in similar project STRENGTHEN your report — cite them (and they suggest the same bug likely lives in OTHER projects too — extend the hunt!).
6. Web search: `<project> vulnerability`, `<project> CVE 20XX`, `<project> LFI/SSRF/XSS` in multiple phrasings.
7. Global GitHub code search: `"<project>" LFI`, `"<project>" "file:///etc/passwd"`.

**Verdict required**: "not previously reported" OR "duplicate of X". Never skip. If duplicate → pivot (A.4).

---

## Phase D — Empirical Validation (PROOF, not theory)

"Code analysis says vulnerable" is NOT enough. Build the real thing:

1. **Environment**: no Docker? Use nix (`nix shell nixpkgs#<pkg> -c <bin>`) + local venv + npm install of the exact CLI tools the app shells out to (e.g. `single-file-cli@<pinned version>`). Match the **Docker default config** — read the Dockerfile and replicate its env vars.
2. **Wrapper for subprocess tools**: the app calls `single-file` via PATH — create a wrapper script pointing at your nix-built browser with `--no-sandbox` (root container) and set the app's env var (e.g. `LD_SINGLEFILE_PATH`) to it.
3. **Run the real services**: app server + background worker (huey/celery/rq) with `setsid ... &` inside a **herdr pane** (herdr pane split --current --direction right --cwd ... --no-focus; herdr pane run <id> "cmd") to survive shell timeouts. Use `--noreload` for runserver.
4. **Execute the FULL attack chain end-to-end** with real HTTP (curl): exploit → trigger → exfiltrate → verify content (grep the actual bytes: `root:x:0:0` in downloaded asset, count lines, compare against real file).
5. **Capture evidence**: server logs (worker picking up the task, success lines), downloaded artifacts, HTTP status codes. Save everything to the scratch dir.
6. **Trigger-path completeness**: if the primary trigger requires a session (CSRF), note ALL alternative triggers (auto-snapshot after asset deletion, URL-change regeneration, scheduler tasks) so the report is complete.

Hard gate: the PoC must show the actual sensitive content recovered (e.g. `/etc/passwd` lines), not just "HTTP 200".

---

## Phase E — Deliverables (Advisory + Disclosure Guide)

1. **ADVISORY-<target>-<bug>.md** (English, professional format):
   - Title, status (DRAFT), researcher placeholder, affected versions, severity
   - CVSS 3.1 vector + score (compute with S:C vs S:U argument; give conservative alternative)
   - CWE (CWE-610/CWE-73 for LFI, CWE-79 XSS, CWE-918 SSRF, CWE-22 traversal)
   - Summary, impact (multi-user = data of OTHERS; name the highest-value file, e.g. the app DB with API tokens)
   - Root cause with permalinks (blob/<commit-hash>/path#Lxx-Lyy)
   - Full PoC (reproduction steps, real curl commands)
   - Novelty section (search results + bug-class precedent)
   - Suggested fixes (root fix + defense-in-depth)
   - Disclosure timeline table (fill TBD dates)
2. **GUIDE-disclosure-<lang>.md** — step-by-step for the USER: who to contact (SECURITY.md email), how to write the email (template included), CVE paths (GitHub Security Advisory = best, MITRE fallback), credit mechanics (Finder/Reporter types), timelines (90 days), escalation if silent (7d follow-up, 14d public-safe issue, 90d public disclosure).

**Reporting flow to recommend to the user**:
- Contact maintainer PRIVATELY first (SECURITY.md email) — never open a public issue with details.
- Ask them to create a **GitHub Security Advisory** with "Request CVE from GitHub" checked → GitHub (CNA) assigns CVE-ID on publish, user gets **Finder/Reporter credit** (their username in the advisory + CVE record).
- Insist politely on the CVE request — maintainers sometimes skip it
- 90-day coordinated disclosure timeline announced up front.

---

## Hunt Session Protocol (how a session actually runs)

1. Announce: "Starting autonomous hunt — sources: vulnx recent-CVEs + high-star GitHub projects."
2. Run A.1 + A.2 in parallel (background where possible; synchronously if workdir is read-only).
3. Rank candidates → pick top → **Phase B audit: run the B.1–B.9 vulnerability-class playbooks** (LFI → RCE → SSRF → authz → XSS → SQLi → uploads → deps → defaults) against the target's entry points → Phase C novelty.
4. If green: Phase D PoC → Phase E deliverables. If red: log pivot reason, next candidate, repeat.
5. Session ends with: proven advisory + disclosure guide + a ranked list of remaining candidates for the next session.


## Environment Gotchas (learned the hard way)

- **Shell timeouts kill servers**: use herdr pane for long-running processes;
- **Auth token model**: check the app's custom token model. Create tokens via the app's real model.
- **pip install -e . may fail** on flat-layout conflicts (docker/, assets/ packages collide) → `pip install` deps + set `PYTHONPATH=<repo>`.
- **chromium as root** needs `--no-sandbox` (via wrapper or `--browser-arg`).
- **`manage.py shell -c` scripts need the repo as cwd** (relative paths like `version.txt` are read from cwd).
- **Demo instances are often hardened** : a rejection on the public demo does NOT invalidate the finding — check the DEFAULT config in source, that's what ships.

## Final Checklist Before Reporting "Done"

- [ ] Targets chosen autonomously (vulnx pool + star-ranked GitHub pool)
- [ ] Pivot rule applied when a target was dry (reason logged)
- [ ] Novelty check completed with explicit verdict (incl. vulnx cross-check)
- [ ] PoC executed end-to-end with real artifacts (logs + exfiltrated content)
- [ ] Trigger alternatives documented
- [ ] Advisory written (CVSS, CWE, root cause, PoC, fixes, timeline)
- [ ] Disclosure guide written with email template
- [ ] Permalinks pinned to the release commit hash
- [ ] Remaining candidate shortlist noted for next session

create a folder in `/shared` that contains everything relevant you found poc, etc ... + ADVISORY and GUIDE-disclosure

