# Visual style — derive it, don't default to it

There is no house style. Every page gets a look that follows from its content. A fixed look
repeats itself across pages, and the warm-cream-serif-clay look is itself on the list of generic
AI designs. Follow this process, in order.

## 1. Is a direction given?

If the brief or the user names a direction (a brand, a mood, a reference page, "dark and
technical"), follow it exactly. Skip the rest of this process for every axis the direction covers.
Use the warm-editorial preset at the bottom only when the user asks for it by name.

## 2. Otherwise: write a design plan before any markup

Derive it from the content: topic, audience, purpose. Keep it compact:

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

Where an open axis lands on one of these, revise that part and note what you changed and why
(SKILL.md "Output" says when to report it). Do not spend a freedom the brief left open on a default.

## 4. Open brief: show directions first

Only when the user explicitly asked for a page or a design, the brief is open and the user is
available: first show three small, clearly different directions (vary layout, tone, density) in
**one** HTML file and let the user pick. Build the real page only after the pick. In every other
case (you chose HTML yourself, another skill or command produces the page, or nobody waits for a
reply), pick one direction yourself; SKILL.md "Output" says whether to name the other two.

## 5. Build, then verify

Turn the plan into CSS variables in the inline `<style>` and build from them. Keep semantic colours
muted and consistent (one meaning per colour). Then run the verification loop from SKILL.md.

## Preset: warm editorial (only on explicit request)

Use this preset only when the user explicitly asks for it (e.g. "use the editorial style"). It is a warm, light aesthetic: ivory paper, slate ink, a single clay accent, serif headings over a sans body. Paste the token block into the inline `<style>`:

```css
:root{
  /* surfaces */
  --ivory:#FAF9F5;   /* page background */
  --paper:#FFFFFF;   /* cards / panels */
  --g100:#F0EEE6;    /* subtle fills, code bg, alt rows */
  --g200:#E6E3DA;
  --g300:#D1CFC5;    /* borders */
  --g500:#87867F;    /* muted text */
  --g700:#3D3D3A;    /* secondary ink */
  /* ink + accent */
  --slate:#141413;   /* primary text */
  --clay:#D97757;    /* the one accent — links, active state, key marks */
  --clay-d:#B85C3E;  /* accent hover / pressed */
  --rust:#B04A3F;    /* errors, blockers, high severity */
  --olive:#788C5D;   /* success / positive / "good" */
  --oat:#E3DACC;     /* warm secondary fill, highlight bg */
  /* type */
  --serif:ui-serif,Georgia,"Times New Roman",Times,serif;
  --sans:system-ui,-apple-system,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;
  --mono:ui-monospace,"SF Mono",Menlo,Monaco,Consolas,monospace;
  /* shape */
  --radius-panel:12px;
  --radius-row:8px;
  --border:1.5px solid var(--g300);
}
```

### Base rules

```css
*{box-sizing:border-box}
body{
  margin:0; padding:56px 24px 120px;
  background:var(--ivory); color:var(--slate);
  font-family:var(--sans); font-size:15px; line-height:1.6;
  -webkit-font-smoothing:antialiased;
}
.wrap{max-width:920px;margin:0 auto}        /* 1100–1200px for multi-column boards */
h1{font-family:var(--serif);font-weight:500;font-size:36px;letter-spacing:-.01em;line-height:1.2;margin:0 0 18px}
h2{font-family:var(--serif);font-weight:500;font-size:24px;letter-spacing:-.01em;margin:28px 0 6px}
h3{font-family:var(--serif);font-weight:500;font-size:18px;margin:20px 0 4px}
a{color:var(--clay);text-decoration:none}
a:hover{color:var(--clay-d);text-decoration:underline}
code,pre{font-family:var(--mono);background:var(--g100);border-radius:6px}
code{padding:1px 5px;font-size:.86em}
pre{padding:12px 14px;overflow:auto;border:var(--border)}
.panel,.card{background:var(--paper);border:var(--border);border-radius:var(--radius-panel);padding:18px}
.muted{color:var(--g500)}
button{font:inherit;cursor:pointer;border:var(--border);background:var(--paper);color:var(--slate);
  border-radius:9px;padding:8px 14px}
button.primary{background:var(--clay);border-color:var(--clay);color:var(--paper);font-weight:600}
button:hover{filter:brightness(.98)}
```

### Principles

- **Serif headings, sans body, mono for code.** This contrast carries the editorial feel — never set headings in the sans font.
- **One accent.** Clay is the only color that draws the eye: links, the active item, the primary button, a key callout's left border. Don't introduce a second bright color.
- **Semantic colors are muted, not neon.** Use `--olive` for good/success, `--rust` for error/blocker/high-severity, `--clay` for "focus here / recommended". Render status as a small dot, a pill with a `1.5px` border, or a colored left-border — not large saturated fills.
- **Borders over shadows.** `1.5px solid var(--g300)` on white panels against the ivory page. Shadows, if any, are barely-there. Radius 12px panels, 8px rows.
- **Whitespace is the layout.** Generous body padding (`56px 24px 120px`), a readable `max-width`, real breathing room between sections. Don't crowd.
- **Light by default.** Dark only via the dark-mode recipe in `patterns.md`.

### Quick semantic-color map

| meaning | token |
|---|---|
| good / success / positive / "kept" | `--olive` |
| error / blocker / high severity / "cut" | `--rust` |
| focus / recommended / active / link | `--clay` |
| neutral / info / muted | `--g500` |
| warm highlight / selected-row bg | `--oat` or `--g100` |

When a page needs more than these (e.g. a four-lane board), derive lanes from the palette
(clay, olive, a muted gray, rust) rather than reaching for new hues.
