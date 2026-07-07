# best-practice-claude

> A Claude Code skill that applies personal engineering best practices to any coding task.

Covers Python, FastAPI, LangGraph, LangChain, AWS Bedrock, Docker, MCP tools, Postgres, S3, Prometheus, Pydantic, and two frontend design systems (Glass Studio, Sharp Dashboard).

Two flavors, both installed by `make install`:

- **`best-practices` (v1)** — content lives in GitHub Gists; the skill fetches the relevant doc directly from the gist on each use, so gist updates take effect immediately.
- **`best-practices-v2`** — content is bundled as files inside the skill (`resources/coding-principles/`, `resources/tech-patterns/`, `resources/design-systems/`). Local Read by default for speed; WebFetch fallback to gists for latest updates when requested.

The curl one-liner installs v1 only. Clone + `make install` installs both.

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
2. Edit `config.yml` — replace the three gist IDs and your GitHub username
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

## What's in the gists / bundled resources?

| Category | Contents |
|---|---|
| Coding principles | 12 docs: SOLID, clean architecture, project structure, code quality, testing, config/logging, API design, DDD, performance, deployment, distributed systems, evolution |
| Tech patterns | FastAPI, LangGraph, LangChain, Langfuse, AWS Bedrock, Docker multi-stage, MCP tools, Postgres, project structure, Prometheus, Pydantic, S3 |
| Design systems | Glass Studio (warm SaaS UI), Sharp Dashboard (dark analytics UI) |

v1 reads these from gists; v2 reads them from `skills/best-practices-v2/resources/` with WebFetch fallback to gists.

---

## License

MIT
