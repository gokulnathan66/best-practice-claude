# best-practice-claude — Design Spec

**Date:** 2026-05-08  
**Author:** gokulnathan66  
**Status:** Approved

---

## Goal

Publish the personal `best-practices` Claude Code skill as an open-source GitHub repository (`best-practice-claude`). The repo ships the skill wrapper only — best-practice documents remain in GitHub Gists. The skill defaults to the author's public gists but is fully configurable so anyone can fork and point it at their own gists.

---

## Repository Structure

```
best-practice-claude/
├── plugin.yml                          # Plugin manifest for registry install
├── config.yml                          # Gist IDs — only file to change when forking
├── skills/
│   └── best-practices/
│       └── SKILL.md.template           # SKILL.md with {{GIST_*}} placeholders
├── install.sh                          # Handles all install modes
├── Makefile                            # make install / uninstall / update
└── README.md                           # All 3 install paths + customization guide
```

---

## Components

### `plugin.yml`

Declares the plugin so it is discoverable by the Claude Code plugin registry.

```yaml
name: best-practice-claude
version: 1.0.0
description: Personal engineering best practices skill for Claude Code
author: gokulnathan66
skills:
  - best-practices
```

### `config.yml`

Single source of truth for gist IDs. Forkers change only this file.

```yaml
gists:
  coding_principles: af85f17f835c12ff3fc6fffb9c644d29   # coding/ folder (01-12)
  tech_patterns:     1759b71583d786451527d5b36a05ddff   # tech pattern docs
  design_systems:    713b772cd47b1fcd8fe79bc655535a58   # Glass Studio, Sharp Dashboard
```

### `skills/best-practices/SKILL.md.template`

The skill instructions with three placeholder tokens:

- `{{GIST_CODING_PRINCIPLES}}` — replaced with `coding_principles` gist ID
- `{{GIST_TECH_PATTERNS}}` — replaced with `tech_patterns` gist ID  
- `{{GIST_DESIGN_SYSTEMS}}` — replaced with `design_systems` gist ID

Content is the current `~/.claude/skills/best-practices/SKILL.md`, promoted to a template.

### `install.sh`

Works in three modes (direct curl, cloned repo, Makefile delegation).

Steps:
1. Locate `config.yml` (script dir or current dir)
2. Parse gist IDs from `config.yml` using `grep`/`sed` (no external deps)
3. Substitute `{{GIST_*}}` tokens into `SKILL.md.template` → write to `~/.claude/skills/best-practices/SKILL.md`
4. Create `~/.claude/skills/best-practices/cache/` directory
5. Print success message with trigger phrases

Supports curl-install by embedding a fallback that fetches `config.yml` and `SKILL.md.template` from the raw GitHub URL if run outside a cloned repo.

### `Makefile`

```makefile
install:
    @bash install.sh

uninstall:
    @rm -rf ~/.claude/skills/best-practices
    @echo "best-practices skill removed"

update:
    @git pull
    @bash install.sh
    @echo "Updated and reinstalled"
```

### `README.md`

Three install paths documented:

**Option 1 — Plugin registry**
```bash
claude plugin install gokulnathan66/best-practice-claude
```

**Option 2 — curl (no clone needed)**
```bash
bash <(curl -s https://raw.githubusercontent.com/gokulnathan66/best-practice-claude/main/install.sh)
```

**Option 3 — Clone + make**
```bash
git clone https://github.com/gokulnathan66/best-practice-claude
cd best-practice-claude
make install
```

**Customizing with your own gists:**
Fork the repo → edit `config.yml` with your gist IDs → `make install`.

---

## Data Flow

```
config.yml (gist IDs)
       │
       ▼
install.sh (sed substitution)
       │
       ▼
SKILL.md.template → ~/.claude/skills/best-practices/SKILL.md
                                          │
                                          ▼
                              cache/ (populated on first skill use)
                                          │
                         ┌────────────────┴────────────────┐
                         ▼                                 ▼
              GitHub Gist raw URLs               Local cache files
              (on cache miss)                    (on cache hit)
```

---

## Out of Scope

- Moving best-practice docs from gists into the repo (can be added later as `docs/`)
- CI/CD automation for pushing Obsidian edits to gists
- Version-pinning gist content (gists are always latest)

---

## Pre-requisites for Publishing

1. Make the 3 gists public on `gokulnathan66` account
2. Create `best-practice-claude` repo on GitHub (public)
3. Push this repo to that remote
