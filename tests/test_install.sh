#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_HOME="$(mktemp -d)"
SKILL_MD="$TMP_HOME/.claude/skills/best-practices/SKILL.md"
CACHE_DIR="$TMP_HOME/.claude/skills/best-practices/cache"

cleanup() { rm -rf "$TMP_HOME"; }
trap cleanup EXIT

pass=0; fail=0
ok()   { echo "  OK  $1"; ((pass++)) || true; }
ng()   { echo "  FAIL  $1"; ((fail++)) || true; }

echo ""
echo "Running install tests (HOME=$TMP_HOME)..."
echo ""

# Run install with fake HOME
HOME="$TMP_HOME" bash "$REPO_DIR/install.sh"

# Test 1: SKILL.md was created
[[ -f "$SKILL_MD" ]] && ok "SKILL.md created" || ng "SKILL.md not found"

# Test 2: No {{TOKEN}} placeholders remain
remaining=$(grep -c '{{' "$SKILL_MD" 2>/dev/null || true)
[[ "$remaining" -eq 0 ]] && ok "All tokens substituted" || ng "Tokens still present: $remaining"

# Test 3: coding_principles gist ID from config.yml appears in SKILL.md
GIST_CODING=$(grep "coding_principles:" "$REPO_DIR/config.yml" | sed 's/.*: *//' | cut -d'#' -f1 | tr -d '[:space:]')
grep -q "$GIST_CODING" "$SKILL_MD" && ok "coding_principles gist ID present" || ng "coding_principles gist ID missing"

# Test 4: tech_patterns gist ID appears in SKILL.md
GIST_TECH=$(grep "tech_patterns:" "$REPO_DIR/config.yml" | sed 's/.*: *//' | cut -d'#' -f1 | tr -d '[:space:]')
grep -q "$GIST_TECH" "$SKILL_MD" && ok "tech_patterns gist ID present" || ng "tech_patterns gist ID missing"

# Test 5: cache/ directory created
[[ -d "$CACHE_DIR" ]] && ok "cache/ directory created" || ng "cache/ directory not found"

# Test 6: SKILL.md frontmatter name is correct
grep -q "^name: best-practices" "$SKILL_MD" && ok "frontmatter name correct" || ng "frontmatter name missing/wrong"

echo ""
echo "Results: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]] && exit 0 || exit 1
