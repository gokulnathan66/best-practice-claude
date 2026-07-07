#!/usr/bin/env bash
set -euo pipefail

# ── locate repo root ──────────────────────────────────────────────────────────
# Works whether invoked as: ./install.sh, make install, or bash <(curl -s URL)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo "")"

CURL_MODE=false
if [[ -z "$SCRIPT_DIR" ]] || [[ ! -f "$SCRIPT_DIR/config.yml" ]]; then
  CURL_MODE=true
  SCRIPT_DIR="$(mktemp -d)"
  REPO_RAW="https://raw.githubusercontent.com/gokulnathan66/best-practice-claude/main"
  echo "Fetching config and templates from GitHub..."
  curl -fsSL "$REPO_RAW/config.yml" -o "$SCRIPT_DIR/config.yml"
  mkdir -p "$SCRIPT_DIR/skills/best-practices" "$SCRIPT_DIR/skills/best-practices-v2"
  curl -fsSL "$REPO_RAW/skills/best-practices/SKILL.md.template" \
    -o "$SCRIPT_DIR/skills/best-practices/SKILL.md.template"
  # v2 in curl mode is not supported (would need to recursively download resources/).
  # Curl users get v1 only; v2 requires `git clone` + `make install`.
  V2_SUPPORTED=false
else
  V2_SUPPORTED=true
fi

CONFIG="$SCRIPT_DIR/config.yml"
TEMPLATE="$SCRIPT_DIR/skills/best-practices/SKILL.md.template"
SKILL_DIR="$HOME/.claude/skills/best-practices"
TEMPLATE_V2="$SCRIPT_DIR/skills/best-practices-v2/SKILL.md.template"
SKILL_DIR_V2="$HOME/.claude/skills/best-practices-v2"
RESOURCES_V2="$SCRIPT_DIR/skills/best-practices-v2/resources"

# ── parse config.yml (no external deps — pure grep/sed) ───────────────────────
# cut before tr: trim inline comments first, then strip whitespace
parse_yml() { grep "^  $1:" "$CONFIG" | sed 's/.*: *//' | cut -d'#' -f1 | tr -d '[:space:]'; }

GIST_CODING=$(parse_yml coding_principles)
GIST_TECH=$(parse_yml tech_patterns)
GIST_DESIGN=$(parse_yml design_systems)
GITHUB_USER=$(grep "^github_user:" "$CONFIG" | sed 's/.*: *//' | cut -d'#' -f1 | tr -d '[:space:]')

if [[ -z "$GIST_CODING" || -z "$GIST_TECH" || -z "$GIST_DESIGN" || -z "$GITHUB_USER" ]]; then
  echo "❌  Failed to parse config.yml — check the file format." >&2
  exit 1
fi

# ── install v1 (gist-backed) ──────────────────────────────────────────────────
mkdir -p "$SKILL_DIR"

sed \
  -e "s|{{GIST_CODING_PRINCIPLES}}|$GIST_CODING|g" \
  -e "s|{{GIST_TECH_PATTERNS}}|$GIST_TECH|g" \
  -e "s|{{GIST_DESIGN_SYSTEMS}}|$GIST_DESIGN|g" \
  -e "s|{{SKILL_DIR}}|$SKILL_DIR|g" \
  -e "s|{{GITHUB_USER}}|$GITHUB_USER|g" \
  "$TEMPLATE" > "$SKILL_DIR/SKILL.md"

echo "✅  best-practices (v1, gist-backed) installed to $SKILL_DIR"

# ── install v2 (bundled resources) — only when running from a real checkout ───
if $V2_SUPPORTED && [[ -f "$TEMPLATE_V2" && -d "$RESOURCES_V2" ]]; then
  mkdir -p "$SKILL_DIR_V2"

  sed \
    -e "s|{{SKILL_DIR}}|$SKILL_DIR_V2|g" \
    -e "s|{{GIST_CODING_PRINCIPLES}}|$GIST_CODING|g" \
    -e "s|{{GIST_TECH_PATTERNS}}|$GIST_TECH|g" \
    -e "s|{{GIST_DESIGN_SYSTEMS}}|$GIST_DESIGN|g" \
    -e "s|{{GITHUB_USER}}|$GITHUB_USER|g" \
    "$TEMPLATE_V2" > "$SKILL_DIR_V2/SKILL.md"

  # Copy bundled resources (refresh each install — safe to overwrite).
  rm -rf "$SKILL_DIR_V2/resources"
  cp -R "$RESOURCES_V2" "$SKILL_DIR_V2/resources"

  echo "✅  best-practices-v2 (bundled + WebFetch) installed to $SKILL_DIR_V2"
else
  echo "ℹ️   v2 (bundled) skipped — requires a full repo checkout (git clone + make install)"
fi

$CURL_MODE && rm -rf "$SCRIPT_DIR" || true

echo ""
echo "Trigger phrases:"
echo "  • write a FastAPI endpoint following my standards"
echo "  • review this code against my best practices"
echo "  • apply my patterns to this service"
echo "  • build this with Glass Studio design system"
