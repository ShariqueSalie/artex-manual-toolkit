# Manual security assessment — quick start

Non-AI version of the ARTEX workflow. Tools are in `~/.local/bin`.

**Only test systems you are authorized to assess.**

## Install the tools

```bash
git clone <this-repo> ~/manual-security-template
cd ~/manual-security-template
./install.sh                # user-level, no sudo
./install.sh --system       # also install OS packages (needs sudo)
```

The installer pins the same versions and SHA-256 digests as the ARTEX
Dockerfile, installs everything into `~/.local/bin`, and handles the
Python-version workaround for bbot automatically. nuclei-templates is the
one exception: it uses upstream v10.5.3 instead of the ARTEX main pin of
v10.5.1, and the installer records that version in nuclei's config so it
is no longer reported as outdated. With `--system` it also
installs the OS-level tools, including `aircrack-ng` and `iw` for Wi-Fi
auditing (needs a monitor-mode capable adapter). Fedora 45 retired the old
`wireless-tools` package; `iw` replaces `iwconfig`/`iwlist`.

## Start here

```bash
cd ~/manual-security-template
chmod +x scan.sh

# Phase 1 — passive recon (safe, no active probes)
./scan.sh example.com

# Phase 2 — add port scanning, crawling, fuzzing
./scan.sh example.com --active

# Everything
./scan.sh example.com --all
```

`example.com` is a placeholder — substitute a target you own or have
written permission to test. The script prompts for an authorization
reference, scope, and exclusions, and writes them into `NOTES.md`.
Results land in `~/assessments/<timestamp>/` unless you set `OUT`.

## Useful variables

```bash
OUT=~/assessments/acme              # where to write results
WORDLIST=~/wordlists/common.txt     # needed for ffuf
URL=https://app.example.com         # override URL for katana/ffuf/vuln tools
                                    # by default the first live URL from httpx
                                    # is used (e.g. http://<ip> when 443 is closed)
```

Example:

```bash
OUT=~/assessments/acme URL=https://app.example.com \
  WORDLIST=~/wordlists/common.txt ./scan.sh example.com --all
```

## Output layout

```
assessments/<timestamp>/
├── NOTES.md          # findings table + manual checklist
├── recon/
│   ├── whois.txt
│   ├── dig-a.txt / dig-mx.txt / dig-ns.txt
│   ├── subdomains.txt
│   └── bbot/         # bbot JSON events
├── scan/
│   └── nmap.nmap / nmap.xml / nmap.gnmap
├── web/
│   ├── httpx.txt
│   ├── katana.txt
│   └── ffuf.json
├── vuln/
│   ├── nuclei.txt
│   ├── dalfox.txt
│   └── sqlmap/
└── evidence/
```

## Phase cheat sheet

| Phase | Tool | Command |
|-------|------|---------|
| Ownership | whois / dig | `whois <target>` · `dig +short <target> A` |
| Subdomains | subfinder | `subfinder -d <domain> -o subs.txt` |
| Broad recon | bbot | `bbot -s <domain> -p subdomain-enum -om json -o out/` |
| HTTP probe | httpx | `httpx -l subs.txt -status-code -title -tech-detect` |
| Ports | nmap | `nmap -sV -sC --open -oA scan <target>` |
| Crawl | katana | `katana -u <url> -o crawl.txt` |
| Fuzz | ffuf | `ffuf -u <url>/FUZZ -w wordlist.txt` |
| Vulns | nuclei | `nuclei -u <url> -o nuclei.txt` |
| SQLi | sqlmap | `sqlmap -u '<url>?id=1' --batch` |
| XSS | dalfox | `dalfox url '<url>?q=test'` |
| Passwords | hydra | `hydra -l admin -P list <host> http-post-form ...` |
| Offline crack | hashcat | `hashcat -m 13100 hash.txt list.txt` |

Add `--active` / `--vuln` to the script for those phases; password attacks are
intentionally left as manual commands because they need target-specific
context and strict authorization.

## What this does not do

- No automatic chaining based on findings — you decide the next step.
- No evidence database, dedup, or report generation (ARTEX's job).
- No policy gate — you are responsible for scope and rate limits.

## Reminder

A tool reporting something is not proof. Confirm each finding manually,
keep replayable evidence, and re-test after fixes.
