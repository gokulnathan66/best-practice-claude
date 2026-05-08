# best-practice-claude Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Scaffold the `best-practice-claude` GitHub repo — a publishable Claude Code skill that wraps personal engineering best-practice gists with a configurable, installable package.

**Architecture:** A shell-based installer reads `config.yml` for gist IDs, substitutes tokens in `SKILL.md.template`, and writes the final `SKILL.md` to `~/.claude/skills/best-practices/`. The repo ships no docs — content stays in gists. A `plugin.yml` makes the skill registry-installable.

**Tech Stack:** Bash, YAML (config), Makefile, Claude Code skill format (`SKILL.md`)

---

## File Map

| File | Action | Responsibility |
|---|---|---|
| `plugin.yml` | Create | Plugin manifest for registry install |
| `config.yml` | Create | Gist IDs — single override point for forks |
| `skills/best-practices/SKILL.md.template` | Create | SKILL.md with `{{TOKEN}}` placeholders |
| `install.sh` | Create | Token substitution + file placement |
| `tests/test_install.sh` | Create | Smoke tests for install.sh |
| `Makefile` | Create | `make install / uninstall / update / test` |
| `README.md` | Create | All 3 install paths + customization guide |
| `.gitignore` | Create | Ignore OS noise |

---

### Task 1: Repo skeleton — plugin.yml, config.yml, .gitignore

**Files:**
- Create: `plugin.yml`
- Create: `config.yml`
- Create: `.gitignore`

- [ ] **Step 1: Create plugin.yml**

```yaml
name: best-practice-claude
version: 1.0.0
description: Personal engineering best practices skill for Claude Code — gist-backed, fork-friendly
author: gokulnathan66
skills:
  - best-practices
```

- [ ] **Step 2: Create config.yml**

```yaml
# Gist IDs for the three best-practice gist collections.
# Fork this repo and change these values to point at your own gists.
gists:
  coding_principles: af85f17f835c12ff3fc6fffb9c644d29   # coding/ folder, files 01-12
  tech_patterns:     1759b71583d786451527d5b36a05ddff   # FastAPI, LangGraph, Bedrock, Docker…
  design_systems:    713b772cd47b1fcd8fe79bc655535a58   # Glass Studio, Sharp Dashboard

# GitHub username (used to build gist raw URLs)
github_user: gokulnathan66
```

- [ ] **Step 3: Create .gitignore**

```gitignore
.DS_Store
*.swp
*~
/tmp/
```

- [ ] **Step 4: Commit**

```bash
git add plugin.yml config.yml .gitignore
git commit -m "feat: add repo skeleton — plugin.yml, config.yml, .gitignore"
```

---

### Task 2: SKILL.md.template — tokenise the current SKILL.md

**Files:**
- Create: `skills/best-practices/SKILL.md.template`

The template is the existing `~/.claude/skills/best-practices/SKILL.md` with five tokens replacing hardcoded values:

| Hardcoded value | Token |
|---|---|
| `af85f17f835c12ff3fc6fffb9c644d29` | `{{GIST_CODING_PRINCIPLES}}` |
| `1759b71583d786451527d5b36a05ddff` | `{{GIST_TECH_PATTERNS}}` |
| `713b772cd47b1fcd8fe79bc655535a58` | `{{GIST_DESIGN_SYSTEMS}}` |
| `/Users/gokulnathanb/.claude/skills/best-practices/` | `{{SKILL_DIR}}/` |
| `gokulnathan66` (in gist URLs only) | `{{GITHUB_USER}}` |

- [ ] **Step 1: Create the skills directory**

```bash
mkdir -p skills/best-practices
```

- [ ] **Step 2: Copy and tokenise the existing SKILL.md**

```bash
sed \
  -e 's|af85f17f835c12ff3fc6fffb9c644d29|{{GIST_CODING_PRINCIPLES}}|g' \
  -e 's|1759b71583d786451527d5b36a05ddff|{{GIST_TECH_PATTERNS}}|g' \
  -e 's|713b772cd47b1fcd8fe79bc655535a58|{{GIST_DESIGN_SYSTEMS}}|g' \
  -e 's|/Users/gokulnathanb/.claude/skills/best-practices/|{{SKILL_DIR}}/|g' \
  -e 's|gist.githubusercontent.com/gokulnathan66/|gist.githubusercontent.com/{{GITHUB_USER}}/|g' \
  -e 's|gist.github.com/gokulnathan66/|gist.github.com/{{GITHUB_USER}}/|g' \
  ~/.claude/skills/best-practices/SKILL.md \
  > skills/best-practices/SKILL.md.template
```

- [ ] **Step 3: Verify tokens were inserted (should print 3 matches)**

```bash
grep -c '{{GIST_' skills/best-practices/SKILL.md.template
```
Expected output: `3`

```bash
grep -c '{{SKILL_DIR}}' skills/best-practices/SKILL.md.template
```
Expected output: `2` (appears twice — once in the path declaration, once in the cache path line)

- [ ] **Step 4: Commit**

```bash
git add skills/
git commit -m "feat: add SKILL.md.template with configurable gist ID tokens"
```

---

### Task 3: install.sh — token substitution + placement

**Files:**
- Create: `install.sh`

- [ ] **Step 1: Write the failing test first (see Task 4, Step 1) — come back here after**

> Skip ahead to Task 4 Step 1, run the test to see it fail, then return here.

- [ ] **Step 2: Create install.sh**

```bash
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
  echo "Fetching config and template from GitHub..."
  curl -fsSL "$REPO_RAW/config.yml" -o "$SCRIPT_DIR/config.yml"
  mkdir -p "$SCRIPT_DIR/skills/best-practices"
  curl -fsSL "$REPO_RAW/skills/best-practices/SKILL.md.template" \
    -o "$SCRIPT_DIR/skills/best-practices/SKILL.md.template"
fi

CONFIG="$SCRIPT_DIR/config.yml"
TEMPLATE="$SCRIPT_DIR/skills/best-practices/SKILL.md.template"
SKILL_DIR="$HOME/.claude/skills/best-practices"

# ── parse config.yml (no external deps — pure grep/sed) ───────────────────────
parse_yml() { grep "^  $1:" "$CONFIG" | sed 's/.*: *//' | tr -d '[:space:]#' | cut -d'#' -f1; }

GIST_CODING=$(parse_yml coding_principles)
GIST_TECH=$(parse_yml tech_patterns)
GIST_DESIGN=$(parse_yml design_systems)
GITHUB_USER=$(grep "^github_user:" "$CONFIG" | sed 's/.*: *//' | tr -d '[:space:]')

if [[ -z "$GIST_CODING" || -z "$GIST_TECH" || -z "$GIST_DESIGN" || -z "$GITHUB_USER" ]]; then
  echo "❌  Failed to parse config.yml — check the file format." >&2
  exit 1
fi

# ── install ───────────────────────────────────────────────────────────────────
mkdir -p "$SKILL_DIR/cache"

sed \
  -e "s|{{GIST_CODING_PRINCIPLES}}|$GIST_CODING|g" \
  -e "s|{{GIST_TECH_PATTERNS}}|$GIST_TECH|g" \
  -e "s|{{GIST_DESIGN_SYSTEMS}}|$GIST_DESIGN|g" \
  -e "s|{{SKILL_DIR}}|$SKILL_DIR|g" \
  -e "s|{{GITHUB_USER}}|$GITHUB_USER|g" \
  "$TEMPLATE" > "$SKILL_DIR/SKILL.md"

$CURL_MODE && rm -rf "$SCRIPT_DIR"

echo ""
echo "✅  best-practices skill installed to $SKILL_DIR"
echo ""
echo "Trigger phrases:"
echo "  • write a FastAPI endpoint following my standards"
echo "  • review this code against my best practices"
echo "  • apply my patterns to this service"
echo "  • build this with Glass Studio design system"
```

- [ ] **Step 3: Make executable**

```bash
chmod +x install.sh
```

- [ ] **Step 4: Commit**

```bash
git add install.sh
git commit -m "feat: add install.sh with config-driven token substitution"
```

---

### Task 4: tests/test_install.sh — smoke tests

**Files:**
- Create: `tests/test_install.sh`

- [ ] **Step 1: Write the test before install.sh exists (TDD — run after Task 2 is done)**

```bash
mkdir -p tests
cat > tests/test_install.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_HOME="$(mktemp -d)"
SKILL_MD="$TMP_HOME/.claude/skills/best-practices/SKILL.md"
CACHE_DIR="$TMP_HOME/.claude/skills/best-practices/cache"

cleanup() { rm -rf "$TMP_HOME"; }
trap cleanup EXIT

pass=0; fail=0
ok()   { echo "  ✅  $1"; ((pass++)); }
fail() { echo "  ❌  $1"; ((fail++)); }

echo ""
echo "Running install tests (HOME=$TMP_HOME)..."
echo ""

# Run install with fake HOME
HOME="$TMP_HOME" bash "$REPO_DIR/install.sh"

# Test 1: SKILL.md was created
[[ -f "$SKILL_MD" ]] && ok "SKILL.md created" || fail "SKILL.md not found"

# Test 2: No {{TOKEN}} placeholders remain
remaining=$(grep -c '{{' "$SKILL_MD" 2>/dev/null || true)
[[ "$remaining" -eq 0 ]] && ok "All tokens substituted" || fail "Tokens still present: $remaining"

# Test 3: Gist IDs from config.yml appear in SKILL.md
GIST_CODING=$(grep "coding_principles:" "$REPO_DIR/config.yml" | sed 's/.*: *//' | tr -d '[:space:]')
grep -q "$GIST_CODING" "$SKILL_MD" && ok "coding_principles gist ID present" || fail "coding_principles gist ID missing"

GIST_TECH=$(grep "tech_patterns:" "$REPO_DIR/config.yml" | sed 's/.*: *//' | tr -d '[:space:]')
grep -q "$GIST_TECH" "$SKILL_MD" && ok "tech_patterns gist ID present" || fail "tech_patterns gist ID missing"

# Test 4: cache/ directory created
[[ -d "$CACHE_DIR" ]] && ok "cache/ directory created" || fail "cache/ directory not found"

# Test 5: SKILL.md contains expected skill name in frontmatter
grep -q "^name: best-practices" "$SKILL_MD" && ok "frontmatter name correct" || fail "frontmatter name missing/wrong"

echo ""
echo "Results: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]] && exit 0 || exit 1
EOF
chmod +x tests/test_install.sh
```

- [ ] **Step 2: Run tests — expect failure before install.sh exists (Task 3)**

```bash
bash tests/test_install.sh
```

Expected: error because install.sh doesn't exist yet.

- [ ] **Step 3: After completing Task 3, run tests again — expect all pass**

```bash
bash tests/test_install.sh
```

Expected output:
```
Running install tests (HOME=/tmp/...)

✅  SKILL.md created
✅  All tokens substituted
✅  coding_principles gist ID present
✅  tech_patterns gist ID present
✅  cache/ directory created
✅  frontmatter name correct

Results: 6 passed, 0 failed
```

- [ ] **Step 4: Commit**

```bash
git add tests/
git commit -m "test: add install.sh smoke tests"
```

---

### Task 5: Makefile

**Files:**
- Create: `Makefile`

- [ ] **Step 1: Create Makefile**

```makefile
.PHONY: install uninstall update test

install:
	@bash install.sh

uninstall:
	@rm -rf "$(HOME)/.claude/skills/best-practices"
	@echo "✅  best-practices skill removed"

update:
	@git pull --ff-only
	@bash install.sh
	@echo "✅  Updated and reinstalled"

test:
	@bash tests/test_install.sh
```

- [ ] **Step 2: Verify make test passes**

```bash
make test
```

Expected: all 6 tests pass.

- [ ] **Step 3: Commit**

```bash
git add Makefile
git commit -m "feat: add Makefile with install/uninstall/update/test targets"
```

---

### Task 6: README.md

**Files:**
- Create: `README.md`

- [ ] **Step 1: Create README.md**

````markdown
# best-practice-claude

> A Claude Code skill that applies personal engineering best practices to any coding task.

Covers Python, FastAPI, LangGraph, LangChain, AWS Bedrock, Docker, MCP tools, Postgres, S3, Prometheus, Pydantic, and two frontend design systems (Glass Studio, Sharp Dashboard).

Content lives in GitHub Gists — the skill fetches the relevant doc on first use and caches it locally.

---

## Install

### Option 1 — Plugin registry (one command)

```bash
claude plugin install gokulnathan66/best-practice-claude
```

### Option 2 — curl (no clone required)

```bash
bash <(curl -s https://raw.githubusercontent.com/gokulnathan66/best-practice-claude/main/install.sh)
```

### Option 3 — Clone + make

```bash
git clone https://github.com/gokulnathan66/best-practice-claude
cd best-practice-claude
make install
```

---

## Usage

Say things like:

- *"write a FastAPI endpoint following my standards"*
- *"review this code against my best practices"*
- *"set up a LangGraph agent the way I normally do it"*
- *"apply my patterns to this service"*
- *"build this with Glass Studio design system"*
- *"is this code production ready by my standards?"*

---

## Customize with your own gists

1. Fork this repo
2. Edit `config.yml` — replace the three gist IDs with your own
3. `make install`

```yaml
gists:
  coding_principles: <your-gist-id>
  tech_patterns:     <your-gist-id>
  design_systems:    <your-gist-id>
github_user: <your-github-username>
```

---

## Update

```bash
cd best-practice-claude
make update
```

## Uninstall

```bash
cd best-practice-claude
make uninstall
```

---

## What's in the gists?

| Gist | Contents |
|---|---|
| Coding principles | 12 docs: SOLID, clean arch, project structure, code quality, testing, config/logging, API design, DDD, performance, deployment, distributed systems, evolution |
| Tech patterns | FastAPI, LangGraph, LangChain, Langfuse, AWS Bedrock, Docker multi-stage, MCP tools, Postgres, project structure, Prometheus, Pydantic, S3 |
| Design systems | Glass Studio (warm SaaS UI), Sharp Dashboard (dark analytics UI) |

---

## License

MIT
````

- [ ] **Step 2: Commit**

```bash
git add README.md
git commit -m "docs: add README with all 3 install paths and customization guide"
```

---

### Task 7: Pre-publish checklist

**Files:** No code changes — external actions required.

- [ ] **Step 1: Make gists public**

Go to each gist URL and change visibility to **Public**:
- https://gist.github.com/gokulnathan66/af85f17f835c12ff3fc6fffb9c644d29
- https://gist.github.com/gokulnathan66/1759b71583d786451527d5b36a05ddff
- https://gist.github.com/gokulnathan66/713b772cd47b1fcd8fe79bc655535a58

(Edit gist → click the three-dot menu → "Make public")

- [ ] **Step 2: Create the GitHub repo**

```bash
gh repo create gokulnathan66/best-practice-claude \
  --public \
  --description "Claude Code skill — personal engineering best practices, gist-backed" \
  --source . \
  --remote origin
```

- [ ] **Step 3: Push**

```bash
git push -u origin main
```

- [ ] **Step 4: Smoke test the curl install from GitHub**

In a new terminal:

```bash
# Uninstall local version first
make uninstall

# Install via curl from published repo
bash <(curl -s https://raw.githubusercontent.com/gokulnathan66/best-practice-claude/main/install.sh)
```

Expected: success message + SKILL.md present at `~/.claude/skills/best-practices/SKILL.md`.

- [ ] **Step 5: Verify skill is live in Claude Code**

Open a new Claude Code session and type:
> "write a FastAPI endpoint following my standards"

Expected: skill loads, fetches from gist, applies patterns.

---

## Self-Review Checklist

- [x] All spec sections covered: plugin.yml ✓, config.yml ✓, SKILL.md.template ✓, install.sh ✓, Makefile ✓, README.md ✓, all 3 install paths ✓
- [x] No TBD or TODO placeholders
- [x] Token names consistent: `{{GIST_CODING_PRINCIPLES}}`, `{{GIST_TECH_PATTERNS}}`, `{{GIST_DESIGN_SYSTEMS}}`, `{{SKILL_DIR}}`, `{{GITHUB_USER}}` used identically in template and install.sh
- [x] parse_yml function in install.sh matches exact key names in config.yml
- [x] Test file paths match actual install output paths
- [x] Pre-requisite (making gists public) captured in Task 7 before the push step
