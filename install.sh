#!/usr/bin/env bash
# Install the ARTEX scanner toolchain manually on Fedora (no AI, no container).
#
# Usage:
#   ./install.sh                 # user-level tools only (~/.local/bin)
#   ./install.sh --system        # also install OS packages (needs sudo)
#
# Pinned to BaaRai/ARTEX main versions, except nuclei-templates, which uses
# the newer upstream release v10.5.3 (ARTEX main pins v10.5.1).
# USE ONLY ON SYSTEMS YOU ARE AUTHORIZED TO TEST.

set -euo pipefail

BIN="$HOME/.local/bin"
SHARE="$HOME/.local/share/ARTEX-tools"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$BIN" "$SHARE"

WITH_SYSTEM=0
case "${1:-}" in
  --system) WITH_SYSTEM=1 ;;
  -h|--help)
    sed -n '2,9p' "$0"
    exit 0
    ;;
  "") ;;
  *) echo "Unknown option: $1" >&2; exit 1 ;;
esac

step() { printf '\n[+] %s\n' "$*"; }
skip() { printf '    (skipped: %s)\n' "$*"; }
need() { command -v "$1" >/dev/null 2>&1 || { echo "Missing prerequisite: $1" >&2; exit 1; }; }

for c in curl git tar unzip sha256sum python3; do need "$c"; done

case "$(uname -m)" in
  x86_64)  PDARCH=amd64; FFUFARCH=amd64; DALFOXARCH=x86_64 ;;
  aarch64) PDARCH=arm64;  FFUFARCH=arm64;  DALFOXARCH=aarch64 ;;
  *) echo "Unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac

fetch() {
  local url="$1" file="$2" want="$3"
  printf '    downloading %s ... ' "$file"
  curl -fsSL --retry 3 "$url" -o "$TMP/$file"
  local got
  got="$(sha256sum "$TMP/$file" | cut -d' ' -f1)"
  [ "$want" = "$got" ] || { echo "CHECKSUM MISMATCH: $file (want $want, got $got)" >&2; exit 1; }
  echo "ok"
}

install_archive() {
  local file="$1" name="$2" dest="$3" dir="$TMP/x-$3"
  mkdir -p "$dir"
  case "$file" in
    *.zip)     unzip -q "$TMP/$file" -d "$dir" ;;
    *.tar.gz)  tar -xzf "$TMP/$file" -C "$dir" ;;
  esac
  local found
  found="$(find "$dir" -type f -name "$name" | head -1)"
  [ -n "$found" ] || { echo "$name not found in $file" >&2; exit 1; }
  install -m 0755 "$found" "$BIN/$dest"
}

GH="https://github.com"

step "ProjectDiscovery / web tools"
case "$PDARCH" in
  amd64)
    NUCLEI_SUM=ea63d4ae232808cd7c6bc00d0142428e231fab59dae01042246097d195835ab6
    HTTPX_SUM=9d8439e8b6c9aa7d1e2314817a392e00d5178da3af5652f7475f88868f418f76
    SUBFINDER_SUM=a39c3e5c7a26ef3c430915c4d6cbf7716a00f26769a75e9405aba796142eba37
    KATANA_SUM=cb027ae99d0757061b70c07a15c7a80f62c5a535ab52c4a329f80c4b0a7309d2
    FFUF_SUM=b2a3c725fcb9da175159682f54d6e9149f2905b00d84d155e7efc5d599975ceb
    DALFOX_SUM=c11cfd2f8261973f0a2a2a1eba5a147ce77712a29acfa6343f9847fb8bb7eca2
    ;;
  arm64)
    NUCLEI_SUM=8044e3d9768ba0a744b2872c1a87e813006f013da97ca9f50f7661a4203bec07
    HTTPX_SUM=fd7b123c1dfbc3d69f19f524e4eebcd6ec06b9a6cbd56813c76f11645197331e
    SUBFINDER_SUM=24913d49dddc1d3a5e99a4a7580da5be980959b9415b96f52c4f7f4124392190
    KATANA_SUM=80e269210727a855511ffac8dfb01297b2344742acec71a35e8ba4a67a90f0f2
    FFUF_SUM=e2d712615d53da797ee929006e41f2df5a7960a5353133db9c150ddaa22ae4e8
    DALFOX_SUM=fd56b0b7da2d06868cd73b504f41d21314629feffcd5bdc97718db1c9dd2fa70
    ;;
esac

fetch "$GH/projectdiscovery/nuclei/releases/download/v3.11.1/nuclei_3.11.1_linux_${PDARCH}.zip" \
  nuclei.zip "$NUCLEI_SUM"
install_archive nuclei.zip nuclei nuclei-bin

fetch "$GH/projectdiscovery/httpx/releases/download/v1.12.0/httpx_1.12.0_linux_${PDARCH}.zip" \
  httpx.zip "$HTTPX_SUM"
install_archive httpx.zip httpx httpx

fetch "$GH/projectdiscovery/subfinder/releases/download/v2.17.0/subfinder_2.17.0_linux_${PDARCH}.zip" \
  subfinder.zip "$SUBFINDER_SUM"
install_archive subfinder.zip subfinder subfinder

fetch "$GH/projectdiscovery/katana/releases/download/v1.8.0/katana_1.8.0_linux_${PDARCH}.zip" \
  katana.zip "$KATANA_SUM"
install_archive katana.zip katana katana

fetch "$GH/ffuf/ffuf/releases/download/v2.3.0/ffuf_2.3.0_linux_${FFUFARCH}.tar.gz" \
  ffuf.tar.gz "$FFUF_SUM"
install_archive ffuf.tar.gz ffuf ffuf

fetch "$GH/hahwul/dalfox/releases/download/v3.2.4/dalfox-v3.2.4-linux-${DALFOXARCH}-musl.tar.gz" \
  dalfox.tar.gz "$DALFOX_SUM"
install_archive dalfox.tar.gz dalfox dalfox

step "sqlmap 1.9.9"
if [ ! -d "$SHARE/sqlmap/.git" ]; then
  git clone --quiet --depth 1 --branch 1.9.9 "$GH/sqlmapproject/sqlmap.git" "$SHARE/sqlmap"
fi
COMMIT="$(git -C "$SHARE/sqlmap" rev-parse HEAD)"
[ "$COMMIT" = "cceda39208b5aad478de2c3f731df4239d9881f6" ] || {
  echo "sqlmap commit mismatch: $COMMIT" >&2; exit 1;
}
ln -sf "$SHARE/sqlmap/sqlmap.py" "$BIN/sqlmap"

step "bbot 3.0.2 (needs Python 3.10-3.13)"
PYCMD=python3
PYVER="$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
case "$PYVER" in
  3.10|3.11|3.12|3.13) ;;
  *)
    echo "    system Python $PYVER unsupported; installing CPython 3.13 via uv"
    if ! command -v uv >/dev/null 2>&1; then
      python3 -m pip install --user --quiet uv
    fi
    "$HOME/.local/bin/uv" python install 3.13
    PYCMD="$("$HOME/.local/bin/uv" python find 3.13)"
    ;;
esac
rm -rf "$SHARE/bbot-venv"
if command -v uv >/dev/null 2>&1; then
  "$HOME/.local/bin/uv" venv --python "$PYCMD" "$SHARE/bbot-venv" >/dev/null
  "$HOME/.local/bin/uv" pip install --quiet --python "$SHARE/bbot-venv/bin/python" 'bbot==3.0.2'
else
  "$PYCMD" -m venv "$SHARE/bbot-venv"
  "$SHARE/bbot-venv/bin/python" -m pip install --quiet --no-cache-dir 'bbot==3.0.2'
fi
ln -sf "$SHARE/bbot-venv/bin/bbot" "$BIN/bbot"

step "nuclei-templates v10.5.3"
if [ ! -d "$SHARE/nuclei-templates/.git" ]; then
  git clone --quiet --depth 1 --branch v10.5.3 \
    "$GH/projectdiscovery/nuclei-templates.git" "$SHARE/nuclei-templates"
fi
COMMIT="$(git -C "$SHARE/nuclei-templates" rev-parse HEAD)"
[ "$COMMIT" = "06e2a782a9a17331248f1d5b970e155b825213df" ] || {
  echo "templates commit mismatch: $COMMIT" >&2; exit 1;
}
COUNT="$(find "$SHARE/nuclei-templates" -name '*.yaml' | wc -l)"
[ "$COUNT" -gt 10000 ] || { echo "too few templates: $COUNT" >&2; exit 1; }

cat > "$BIN/nuclei" <<EOF
#!/usr/bin/env bash
export NUCLEI_TEMPLATES_DIR="$SHARE/nuclei-templates"
export DISABLE_NUCLEI_TEMPLATES_PUBLIC_DOWNLOAD=true
exec "$BIN/nuclei-bin" "\$@"
EOF
chmod +x "$BIN/nuclei"

# Record the local template version so nuclei doesn't report it as blank/outdated.
python3 - "$SHARE/nuclei-templates" <<'PY'
import json, pathlib, sys
cfg = pathlib.Path.home() / ".config/nuclei/.templates-config.json"
data = json.loads(cfg.read_text()) if cfg.exists() else {}
data["nuclei-templates-directory"] = sys.argv[1]
data["nuclei-templates-version"] = "v10.5.3"
cfg.parent.mkdir(parents=True, exist_ok=True)
cfg.write_text(json.dumps(data, separators=(",", ":")))
PY

if [ "$WITH_SYSTEM" -eq 1 ]; then
  step "OS packages (sudo)"
  sudo dnf install -y nmap masscan hydra john hashcat ncrack netcat socat tcpdump \
    bind-utils iproute2 jq ripgrep git curl wget unzip python3-pip \
    aircrack-ng iw
else
  skip "OS packages (re-run with --system)"
fi

cat > "$SHARE/VERSIONS.txt" <<EOF
Installed $(date -u +%Y-%m-%d) from BaaRai/ARTEX pinned versions:
nuclei 3.11.1, httpx 1.12.0, subfinder 2.17.0, katana 1.8.0,
ffuf 2.3.0, dalfox 3.2.4, sqlmap 1.9.9, bbot 3.0.2,
nuclei-templates v10.5.3 ($COUNT templates), python for bbot: $PYVER
(templates updated past the ARTEX main pin of v10.5.1)
EOF

step "Verified installs"
export PATH="$BIN:$PATH"
printf '  nuclei    %s\n' "$(nuclei -version 2>&1 | grep -o 'v[0-9.]*' | head -1)"
printf '  httpx     %s\n' "$(httpx -version 2>&1 | grep -o 'v[0-9.]*' | head -1)"
printf '  subfinder %s\n' "$(subfinder -version 2>&1 | grep -o 'v[0-9.]*' | head -1)"
printf '  katana    %s\n' "$(katana -version 2>&1 | grep -o 'v[0-9.]*' | head -1)"
printf '  ffuf      %s\n' "$(ffuf -V 2>&1 | grep -o '[0-9.]*' | head -1)"
printf '  dalfox    %s\n' "$(dalfox --version 2>&1 | grep -o '[0-9.]*' | head -1)"
printf '  sqlmap    %s\n' "$(sqlmap --version 2>&1 | head -1 | cut -d'#' -f1)"
printf '  bbot      %s\n' "$(bbot --version 2>&1 | grep -o '[0-9.]*' | tail -1)"
printf '  templates %s\n' "$(nuclei -tl -silent -duc 2>/dev/null | wc -l)"

echo
echo "Done. Tools are in $BIN; scan template is in ~/manual-security-template/"
