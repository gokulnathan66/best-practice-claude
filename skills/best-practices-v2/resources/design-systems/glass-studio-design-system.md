# Glass Studio — Design System

A refined, production-grade frontend design system for internal tooling and AI-powered SaaS applications. This document is implementation-ready — import it into a Claude session and say "implement the Glass Studio design system from this file."

---

## Aesthetic Direction

**Tone:** Premium SaaS — warm, light, editorial. Figma meets Notion. Confident but not loud.

**What makes it distinct:**
- Warm off-white background (`#fafaf8`) — not cold `slate-50`, not pure white
- Light sidebar with **dark pill** active states — inverted from the typical dark sidebar
- `Plus Jakarta Sans` — geometric, modern, slightly characterful display font
- `rounded-2xl` (16px) cards with soft lift shadows on hover
- Indigo `#4f46e5` brand — not the overused `#2563eb` blue
- Diagram/card thumbnails use pastel gradient fills (blue, purple, green, orange, pink, cyan)
- Generous page titles: `text-3xl font-extrabold tracking-tight` with an eyebrow label above

**Avoid:**
- Cold gray everywhere (`slate-*` palette)
- Dark sidebar with white active state
- Inter / Roboto / Arial
- Generic blue brand (`#2563eb`, `#3b82f6`)
- Flat white backgrounds with no warmth

---

## Tech Stack

- React + TypeScript
- Tailwind CSS v3 with `darkMode: "class"`
- Lucide React icons
- Google Fonts (Plus Jakarta Sans + JetBrains Mono)

---

## Tailwind Config

```js
// tailwind.config.js
export default {
  content: ["./index.html", "./src/**/*.{js,ts,jsx,tsx}"],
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
          600: "#4f46e5",   // primary brand
          700: "#4338ca",
          800: "#3730a3",
          900: "#312e81",
        },
        surface: "#fafaf8",   // warm off-white page background
        sidebar: {
          bg:          "#ffffff",    // light sidebar
          hover:       "#f5f5f3",
          active:      "#111827",    // dark pill for active nav items
          border:      "#f0f0ee",
          text:        "#6b7280",
          active_text: "#ffffff",
        },
      },
      boxShadow: {
        card:         "0 1px 4px 0 rgb(0 0 0 / .05), 0 1px 2px -1px rgb(0 0 0 / .04)",
        "card-md":    "0 4px 16px -2px rgb(0 0 0 / .07), 0 2px 6px -2px rgb(0 0 0 / .05)",
        "card-hover": "0 12px 36px -8px rgb(0 0 0 / .14), 0 4px 10px -4px rgb(0 0 0 / .07)",
        "nav-active": "0 1px 3px 0 rgb(0 0 0 / .25), inset 0 1px 0 rgb(255 255 255 / .1)",
      },
      fontFamily: {
        sans:    ["Plus Jakarta Sans", "DM Sans", "ui-sans-serif", "system-ui", "sans-serif"],
        display: ["Plus Jakarta Sans", "ui-sans-serif", "system-ui", "sans-serif"],
        mono:    ["JetBrains Mono", "ui-monospace", "monospace"],
      },
      borderRadius: {
        "2xl": "16px",
        "3xl": "24px",
      },
      animation: {
        "fade-in":  "fadeIn .18s ease-out",
        "slide-up": "slideUp .22s ease-out",
        "lift-in":  "liftIn .2s ease-out",
      },
      keyframes: {
        fadeIn:  { from: { opacity: "0" }, to: { opacity: "1" } },
        slideUp: { from: { opacity: "0", transform: "translateY(8px)" }, to: { opacity: "1", transform: "translateY(0)" } },
        liftIn:  { from: { opacity: "0", transform: "translateY(4px) scale(.99)" }, to: { opacity: "1", transform: "translateY(0) scale(1)" } },
      },
    },
  },
  plugins: [],
};
```

---

## Global CSS (`src/index.css`)

```css
@import url('https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:ital,wght@0,400;0,500;0,600;0,700;0,800;1,400&family=DM+Sans:wght@400;500&family=JetBrains+Mono:wght@400;500&display=swap');

@tailwind base;
@tailwind components;
@tailwind utilities;

@layer base {
  html {
    font-family: "Plus Jakarta Sans", "DM Sans", ui-sans-serif, system-ui, sans-serif;
    -webkit-font-smoothing: antialiased;
    -moz-osx-font-smoothing: grayscale;
  }
  * { box-sizing: border-box; }
  body { @apply bg-surface text-gray-900; }
}

@layer components {
  /* ── Inputs ──────────────────────────────────────────────────────────── */
  .input {
    @apply w-full rounded-xl border border-gray-100 bg-gray-50 px-4 py-3 text-sm text-gray-900
           placeholder:text-gray-400 transition-all outline-none
           focus:border-brand-500 focus:bg-white focus:ring-2 focus:ring-brand-500/15;
  }

  /* ── Buttons ─────────────────────────────────────────────────────────── */
  .btn-primary {
    @apply inline-flex items-center justify-center gap-2 rounded-xl bg-gray-900 px-5 py-2.5
           text-sm font-semibold text-white shadow-nav-active transition-all
           hover:bg-gray-800 hover:-translate-y-px hover:shadow-card-md
           active:translate-y-0 active:scale-[.98]
           disabled:opacity-40 disabled:cursor-not-allowed disabled:transform-none;
  }
  .btn-secondary {
    @apply inline-flex items-center justify-center gap-2 rounded-xl border border-gray-200 bg-white
           px-5 py-2.5 text-sm font-medium text-gray-700 shadow-card transition-all
           hover:bg-gray-50 hover:border-gray-300 hover:-translate-y-px
           active:translate-y-0 active:scale-[.98] disabled:opacity-40;
  }
  .btn-ghost {
    @apply inline-flex items-center justify-center gap-2 rounded-xl px-3 py-2
           text-sm font-medium text-gray-500 transition-all
           hover:bg-gray-100 hover:text-gray-900 active:scale-[.98];
  }

  /* ── Cards ───────────────────────────────────────────────────────────── */
  .card {
    @apply rounded-2xl border border-gray-100 bg-white shadow-card;
  }

  /* ── Page typography ─────────────────────────────────────────────────── */
  .page-eyebrow {
    @apply text-xs font-semibold text-brand-600 tracking-widest uppercase mb-2;
  }
  .page-title {
    @apply text-3xl font-extrabold tracking-tight text-gray-900 leading-tight;
  }
  .page-subtitle {
    @apply mt-1.5 text-sm text-gray-500 leading-relaxed;
  }
  .page-header { @apply mb-8; }

  /* ── Form labels ─────────────────────────────────────────────────────── */
  .label {
    @apply block text-sm font-semibold text-gray-700 mb-2;
  }

  /* ── Feedback boxes ──────────────────────────────────────────────────── */
  .error-box {
    @apply rounded-xl border border-red-100 bg-red-50 px-4 py-3 text-sm text-red-700;
  }
  .success-box {
    @apply rounded-xl border border-green-100 bg-green-50 px-4 py-3 text-sm text-green-700;
  }
}

/* Slim scrollbar */
::-webkit-scrollbar { width: 5px; height: 5px; }
::-webkit-scrollbar-track { background: transparent; }
::-webkit-scrollbar-thumb { @apply bg-gray-200 rounded-full; }
::-webkit-scrollbar-thumb:hover { @apply bg-gray-300; }
```

---

## Component Patterns

### Sidebar / NavBar

```
Dimensions:    w-56 expanded / w-[60px] collapsed
Background:    bg-white (light) / dark:bg-gray-900
Border:        border-r border-gray-100 dark:border-gray-800
Logo mark:     w-8 h-8 rounded-xl bg-gray-900 (dark pill with white icon)

Nav items (inactive):
  flex items-center gap-3 px-3 py-2.5 rounded-xl
  text-sm font-medium text-gray-500
  hover:bg-gray-50 hover:text-gray-900

Nav items (active):
  bg-gray-900 text-white rounded-xl shadow-nav-active
  (dark pill — the defining visual of this design)

User row (footer):
  Avatar: w-7 h-7 rounded-full bg-gradient-to-br from-brand-500 to-purple-500
  Username: text-xs font-medium text-gray-700
  Logout: hidden, appears on group-hover

Active job badge (on nav item):
  bg-brand-100 text-brand-700 px-2 py-0.5 rounded-full text-[10px] font-semibold
```

### Page Layout

```
Wrapper:     flex-1 overflow-y-auto p-6 md:p-10
Inner max:   max-w-3xl mx-auto (forms) / max-w-5xl mx-auto (grids)
Spacing:     space-y-6 between sections

Page header structure:
  <p class="page-eyebrow">Section Name</p>
  <div class="flex items-center gap-2.5 mb-1.5">
    <Icon size={22} class="text-brand-600" />
    <h1 class="page-title">Page Title</h1>
  </div>
  <p class="page-subtitle">Description text here.</p>
```

### Cards

```
Base:         rounded-2xl border border-gray-100 bg-white shadow-card
Hover lift:   hover:shadow-card-hover hover:-translate-y-1 transition-all duration-200
Dark mode:    dark:bg-gray-900 dark:border-gray-800
Padding:      p-6 (forms) / p-4 (list items) / p-5 (panels)
Inner border: border-b border-gray-100 dark:border-gray-800 (for panel headers)
```

### Diagram / Content Cards (grid items)

```
Structure:
  <div class="group bg-white rounded-2xl border border-gray-100 shadow-card
              hover:shadow-card-hover hover:-translate-y-1 transition-all duration-200
              overflow-hidden flex flex-col">

    {/* Thumbnail — pastel gradient */}
    <div class="h-[108px] flex items-center justify-center relative"
         style="background: linear-gradient(135deg, {from}, {to})">
      {/* SVG diagram illustration, opacity 25% */}
      <div class="absolute bottom-2 right-3 text-[10px] text-gray-500">2h ago</div>
    </div>

    {/* Body */}
    <div class="flex-1 flex flex-col px-4 py-3 gap-3">
      <h3 class="font-bold text-sm text-gray-900 tracking-tight">{name}</h3>
      <div class="flex gap-2 flex-wrap mt-auto">
        {/* Primary action */}
        <button class="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg
                       bg-gray-900 text-white text-xs font-semibold hover:bg-gray-700">
          View
        </button>
        {/* Secondary actions */}
        <button class="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg
                       border border-gray-200 bg-white text-gray-700 text-xs font-medium
                       hover:bg-gray-50 hover:border-gray-300">
          Editor
        </button>
      </div>
    </div>
  </div>

Thumbnail gradient palette (cycle by name.charCodeAt(0) % 6):
  0: from #eff6ff to #dbeafe, node #3b82f6, edge #93c5fd  (blue)
  1: from #faf5ff to #ede9fe, node #8b5cf6, edge #c4b5fd  (purple)
  2: from #f0fdf4 to #dcfce7, node #16a34a, edge #86efac  (green)
  3: from #fff7ed to #fed7aa, node #ea580c, edge #fdba74  (orange)
  4: from #fdf2f8 to #fce7f3, node #db2777, edge #f9a8d4  (pink)
  5: from #ecfeff to #cffafe, node #0891b2, edge #67e8f9  (cyan)
```

### Forms

```
Input fields:
  bg-gray-50 border border-gray-100 rounded-xl px-4 py-3 text-sm
  focus: bg-white border-brand-500 ring-2 ring-brand-500/15

Textarea: same as input + resize-y

Checkbox:
  h-4 w-4 rounded-md border-gray-300 text-brand-600 focus:ring-brand-500

Toggle (mode selector):
  Wrapper:  flex gap-1.5 p-1.5 bg-gray-100 rounded-xl w-fit
  Active:   bg-white text-gray-900 rounded-lg shadow-card px-4 py-2 text-xs font-semibold
  Inactive: text-gray-500 hover:text-gray-700 px-4 py-2 text-xs font-semibold
```

### Status Badges

```
Pattern: inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-semibold border

PENDING:             bg-amber-50  text-amber-700  border-amber-100
RUNNING:             bg-brand-50  text-brand-700  border-brand-100   (spinner icon animates)
COMPLETED:           bg-emerald-50 text-emerald-700 border-emerald-100
FAILED:              bg-red-50    text-red-700    border-red-100
NEEDS_CLARIFICATION: bg-orange-50 text-orange-700 border-orange-100
```

### Chat Bubbles

```
User message (right-aligned):
  bg-gray-900 text-white rounded-2xl rounded-br-sm px-4 py-2.5 text-sm font-medium

AI message (left-aligned):
  bg-gray-50 border border-gray-100 text-gray-800
  rounded-2xl rounded-bl-sm px-4 py-2.5 text-sm font-medium

Error message:
  bg-red-50 border border-red-100 text-red-700
  rounded-2xl rounded-bl-sm

Generating indicator (left-aligned bubble):
  Same as AI message, contains step-by-step progress dots

Chat input bar:
  border-t border-gray-100
  Textarea: bg-gray-50 border-gray-200 rounded-xl focus:bg-white focus:border-brand-500
  Send btn: btn-primary
  Attach btn: border border-gray-200 rounded-xl text-gray-400 hover:text-brand-600
```

### Session Sidebar (Chat)

```
Width:      w-64
Background: bg-white dark:bg-gray-900
Border:     border-r border-gray-100 dark:border-gray-800

Header:
  "SESSIONS" label: text-xs font-bold text-gray-500 uppercase tracking-widest
  "+ New" button:   bg-gray-900 text-white rounded-lg text-xs font-semibold

Session items (inactive):
  px-3 py-2.5 rounded-xl text-gray-700
  hover:bg-gray-50

Session items (active):
  bg-gray-900 text-white rounded-xl shadow-nav-active
  (same dark pill as main navbar)
```

### Login Page

```
Layout: min-h-screen flex (left panel 45% + right panel flex-1)

Left panel (brand panel):
  background: bg-gray-900
  Gradient mesh overlay (positioned absolute):
    radial-gradient(ellipse at 25% 75%, rgba(99,102,241,.35) 0%, transparent 55%),
    radial-gradient(ellipse at 80% 20%, rgba(249,115,22,.18) 0%, transparent 50%)
  Optional subtle grid overlay: rgba lines at 4% opacity, 32px × 32px
  Headline: text-[42px] font-extrabold text-white leading-[1.08] tracking-tight
  Brand word highlighted: text-brand-400
  Feature list: CheckCircle2 icon in brand-400 + text-sm text-white/60

Right panel (form):
  bg-surface (warm off-white)
  Centered card: bg-white rounded-3xl border border-gray-100 shadow-card-md p-8 max-w-[360px]
  Title: text-2xl font-extrabold text-gray-900 tracking-tight
  SSO button: border border-gray-200 rounded-xl font-semibold hover:bg-gray-50
  Divider: "or" with 1px gray-100 lines either side
  Submit: btn-primary w-full
```

### Toasts

```
Position: fixed bottom-5 right-5 z-50
Style:    rounded-2xl shadow-card-md text-sm font-semibold animate-slide-up max-w-sm px-4 py-3

success: bg-emerald-600 text-white
error:   bg-red-600 text-white
info:    bg-gray-900 text-white
```

### Panel Headers (tables, job lists)

```
Header row:
  flex items-center justify-between px-5 py-3.5
  border-b border-gray-100 dark:border-gray-800

Title: font-bold text-gray-900 text-sm tracking-tight
Badge: bg-brand-100 text-brand-700 px-2 py-0.5 rounded-full text-xs font-semibold

Column label row:
  bg-gray-50 dark:bg-gray-800/40 px-5 py-2.5
  text-[10px] font-bold uppercase tracking-wider text-gray-400

Row dividers: divide-y divide-gray-50 dark:divide-gray-800
Row hover:    hover:bg-gray-50 dark:hover:bg-gray-800/50 transition-colors
```

---

## Dark Mode Notes

Dark mode uses `darkMode: "class"` — add `.dark` class to `<html>`.

Key dark overrides:
```
body:          bg-gray-950
sidebar:       bg-gray-900  border-gray-800
card:          bg-gray-900  border-gray-800
input:         bg-gray-800  border-gray-700
btn-primary:   bg-brand-600 hover:bg-brand-500  (indigo instead of gray-900)
nav active:    bg-brand-600  (indigo pill instead of dark pill)
page bg:       bg-gray-950
panel headers: border-gray-800  bg-gray-800/40
```

---

## App Shell

```tsx
// Main layout wrapper
<div className="flex h-screen bg-surface dark:bg-gray-950">
  <Sidebar />  {/* w-56 bg-white border-r border-gray-100 */}
  <div className="flex-1 flex flex-col min-w-0 overflow-hidden bg-surface dark:bg-gray-950">
    <Routes />
  </div>
</div>
```

---

## Quick Reference — Colour Tokens

| Token | Light value | Usage |
|---|---|---|
| `bg-surface` | `#fafaf8` | Page background |
| `bg-white` | `#ffffff` | Cards, sidebar, inputs on focus |
| `bg-gray-50` | `#f9fafb` | Input default bg, table header |
| `bg-gray-100` | `#f3f4f6` | Toggle wrapper, skeleton |
| `border-gray-100` | `#f3f4f6` | Card borders, dividers |
| `text-gray-900` | `#111827` | Primary text, headings |
| `text-gray-700` | `#374151` | Labels, secondary headings |
| `text-gray-500` | `#6b7280` | Sidebar nav text, subtitles |
| `text-gray-400` | `#9ca3af` | Placeholders, meta |
| `brand-600` | `#4f46e5` | Eyebrow labels, focus rings, icons |
| `gray-900` (btn) | `#111827` | Primary button bg, active nav pill |

---

## Implementation Checklist for a New Claude Session

When importing this design system into a new project, apply changes in this order:

1. Install `Plus Jakarta Sans` via Google Fonts in `index.css`
2. Copy the Tailwind config extensions (colors, shadows, fontFamily, animations)
3. Replace all `.input`, `.btn-primary`, `.btn-secondary`, `.card`, `.label` component classes in global CSS
4. Update `body` background to `bg-surface`
5. Update Sidebar/NavBar: white bg, gray-100 border, dark-pill active items
6. Update page layouts: add `page-eyebrow` above each `page-title`
7. Update card styles: `rounded-2xl border border-gray-100 shadow-card hover:shadow-card-hover hover:-translate-y-1`
8. Update grid/list cards: add pastel gradient thumbnail area, pill action buttons
9. Update chat bubbles: `bg-gray-900 rounded-2xl rounded-br-sm` (user) / `bg-gray-50 border rounded-bl-sm` (AI)
10. Update Login: gradient mesh left panel + glass card right panel
11. Replace all `slate-*` classes with `gray-*` equivalents throughout
12. Replace `blue` brand (`#2563eb`) references with `brand-*` (indigo `#4f46e5`)
