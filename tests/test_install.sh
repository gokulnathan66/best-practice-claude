#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_HOME="$(mktemp -d)"
SKILL_MD="$TMP_HOME/.claude/skills/best-practices/SKILL.md"
SKILL_MD_V2="$TMP_HOME/.claude/skills/best-practices-v2/SKILL.md"
RESOURCES_V2="$TMP_HOME/.claude/skills/best-practices-v2/resources"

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

# Test 5: SKILL.md frontmatter name is correct
grep -q "^name: best-practices" "$SKILL_MD" && ok "frontmatter name correct" || ng "frontmatter name missing/wrong"

# Test 6: No cache/ directory paths leak into SKILL.md (caching content as a topic is fine)
! grep -q "cache/" "$SKILL_MD" && ok "no cache/ paths in SKILL.md" || ng "cache/ paths still present in SKILL.md"

# ── v2 tests ──────────────────────────────────────────────────────────────────

# Test 7: v2 SKILL.md was created
[[ -f "$SKILL_MD_V2" ]] && ok "v2 SKILL.md created" || ng "v2 SKILL.md not found"

# Test 8: v2 has no unsubstituted tokens
v2_remaining=$(grep -c '{{' "$SKILL_MD_V2" 2>/dev/null || true)
[[ "$v2_remaining" -eq 0 ]] && ok "v2 tokens substituted" || ng "v2 tokens still present: $v2_remaining"

# Test 9: v2 frontmatter name is best-practices-v2
grep -q "^name: best-practices-v2" "$SKILL_MD_V2" && ok "v2 frontmatter name correct" || ng "v2 frontmatter name missing/wrong"

# Test 10: v2 resources/ folder copied
[[ -d "$RESOURCES_V2/coding-principles" && -d "$RESOURCES_V2/tech-patterns" && -d "$RESOURCES_V2/design-systems" ]] \
  && ok "v2 resources subfolders present" || ng "v2 resources subfolders missing"

# Test 11: v2 has expected file counts (12 + 13 + 2)
cp_count=$(ls "$RESOURCES_V2/coding-principles" 2>/dev/null | wc -l | tr -d ' ')
tp_count=$(ls "$RESOURCES_V2/tech-patterns" 2>/dev/null | wc -l | tr -d ' ')
ds_count=$(ls "$RESOURCES_V2/design-systems" 2>/dev/null | wc -l | tr -d ' ')
[[ "$cp_count" -eq 12 && "$tp_count" -eq 13 && "$ds_count" -eq 2 ]] \
  && ok "v2 resource counts correct (12/13/2)" \
  || ng "v2 resource counts wrong: cp=$cp_count tp=$tp_count ds=$ds_count"

# Test 12: v2 SKILL.md does not reference gist URLs (it's bundled-only)
! grep -q "gist.githubusercontent" "$SKILL_MD_V2" && ok "v2 has no gist URLs" || ng "v2 leaks gist URLs"

echo ""
echo "Results: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]] && exit 0 || exit 1
