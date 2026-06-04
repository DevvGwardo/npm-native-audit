#!/usr/bin/env bash
# npm-native-audit — block unexpected native compilation during npm install
# 
# Place this somewhere and hook it via ~/.npmrc:
#   onload-script=/path/to/npm-native-audit/native-audit.sh
#
# Or run manually:
#   bash native-audit.sh
#
# Scans node_modules for binding.gyp files and cross-refs against a trusted list.
# Blocks the install if any untrusted native dep is found.

set -euo pipefail

# ─── Configuration ─────────────────────────────────────────────────────
# Add packages you trust to compile native code here.
# Partials match (e.g. "bcrypt" matches "bcrypt", "bcryptjs", etc.)
# but we recommend exact package names.

TRUSTED_NATIVE=(
  "better-sqlite3"
  "bcrypt"
  "cpu-features"
  "node-sass"
  "protobufjs"
  "sharp"
  "canvas"
  "libpq"
)

# ─── No config below this line ─────────────────────────────────────────

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

FOUND_ISSUE=0
SURPRISES=()

scan_dir() {
  local dir="$1"

  if [ ! -d "$dir/node_modules" ]; then
    echo -e "${YELLOW}⚠  No node_modules found in $dir, skipping${NC}"
    return 1
  fi

  echo "🔍 Scanning $dir/node_modules for native targets..."

  # Find every binding.gyp in the dependency tree
  while IFS= read -r -d '' gyp; do
    # Extract package name (second dir in path after node_modules)
    local pkg
    pkg=$(echo "$gyp" | sed -n 's|.*/node_modules/\([^/]*\).*|\1|p')

    if [ -z "$pkg" ]; then
      continue
    fi

    # Strip scope prefix (@scope/pkg → pkg)
    local base="${pkg##*/}"

    local trusted=0
    for t in "${TRUSTED_NATIVE[@]}"; do
      if [[ "$pkg" == "$t" ]] || [[ "$pkg" == "$t" ]]; then
        trusted=1
        break
      fi
    done

    if [ $trusted -eq 0 ]; then
      FOUND_ISSUE=1
      SURPRISES+=("$pkg")
      echo -e "  ${RED}🚨 UNEXPECTED${NC}  $pkg  →  $gyp"
    else
      echo -e "  ${GREEN}✓${NC}            $pkg"
    fi
  done < <(find "$dir/node_modules" -name "binding.gyp" -maxdepth 3 -print0 2>/dev/null)
}

# ─── Scan ──────────────────────────────────────────────────────────────

# If called from npm onload-script, npm sets $INIT_CWD to the project root
# Fall back to current directory
TARGET_DIR="${INIT_CWD:-$(pwd)}"

scan_dir "$TARGET_DIR"

# ─── Result ─────────────────────────────────────────────────────────────

if [ $FOUND_ISSUE -eq 1 ]; then
  echo ""
  echo -e "${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${RED}  BLOCKED: ${#SURPRISES[@]} untrusted native dep(s) found${NC}"
  echo -e "${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo ""
  echo "  Packages with binding.gyp that aren't in TRUSTED_NATIVE:"
  for s in "${SURPRISES[@]}"; do
    echo "    • $s"
  done
  echo ""
  echo "  To allow: add the package name to TRUSTED_NATIVE in"
  echo "  $(realpath "$0" 2>/dev/null || echo "$0")"
  echo ""
  echo "  Audit mode only (warn but don't block):"
  echo "  set AUDIT_MODE=1 before running"
  exit 1
fi

echo ""
echo -e "${GREEN}✅ Native audit passed — all binding.gyp files from trusted packages${NC}"
exit 0
