# Visual style — derive it, don't default to it

There is no house style. Every page gets a look that follows from its content. A fixed look
repeats itself across pages, and the warm-cream-serif-clay look is itself on the list of generic
AI designs. Follow this process, in order.

## 1. Is a direction given?

If the brief or the user names a direction (a brand, a mood, a reference page, "dark and
technical"), follow it exactly. Skip the rest of this process for every axis the direction covers.

## 2. Otherwise: write a design plan before any markup

Pick the page's look yourself; offer style options only when the user asks for them. Consider
three clearly different directions (vary layout, tone, density), then plan the one that fits the
content best — topic, audience, purpose. Keep the plan compact:

- **Colours:** 4–6 named hex values, each with a role (page, surface, ink, accent, semantic good,
  semantic bad). Name them for what they are, not for the mood.
- **Fonts:** each with a role (display, body, mono). System stacks are fine; a CDN font is allowed
  if it carries the concept.
- **Layout concept:** a few sentences of prose (reading order, density, what the eye hits first)
  plus an ASCII wireframe of the page.

## 3. Check the plan against the generic AI looks

Test every axis the brief left open (colour, type, layout, chrome) against this list:

- (a) warm cream background (~#F4F1EA) + high-contrast serif display + terracotta/clay accent (~#D97757)
- (b) near-black background + one neon accent
- (c) broadsheet/newspaper editorial with hairline rules
- (d) a decorative grid of identical feature cards (icon + heading + blurb); option comparisons
  from `patterns.md` are exempt
- (e) template chrome such as uppercase eyebrow labels and "01 / 02 / 03" numbering
- (f) SaaS dashboard: cool grey-blue page + cobalt/indigo accent + bold modern grotesque display

Where an open axis lands on one of these, revise that part. Do not spend a freedom the brief left
open on a default.

## 4. Build, then verify

Turn the plan into CSS variables in the inline `<style>` and build from them. Keep semantic colours
muted and consistent (one meaning per colour). Use the component kit below. Then run the verification loop from SKILL.md.

## Component kit (every page, any palette)

The look changes per page; these building blocks stay. Name the plan's CSS variables by role
(`--page`, `--surface`, `--ink`, `--muted`, `--line`, `--accent`, `--good`, `--bad`, `--code-bg`,
and the fonts `--display`, `--body`, `--mono`; derive `--muted`, `--line` and `--code-bg` from the
named colours) and use them through this kit. A direction named in step 1 overrides the kit
wherever they conflict.

- **Status pills and dots.** Put a small pill (thin border in the semantic colour, faint tint, a
  one- or two-word label) or a dot in front of every item that carries a state: open points,
  risks, decisions, verdicts, test results. Never large saturated fills.
- **Panels.** Group related content in surface panels with a thin border. Borders over shadows;
  shadows, if any, barely there.
- **Callouts.** A coloured left border marks the key statement, a warning or a recommendation.
- **Code and identifiers** in mono on a faint tinted background.
- **Buttons** are bordered; only the primary one is filled with the accent.
- **Semantic colours** stay muted, one meaning per colour: good, bad/blocker, focus/recommended,
  neutral/info. Derive extra lanes (a four-lane board) from the palette, not from new hues.
- **Whitespace is the layout.** Generous padding, a readable `max-width` (about 920px, 1100–1200px
  for multi-column boards), real room between sections.

```css
.panel{background:var(--surface);border:1.5px solid var(--line);border-radius:12px;padding:18px}
.pill{display:inline-flex;align-items:center;gap:6px;padding:1px 9px;border:1.5px solid currentColor;
  border-radius:999px;font-size:12px;font-weight:600;line-height:1.6;white-space:nowrap;vertical-align:middle}
.good{color:var(--good)} .bad{color:var(--bad)} .focus{color:var(--accent)} .info{color:var(--muted)}
.pill.good,.pill.bad,.pill.focus,.pill.info{background:color-mix(in srgb,currentColor 10%,transparent)}
.dot{display:inline-block;width:8px;height:8px;border-radius:50%;background:currentColor}
.callout{border-left:4px solid var(--accent);background:var(--surface);padding:14px 18px;border-radius:0 12px 12px 0}
.callout.good{border-left-color:var(--good);color:inherit} .callout.bad{border-left-color:var(--bad);color:inherit}
code,pre{font-family:var(--mono);background:var(--code-bg);border-radius:6px}
code{padding:1px 5px;font-size:.86em}
pre{padding:12px 14px;overflow:auto;border:1.5px solid var(--line)}
```