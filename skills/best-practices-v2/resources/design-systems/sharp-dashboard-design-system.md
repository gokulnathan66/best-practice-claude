# Sharp Dashboard — Design System

A production-grade design system for data-dense monitoring and analytics dashboards. Inspired by Langfuse and MLflow — structured, information-first, no decorative softness. This document is implementation-ready — import it into a Claude session and say "implement the Sharp Dashboard design system from this file."

---

## Aesthetic Direction

**Tone:** Professional SaaS data tool — Langfuse, MLflow, Linear, Grafana. Clear visual hierarchy, compact density, purposeful structure.

**What makes it distinct:**
- Visible card borders (`border-gray-200`) — cards clearly separate from background
- `rounded-lg` (8px) cards and `rounded-md` (6px) buttons — sharp edges, not bubbly
- Single accent color (`brand-600` indigo `#4f46e5`) — used for everything, no semantic traffic-light coloring
- Table-first layout: data lives in proper tables with visible headers and row separators
- Filter chips look like tabs, not pill buttons — `rounded-md` with `border-gray-200`
- Score bars use `bg-gray-200` track — always visible regardless of brand color
- KPI numbers are `text-gray-900` — no red/green/amber coloring on values
- Compact padding (`p-4` cards, `px-4 py-2.5` rows) — more information per screen

**Contrast with Glass Studio:**

| Glass Studio | Sharp Dashboard |
|---|---|
| `rounded-2xl` cards (16px) | `rounded-lg` cards (8px) |
| `border-gray-100` (nearly invisible) | `border-gray-200` (clearly visible) |
| Soft lift hover animations | Simple color transitions only |
| `rounded-full` filter chips | `rounded-md` filter chips |
| Semantic colors on metrics | Single brand color for all UI chrome |
| `text-3xl font-extrabold` page titles | `text-2xl font-bold` page titles |
| Generous `p-8` page padding | Compact `p-6` page padding |

**Avoid:**
- `rounded-2xl` or larger on interactive elements
- `border-gray-100` on cards (invisible on white)
- Green/red/amber on scores or counters (use brand-600 only)
- `rounded-full` on filter/tab controls
- `divide-gray-50` between table rows (invisible)
- `shadow-card` as the only card indicator (must pair with visible border)
- Semantic traffic-light coloring (`text-emerald-600`, `text-red-600`) on data values

---

## Tech Stack

- Next.js 14 App Router + TypeScript
- Tailwind CSS v3 with `darkMode: "class"`
- SWR for data fetching with polling (`refreshInterval`)
- Google Fonts (Plus Jakarta Sans + JetBrains Mono)

---

## Tailwind Config

```ts
// tailwind.config.ts
import type { Config } from "tailwindcss";

const config: Config = {
  content: [
    "./src/pages/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/components/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/app/**/*.{js,ts,jsx,tsx,mdx}",
  ],
  darkMode: "class",
  theme: {
    extend: {
      colors: {
        brand: {
          50:  "#eef2ff",
          100: "#e0e7ff",
          200: "#c7d2fe",
          400: "#818cf8",
          500: "#6366f1",
          600: "#4f46e5",   // sole accent color
          700: "#4338ca",
          800: "#3730a3",
          900: "#312e81",
        },
        surface: "#fafaf8",   // warm off-white page background
      },
      fontFamily: {
        sans: ["Plus Jakarta Sans", "ui-sans-serif", "system-ui", "sans-serif"],
        mono: ["JetBrains Mono", "ui-monospace", "monospace"],
      },
      animation: {
        "fade-in": "fadeIn .18s ease-out",
      },
      keyframes: {
        fadeIn: { from: { opacity: "0" }, to: { opacity: "1" } },
      },
    },
  },
  plugins: [],
};

export default config;
```

---

## Global CSS

```css
@import url('https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:ital,wght@0,400;0,500;0,600;0,700;0,800;1,400&family=JetBrains+Mono:wght@400;500&display=swap');

@tailwind base;
@tailwind components;
@tailwind utilities;

@layer base {
  html {
    font-family: "Plus Jakarta Sans", ui-sans-serif, system-ui, sans-serif;
    -webkit-font-smoothing: antialiased;
    -moz-osx-font-smoothing: grayscale;
  }
  * { box-sizing: border-box; }
  body { @apply bg-surface dark:bg-gray-950 text-gray-900 dark:text-gray-100; }
}

@layer components {

  /* ── Inputs ───────────────────────────────────────────────── */
  .input {
    @apply w-full rounded-md border border-gray-300 bg-white px-3 py-2 text-sm text-gray-900
           placeholder:text-gray-400 transition-colors outline-none
           focus:border-brand-500 focus:ring-2 focus:ring-brand-500/10
           dark:bg-gray-800 dark:border-gray-600 dark:text-gray-100 dark:placeholder:text-gray-500
           dark:focus:border-brand-400;
  }

  /* ── Buttons ──────────────────────────────────────────────── */
  .btn-primary {
    @apply inline-flex items-center justify-center gap-2 rounded-md bg-gray-900 px-4 py-2
           text-sm font-semibold text-white transition-colors
           hover:bg-gray-700
           active:scale-[.98]
           disabled:opacity-40 disabled:cursor-not-allowed
           dark:bg-brand-600 dark:hover:bg-brand-500;
  }
  .btn-secondary {
    @apply inline-flex items-center justify-center gap-2 rounded-md border border-gray-200 bg-white
           px-4 py-2 text-sm font-medium text-gray-700 transition-colors
           hover:bg-gray-50 hover:border-gray-300
           active:scale-[.98] disabled:opacity-40
           dark:bg-gray-800 dark:border-gray-600 dark:text-gray-200 dark:hover:bg-gray-700;
  }
  .btn-ghost {
    @apply inline-flex items-center justify-center gap-2 rounded-md px-3 py-1.5
           text-sm font-medium text-gray-500 transition-colors
           hover:bg-gray-100 hover:text-gray-900 active:scale-[.98]
           dark:text-gray-400 dark:hover:bg-gray-800 dark:hover:text-gray-100;
  }

  /* ── Cards ────────────────────────────────────────────────── */
  .card {
    @apply rounded-lg border border-gray-200 bg-white
           dark:bg-gray-900 dark:border-gray-700;
  }

  /* ── Page typography ──────────────────────────────────────── */
  .page-eyebrow {
    @apply text-[11px] font-semibold text-brand-600 dark:text-brand-400
           tracking-widest uppercase mb-1.5;
  }
  .page-title {
    @apply text-2xl font-bold tracking-tight text-gray-900 dark:text-gray-100 leading-tight;
  }
  .page-subtitle {
    @apply mt-1 text-sm text-gray-500 dark:text-gray-400;
  }
  .page-header { @apply mb-6; }

  /* ── Form labels ──────────────────────────────────────────── */
  .label {
    @apply block text-xs font-semibold text-gray-600 dark:text-gray-400
           mb-1.5 uppercase tracking-wide;
  }

  /* ── Feedback boxes ───────────────────────────────────────── */
  .error-box {
    @apply rounded-md border border-red-200 bg-red-50 px-3 py-2.5 text-sm text-red-700
           dark:bg-red-950/50 dark:border-red-800 dark:text-red-400;
  }
  .success-box {
    @apply rounded-md border border-green-200 bg-green-50 px-3 py-2.5 text-sm text-green-700
           dark:bg-emerald-950/50 dark:border-emerald-800 dark:text-emerald-400;
  }

  /* ── Table primitives ─────────────────────────────────────── */
  .table-header {
    @apply grid px-4 py-2 bg-gray-50 dark:bg-gray-800/60
           border-b border-gray-200 dark:border-gray-700
           text-[10px] font-semibold uppercase tracking-wider
           text-gray-500 dark:text-gray-400;
  }
  .table-row {
    @apply grid px-4 py-2.5 text-sm items-center
           border-b border-gray-100 dark:border-gray-800 last:border-0
           hover:bg-gray-50 dark:hover:bg-gray-800/40 transition-colors;
  }

  /* ── Badges ───────────────────────────────────────────────── */
  .badge {
    @apply inline-flex items-center gap-1 px-2 py-0.5 rounded text-[10px] font-semibold
           border border-gray-200 dark:border-gray-700
           bg-gray-100 dark:bg-gray-800
           text-gray-600 dark:text-gray-400;
  }
  .badge-brand {
    @apply inline-flex items-center gap-1 px-2 py-0.5 rounded text-[10px] font-semibold
           border border-brand-200 dark:border-brand-800
           bg-brand-50 dark:bg-brand-900/30
           text-brand-700 dark:text-brand-400;
  }
}

/* Slim scrollbar */
::-webkit-scrollbar { width: 5px; height: 5px; }
::-webkit-scrollbar-track { background: transparent; }
::-webkit-scrollbar-thumb { @apply bg-gray-200 dark:bg-gray-700 rounded-full; }
::-webkit-scrollbar-thumb:hover { @apply bg-gray-300 dark:bg-gray-600; }
```

---

## Component Patterns

### Sidebar / NavBar

```
Dimensions:    w-56 fixed left sidebar
Background:    bg-white dark:bg-gray-900
Border:        border-r border-gray-200 dark:border-gray-700   ← must be gray-200, not gray-100
Logo mark:     w-7 h-7 rounded-md bg-gray-900 dark:bg-brand-600

Nav items (inactive):
  px-2.5 py-1.5 rounded-md text-sm font-normal text-gray-600
  hover:bg-gray-100 hover:text-gray-900
  dark:text-gray-400 dark:hover:bg-gray-800

Nav items (active):
  bg-gray-900 dark:bg-brand-600 text-white font-medium rounded-md
  (NO shadow — contrast alone carries the active state)

Section label:
  text-[10px] font-semibold text-gray-400 uppercase tracking-widest px-2 mb-1.5

Theme toggle:
  px-2.5 py-1.5 rounded-md text-xs text-gray-500
  hover:bg-gray-100 hover:text-gray-900

Footer user row:
  px-4 py-3 border-t border-gray-200
  Avatar: w-6 h-6 rounded-full bg-gradient-to-br from-brand-500 to-purple-500
  Name: text-xs text-gray-600

Header borders:    border-b border-gray-200 dark:border-gray-700  ← gray-200, not gray-100
Footer borders:    border-t border-gray-200 dark:border-gray-700
```

### App Shell (Next.js)

```tsx
// layout.tsx
const themeScript = `
try {
  const t = localStorage.getItem('theme') ?? (window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light');
  if (t === 'dark') document.documentElement.classList.add('dark');
} catch(e) {}
`;

export default function RootLayout({ children }) {
  return (
    <html lang="en">
      <head>
        {/* Inline script prevents FOUC — must be in <head>, before body */}
        <script dangerouslySetInnerHTML={{ __html: themeScript }} />
      </head>
      <body className="bg-surface dark:bg-gray-950 text-gray-900 dark:text-gray-100">
        <ThemeProvider>
          <div className="flex h-screen bg-surface dark:bg-gray-950">
            <NavSidebar />
            <main className="flex-1 overflow-y-auto">
              <div className="p-6 max-w-6xl">
                {children}
              </div>
            </main>
          </div>
        </ThemeProvider>
      </body>
    </html>
  );
}
```

### Page Header

```tsx
<div className="page-header">
  <p className="page-eyebrow">Section Label</p>
  <h1 className="page-title">Page Title</h1>
  <p className="page-subtitle">One-sentence description of what this page shows.</p>
</div>
```

### KPI Cards

```tsx
// KPI numbers are always text-gray-900 — no conditional coloring
function KpiCard({ label, value, sub }) {
  return (
    <div className="card p-4">
      <p className="text-[10px] font-semibold text-gray-400 uppercase tracking-wider mb-1.5">
        {label}
      </p>
      <p className="text-2xl font-bold tracking-tight text-gray-900 dark:text-gray-100 tabular-nums">
        {value}
      </p>
      {sub && <p className="text-[11px] text-gray-400 mt-0.5">{sub}</p>}
    </div>
  );
}

// Layout: grid grid-cols-N gap-3
// Do NOT use: text-emerald-600, text-red-600, text-amber-600 on value
```

### Data Tables

```tsx
// Card wrapper
<div className="card overflow-hidden">

  {/* Toolbar row — filter chips + live indicator */}
  <div className="flex items-center justify-between px-4 py-3
                  border-b border-gray-200 dark:border-gray-700
                  bg-gray-50/50 dark:bg-gray-800/30">
    <FilterChips ... />
    <div className="flex items-center gap-1 text-[10px] font-medium text-brand-600">
      <span className="w-1.5 h-1.5 rounded-full bg-brand-600 animate-pulse" />
      Live
    </div>
  </div>

  {/* Column headers */}
  <div className="grid grid-cols-N table-header">
    <span>Column A</span>
    <span>Column B</span>
  </div>

  {/* Rows — use .table-row class */}
  {items.map(item => (
    <div key={item.id} className="grid grid-cols-N table-row">
      <CopyId id={item.id} />
      <ScoreBar value={item.score} />
      <span className="badge-brand">Status</span>
    </div>
  ))}

  {items.length === 0 && (
    <p className="text-gray-400 text-sm px-4 py-6">No data yet.</p>
  )}
</div>

// Key rules:
// - table-header has bg-gray-50 + border-gray-200 (not bg-gray-50/40 + border-gray-100)
// - table-row has border-b border-gray-100 per row (not divide-gray-50 on wrapper)
// - toolbar row has bg-gray-50/50 to give the filter area visual weight
```

### Filter Chips (Tab Bar)

```tsx
// FilterChips<T extends string> — generic, type-safe
function FilterChips<T extends string>({ chips, active, onChange }) {
  return (
    <div className="flex items-center gap-2 flex-wrap">
      {chips.map((chip) => {
        const isActive = chip.value === active;
        return (
          <button
            key={chip.value}
            onClick={() => onChange(chip.value)}
            className={`inline-flex items-center gap-1.5 px-3 py-1 rounded-md text-xs
                        font-medium border transition-colors ${
              isActive
                ? 'bg-brand-600 text-white border-brand-600'
                : 'bg-white dark:bg-gray-900 text-gray-600 dark:text-gray-400 border-gray-200 dark:border-gray-700 hover:bg-gray-50 dark:hover:bg-gray-800 hover:text-gray-900 dark:hover:text-gray-200'
            }`}
          >
            {chip.label}
            {chip.count !== undefined && (
              <span className={`px-1.5 py-px rounded text-[10px] font-semibold leading-none ${
                isActive
                  ? 'bg-white/20 text-white'
                  : 'bg-gray-100 dark:bg-gray-800 text-gray-500 dark:text-gray-400'
              }`}>
                {chip.count}
              </span>
            )}
          </button>
        );
      })}
    </div>
  );
}

// Key rules:
// - rounded-md (NOT rounded-full) — tab-like, not pill
// - active state: bg-brand-600 only — no shadow, no translate
// - count badge: rounded (4px), not rounded-full
```

### Score Bar

```tsx
// Single brand-colored progress bar with monospace value
function ScoreBar({ value, width = 'w-16' }) {
  return (
    <div className="flex items-center gap-2">
      {/* Track is always bg-gray-200 — visible without needing brand color */}
      <div className={`${width} bg-gray-200 dark:bg-gray-700 rounded-sm h-1 flex-shrink-0`}>
        <div
          className="bg-brand-600 dark:bg-brand-500 h-1 rounded-sm transition-all duration-300"
          style={{ width: `${Math.min(100, Math.max(0, value * 100))}%` }}
        />
      </div>
      <span className="font-mono text-xs text-gray-700 dark:text-gray-300 tabular-nums">
        {value.toFixed(2)}
      </span>
    </div>
  );
}

// Key rules:
// - Track: bg-gray-200 (NOT bg-brand-100 — too light to see)
// - Fill: bg-brand-600 only — no conditional color based on value
// - h-1 height (4px) — thinner than a typical progress bar
// - rounded-sm — not rounded-full
```

### Copy-on-Click ID

```tsx
// Click to copy, ✓ confirmation fades after 1.5s
function CopyId({ id, display }) {
  const [copied, setCopied] = useState(false);
  const handleCopy = () => {
    navigator.clipboard.writeText(id).catch(() => {});
    setCopied(true);
    setTimeout(() => setCopied(false), 1500);
  };
  return (
    <button
      onClick={handleCopy}
      className="group flex items-center gap-1.5 font-mono text-xs
                 text-brand-600 dark:text-brand-400
                 hover:text-brand-700 dark:hover:text-brand-300 transition-colors"
    >
      <span className="truncate">{display ?? (id.slice(0, 16) + '…')}</span>
      <span className={`text-[10px] transition-opacity ${
        copied ? 'opacity-100' : 'opacity-0 group-hover:opacity-100'
      }`}>
        {copied ? '✓' : '⎘'}
      </span>
    </button>
  );
}
```

### Card Section Header

```tsx
// Used at the top of card panels (tables, queues)
<div className="flex items-center justify-between px-4 py-3
                border-b border-gray-200 dark:border-gray-700">
  <div className="flex items-center gap-2">
    <h2 className="font-semibold text-gray-900 dark:text-gray-100 text-sm">
      Section Title
    </h2>
    {/* Optional live indicator */}
    <span className="flex items-center gap-1 text-[10px] font-medium text-brand-600 dark:text-brand-400">
      <span className="w-1.5 h-1.5 rounded-full bg-brand-600 animate-pulse" />
      Live
    </span>
  </div>
  {/* Optional count badge */}
  <span className="badge">{count}</span>
  {/* Or brand badge for pending/flagged counts */}
  <span className="badge-brand">{count}</span>
</div>

// Key rules:
// - border-gray-200 (NOT border-gray-100)
// - font-semibold (NOT font-bold font-extrabold)
// - Count badge uses .badge or .badge-brand, NOT rounded-full pills
```

### Inline Progress Bars (Charts)

```tsx
// For horizontal bar charts in cards (sentiment, topics)
{items.map(([label, count]) => (
  <div key={label} className="flex items-center gap-3">
    <div className="w-16 text-xs text-gray-500 truncate">{label}</div>
    <div className="flex-1 bg-gray-200 dark:bg-gray-700 rounded-sm h-1">
      <div
        className="bg-brand-600 dark:bg-brand-500 h-1 rounded-sm"
        style={{ width: `${(count / maxCount) * 100}%` }}
      />
    </div>
    <div className="text-xs text-gray-400 w-5 text-right font-mono tabular-nums">
      {count}
    </div>
  </div>
))}

// Key: track is bg-gray-200, not bg-brand-100. Always visible.
```

### Dark/Light Theme Toggle (No FOUC)

```tsx
// ThemeProvider.tsx — 'use client'
const Ctx = createContext({ theme: 'light', toggle: () => {} });

export function ThemeProvider({ children }) {
  const [theme, setTheme] = useState('light');

  useEffect(() => {
    const stored = localStorage.getItem('theme');
    const resolved = stored ?? (window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light');
    setTheme(resolved);
    document.documentElement.classList.toggle('dark', resolved === 'dark');
  }, []);

  const toggle = () => {
    const next = theme === 'dark' ? 'light' : 'dark';
    setTheme(next);
    localStorage.setItem('theme', next);
    document.documentElement.classList.toggle('dark', next === 'dark');
  };

  return <Ctx.Provider value={{ theme, toggle }}>{children}</Ctx.Provider>;
}

export function useTheme() { return useContext(Ctx); }

// FOUC prevention: inline <script> in <head> (see App Shell above)
// The script reads localStorage before React hydrates, sets .dark immediately
```

### Chat Interface Layout (Two-Panel)

```
Left panel — session list:
  w-60 border-r border-gray-200 dark:border-gray-700
  bg-white dark:bg-gray-900

  Header: px-4 py-3 border-b border-gray-200
    Label: text-[10px] font-semibold text-gray-400 uppercase tracking-widest
    Count: text-xs text-gray-500 mt-0.5

  Session items (inactive):
    px-2.5 py-2 rounded-md text-xs text-gray-600
    hover:bg-gray-100 hover:text-gray-900
    ID:     font-mono truncate
    Meta:   text-[10px] opacity-60 mt-0.5

  Session items (active):
    bg-gray-900 dark:bg-brand-600 text-white rounded-md font-medium

Right panel — chat thread:
  flex-1 bg-gray-50 dark:bg-gray-950

  Header: px-5 py-3 border-b border-gray-200 bg-white dark:bg-gray-900
    Session ID: font-mono text-xs text-gray-600
    Action btn: rounded-md border border-gray-200 text-gray-600 — neutral, not red

  Messages:
    User:  bg-gray-900 text-white rounded-lg px-4 py-2.5 (right-aligned)
    Agent: bg-white border border-gray-200 rounded-lg px-4 py-3 (left-aligned)
    Route label: text-[10px] font-semibold text-brand-600 uppercase tracking-wider
    Meta:        text-[10px] text-gray-400 (latency, tokens)

  Source docs (collapsed by default):
    Toggle: text-[11px] text-brand-600 font-medium flex items-center gap-1
    Doc card: bg-gray-50 border border-gray-200 rounded-md px-3 py-2 text-[11px]
              Score: font-mono text-gray-500 (NOT text-emerald-600)
```

---

## Dark Mode Notes

Dark mode uses `darkMode: "class"` — `.dark` class on `<html>`.

Critical dark token swaps:

```
body background:  dark:bg-gray-950
sidebar:          dark:bg-gray-900  dark:border-gray-700
card:             dark:bg-gray-900  dark:border-gray-700
input:            dark:bg-gray-800  dark:border-gray-600
btn-primary:      dark:bg-brand-600  dark:hover:bg-brand-500
nav active:       dark:bg-brand-600  (indigo pill — brand, not gray-900)
table header:     dark:bg-gray-800/60  dark:border-gray-700
table row:        dark:border-gray-800  dark:hover:bg-gray-800/40
toolbar row:      dark:bg-gray-800/30  dark:border-gray-700
badge:            dark:bg-gray-800  dark:border-gray-700  dark:text-gray-400
badge-brand:      dark:bg-brand-900/30  dark:border-brand-800  dark:text-brand-400
score bar track:  dark:bg-gray-700
```

---

## Quick Reference — Spacing

| Context | Value |
|---|---|
| Page content padding | `p-6` |
| Card padding (KPI, info) | `p-4` |
| Card section header | `px-4 py-3` |
| Table header row | `px-4 py-2` |
| Table data row | `px-4 py-2.5` |
| Sidebar nav item | `px-2.5 py-1.5` |
| Sections spacing | `space-y-6` |
| KPI grid gap | `gap-3` |
| Toolbar row gap | `gap-2` |

---

## Quick Reference — Border Rules

| Element | Light | Dark |
|---|---|---|
| Card outer | `border-gray-200` | `dark:border-gray-700` |
| Card section divider | `border-gray-200` | `dark:border-gray-700` |
| Table header bottom | `border-gray-200` | `dark:border-gray-700` |
| Table row bottom | `border-gray-100` | `dark:border-gray-800` |
| Sidebar right | `border-gray-200` | `dark:border-gray-700` |
| Sidebar header/footer | `border-gray-200` | `dark:border-gray-700` |
| Input | `border-gray-300` | `dark:border-gray-600` |
| Badge | `border-gray-200` | `dark:border-gray-700` |
| Badge brand | `border-brand-200` | `dark:border-brand-800` |

**Rule:** All structural borders are `gray-200` (never `gray-100`). `gray-100` is invisible on white and should not be used as a border.

---

## Quick Reference — Radius Rules

| Element | Radius |
|---|---|
| Cards | `rounded-lg` (8px) |
| Buttons (all) | `rounded-md` (6px) |
| Inputs | `rounded-md` (6px) |
| Filter chips | `rounded-md` (6px) — tabs, not pills |
| Badges | `rounded` (4px) |
| Count spans inside chips/badges | `rounded` (4px) |
| Score bar track + fill | `rounded-sm` (2px) |
| Logo mark | `rounded-md` (6px) |
| User avatar | `rounded-full` |
| Chat bubbles | `rounded-lg` |

**Rule:** Nothing interactive uses `rounded-xl` or larger. That radius is reserved for avatars and decorative elements only.

---

## Single-Color Design Principle

All UI chrome (badges, chips, bars, indicators, active states) uses one color: **`brand-600` (`#4f46e5` indigo)**.

No semantic mapping:
- Score 0.95 and score 0.12 both render with `bg-brand-600` fill
- HITL Flagged and Re-retrieved both use `.badge-brand`
- 0 pending and 10 pending HITL items show the same `text-gray-900` number
- Pass/Fail both use monochrome badges (`.badge-brand` for Pass, `.badge` for Fail)

This keeps the interface neutral and avoids training the eye to read color as meaning. Users read the numbers, not the color signals.

---

## SWR Data Fetching Pattern

```tsx
const fetcher = (url: string) => fetch(url).then((r) => r.json());

// Polling — overview and evals: 30s
const { data: evals = [] } = useSWR<EvalRecord[]>('/api/evaluations', fetcher, {
  refreshInterval: 30000,
});

// Polling — HITL queue: 15s (needs to feel real-time)
const { data: pending = [], mutate } = useSWR<HitlItem[]>('/api/hitl?status=pending', fetcher, {
  refreshInterval: 15000,
});

// After a mutation (respond to HITL item), call mutate() to revalidate immediately
await respondHitl(queueId, response);
mutate();
```

---

## Implementation Checklist for a New Claude Session

Apply in this order:

1. Install `Plus Jakarta Sans` + `JetBrains Mono` via Google Fonts in global CSS
2. Copy Tailwind config extensions (colors only — brand palette + surface token)
3. Replace global CSS component classes with Sharp Dashboard versions (`.card`, `.btn-primary`, `.btn-secondary`, `.input`, `.label`, `.table-header`, `.table-row`, `.badge`, `.badge-brand`)
4. Create `ThemeProvider.tsx` with localStorage persistence + `useTheme` hook
5. Add FOUC-prevention inline `<script>` in `<head>` before `<body>`
6. Convert any top nav to a left sidebar (`w-56 border-r border-gray-200`)
7. Update sidebar: `border-gray-200` (not gray-100), `rounded-md` nav items (not rounded-xl), compact `py-1.5` rows
8. Update all card borders: `border-gray-200 rounded-lg` (not `border-gray-100 rounded-2xl`)
9. Update all button/input radius: `rounded-md` everywhere
10. Create `ScoreBar.tsx` with `bg-gray-200` track (not `bg-brand-100`)
11. Create `FilterChips.tsx` with `rounded-md` chips (not `rounded-full`)
12. Create `CopyId.tsx` with clipboard + ✓ feedback
13. Build table sections with `.table-header` + `.table-row` + `bg-gray-50/50` toolbar row
14. Set KPI card values to `text-gray-900` — remove all `text-emerald-600`, `text-red-600`, `text-amber-600` from metric values
15. Replace `divide-gray-50` row separators with `border-b border-gray-100` per row
16. Set page padding to `p-6` and section spacing to `space-y-6`
