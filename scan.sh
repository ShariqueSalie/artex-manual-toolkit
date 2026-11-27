#!/usr/bin/env bash
# Manual security assessment starter template.
# USE ONLY ON SYSTEMS YOU ARE AUTHORIZED TO TEST.
#
# Usage:
#   ./scan.sh <target>                 # passive recon only (default)
#   ./scan.sh <target> --active        # + nmap, crawl, fuzzing
#   ./scan.sh <target> --vuln          # + nuclei, sqlmap, dalfox
#   ./scan.sh <target> --all           # passive + active + vuln
#
# Optional environment variables:
#   OUT=~/assessments/acme-2026        # output directory
#   WORDLIST=~/wordlists/common.txt    # wordlist for ffuf
#   URL=https://target/app             # override crawl/fuzz/vuln URL
#                                      # default: first live URL found by httpx

set -euo pipefail

TARGET="${1:-}"
OUT="${OUT:-$HOME/assessments/$(date +%Y%m%d-%H%M%S)}"
WORDLIST="${WORDLIST:-$HOME/wordlists/common.txt}"
URL_SET=0
[ -n "${URL:-}" ] && URL_SET=1
URL="${URL:-https://$TARGET}"

ACTIVE=0
VULN=0

usage() {
  sed -n '2,14p' "$0"
  exit "${1:-1}"
}

if [ "$TARGET" = "-h" ] || [ "$TARGET" = "--help" ]; then usage 0; fi
[ -n "$TARGET" ] || usage
shift
while [ $# -gt 0 ]; do
  case "$1" in
    --active) ACTIVE=1 ;;
    --vuln)   VULN=1 ;;
    --all)    ACTIVE=1; VULN=1 ;;
    -h|--help) usage 0 ;;
    *) echo "Unknown option: $1" >&2; usage ;;
  esac
  shift
done

# ---------------------------------------------------------------- safety gate
printf '\nTarget: %s\nOutput: %s\n' "$TARGET" "$OUT"
printf 'Do you have written authorization to assess %s? [y/N] ' "$TARGET"
read -r answer
[ "$answer" = "y" ] || { echo "Aborting."; exit 1; }

printf 'Authorization reference (who approved / ticket or email ref): '
read -r AUTH_REF
printf 'Scope (domains, IPs, or systems in scope): '
read -r SCOPE
printf 'Exclusions (out of scope, or press Enter for none): '
read -r EXCLUSIONS

AUTH_REF="${AUTH_REF:-not recorded}"
SCOPE="${SCOPE:-not recorded}"
EXCLUSIONS="${EXCLUSIONS:-none}"

mkdir -p "$OUT"/{recon,scan,web,vuln,evidence}
export PATH="$HOME/.local/bin:$PATH"

step() { printf '\n[+] %s\n' "$*"; }
skip() { printf '    (skipped: %s)\n' "$*"; }

cat > "$OUT/NOTES.md" <<EOF
# Assessment notes — $TARGET

Date: $(date -u +%Y-%m-%dT%H:%M:%SZ)
Authorization: $AUTH_REF
Scope: $SCOPE
Exclusions: $EXCLUSIONS

## Findings

| # | Title | Severity | Evidence | Status |
|---|-------|----------|----------|--------|
| 1 |       |          |          |        |

## Timeline

- $(date -u +%H:%M) — assessment started
EOF

# ---------------------------------------------------------------- 1. passive
step "Passive recon"
whois "$TARGET"          > "$OUT/recon/whois.txt"   2>&1 || skip whois
dig +short "$TARGET" A   > "$OUT/recon/dig-a.txt"   2>&1 || skip "dig A"
dig +short "$TARGET" MX  > "$OUT/recon/dig-mx.txt"  2>&1 || skip "dig MX"
dig +short "$TARGET" NS  > "$OUT/recon/dig-ns.txt"  2>&1 || skip "dig NS"

step "Subdomain enumeration (subfinder)"
subfinder -d "$TARGET" -o "$OUT/recon/subdomains.txt" 2>&1 || skip subfinder

step "Broad passive recon (bbot)"
bbot -s "$TARGET" -p subdomain-enum -om json -o "$OUT/recon/bbot" 2>&1 || skip bbot

step "HTTP probing of discovered hosts"
if [ -s "$OUT/recon/subdomains.txt" ]; then
  httpx -l "$OUT/recon/subdomains.txt" -status-code -title -tech-detect \
    -o "$OUT/web/httpx.txt" 2>&1 || skip httpx
else
  # No subdomains found (common for IP targets): probe both HTTP and HTTPS.
  httpx -u "http://$TARGET" -u "https://$TARGET" -status-code -title -tech-detect \
    -o "$OUT/web/httpx.txt" 2>&1 || skip httpx
fi

# Use the first live URL httpx found for all web-based phases, unless the
# caller explicitly set URL=... (otherwise port 443 gets guessed blindly).
if [ "$URL_SET" -eq 0 ] && [ -f "$OUT/web/httpx.txt" ]; then
  LIVE_URL="$(awk '$1 ~ /^https?:\/\// && $2 ~ /^\[2/ {print $1; exit}' \
    "$OUT/web/httpx.txt" 2>/dev/null || true)"
  [ -n "$LIVE_URL" ] || LIVE_URL="$(awk '$1 ~ /^https?:\/\// {print $1; exit}' \
    "$OUT/web/httpx.txt" 2>/dev/null || true)"
  if [ -n "$LIVE_URL" ]; then
    URL="$LIVE_URL"
    printf '    Using live URL from httpx: %s\n' "$URL"
  else
    printf '    (no live URL from httpx; falling back to %s)\n' "$URL"
  fi
fi

# ---------------------------------------------------------------- 2. active
if [ "$ACTIVE" -eq 1 ]; then
  step "Port and service scan (nmap)"
  nmap -sV -sC --open -oA "$OUT/scan/nmap" "$TARGET" 2>&1 || skip nmap

  step "Web crawling (katana)"
  katana -u "$URL" -o "$OUT/web/katana.txt" 2>&1 || skip katana

  step "Content fuzzing (ffuf)"
  if [ -f "$WORDLIST" ]; then
    ffuf -u "$URL/FUZZ" -w "$WORDLIST" -of json \
      -o "$OUT/web/ffuf.json" 2>&1 || skip ffuf
  else
    skip "ffuf — no wordlist at $WORDLIST (set WORDLIST=...)"
  fi
else
  skip "active phase (use --active)"
fi

# ---------------------------------------------------------------- 3. vulns
if [ "$VULN" -eq 1 ]; then
  step "Vulnerability scan (nuclei)"
  nuclei -u "$URL" -o "$OUT/vuln/nuclei.txt" 2>&1 || skip nuclei

  step "SQL injection check (sqlmap)"
  sqlmap -u "$URL/?id=1" --batch --output-dir="$OUT/vuln/sqlmap" 2>&1 || skip sqlmap

  step "XSS check (dalfox)"
  dalfox url "$URL/?q=test" -o "$OUT/vuln/dalfox.txt" 2>&1 || skip dalfox
else
  skip "vulnerability phase (use --vuln)"
fi

# ---------------------------------------------------------------- 4. manual
step "Manual verification reminders"
cat >> "$OUT/NOTES.md" <<EOF

## Manual checks (do these yourself, don't trust tool output blindly)

- [ ] Confirm every finding by hand and save a replayable request/response
- [ ] Test authorization boundaries with two different user sessions
- [ ] Review crawled endpoints for hidden parameters and APIs
- [ ] Check rate limiting / business logic (tools won't find these)
- [ ] Screenshot or export evidence into evidence/
- [ ] Re-test fixes before marking items closed
EOF

printf '\n[+] Done. Results in: %s\n' "$OUT"
printf '    Open %s/NOTES.md to record findings.\n' "$OUT"
