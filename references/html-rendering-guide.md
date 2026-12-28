# Interactive HTML — Rendering Reference

Runtime reference for the Interactive HTML expression. Guides rendering mode selection, color assignment, and data-to-visual mapping.

---

## Combination Selection

A rendering is a set of separate choices: one **layout** (rendering mode), one **medium** (what the page is for: web page, slide, document figure, print, share image), one **colour**, one **font**, and, on a web page, one **interaction mode**. Change one without touching the others.

### Rendering Modes

| Mode | Structure | Choose when |
|------|-----------|-------------|
| **User journey map** (`journey-map`) | Table: milestones as columns, dimensions of the experience as rows | **Default.** The whole journey on one page, at milestone level; every step is one click away |
| **Card grid** | Vertical card stack grouped by milestone | Every step's full record, folded until opened; reading on a phone; or the user asks for cards |
| **Storyboard** | One card per step, in the order of the journey: feeling, quote, moment of truth, pain point, opportunity | The audience should move through it scene by scene. The visual cousin of the Storyline |
| **Classic timeline** (`classic-timeline`) | One axis, one node per step, text above and below in turn, a line where a milestone starts | The question is the order of events |
| **Folded timeline** (`folded-timeline`) | The same axis, turning back at the edge of the page | Every step on one page, nothing summarised |
| **Duration timeline** (`duration-timeline`) | One bar per step, as long as the step takes | The question is how long each step takes |
| **Swimlane** | Horizontal lanes per service layer | The user asks for a service blueprint, or who does what behind the scenes |
| **Emotion curve** | Valence line chart over steps | Emotional arc is the focus. Also works as overlay on other modes |
| **Flow graph** | Node-link graph of `next` / `branchCondition` / `parallelPath`, laid out by document order | The journey is **not** a line: it forks, loops, or has several endings. The only mode that shows a step with no way out of it |
| **Time to scale** | The whole journey as one strip, each part as wide as it is long | The question is how much of the journey is waiting. Turns "the black hole" from a phrase into a measurement |
| **Coverage x-ray** | Matrix of steps × schema categories, cells shaded by field count, provenance overlaid | The audience is the map's *authors*. Shows where the map is thick, where it is thin, and what is asserted without evidence |

**Which timeline.** When the user only says "timeline": duration timeline if at least half the steps have
a length in `duration` or `waitTime`, classic timeline if not. Say which one you drew, and name the others in one line. Up to
0.3 the duration timeline was called `timeline`.

**Storyboard or card grid.** The storyboard runs step by step with everything about the experience
open. The card grid groups cards by milestone and folds each step's record away.

**Two ways to make them.** Eight layouts are drawn by the script in their template: user journey map,
storyboard, classic, folded and duration timeline, time to scale, flow graph, coverage x-ray. You copy
the journey into the data block and nothing else (see "Script-drawn layouts"). Card grid, swimlane and
emotion curve are composed by hand from their template and the tables under "Data Mapping".

### Interaction Modes

These apply to web pages only.

| Mode | Behavior | Choose when |
|------|----------|-------------|
| **Scroll-driven** | Linear scroll, no navigation chrome | Step count ≤ 15, or mobile-first, or print use case |
| **Focus+Context** | Sticky minimap, scroll spy, breadcrumb | Step count 15–60. Primary recommendation for workshop use |
| **Zoom-pan** | Canvas pan/zoom, corner minimap | Step count > 60, or complex spatial layout |
| **Multi-view** | Tab bar switching between rendering modes | Multiple audiences need different perspectives on same data |

### Valid Combination Matrix

|                    | Scroll | Focus+Context | Zoom-pan | Multi-view |
|--------------------|:---:|:---:|:---:|:---:|
| **User journey map** | ✓ | — | — | ✓ |
| **Card grid**      | ✓ | ✓ | — | ✓ |
| **Storyboard**     | ✓ | — | — | — |
| **Classic timeline** | ✓ | — | — | — |
| **Folded timeline** | ✓ | — | — | — |
| **Duration timeline** | ✓ | — | — | — |
| **Swimlane**       | ✓ | ✓ | ✓ | — |
| **Emotion curve**  | ✓ | — | — | ✓ |
| **Flow graph**     | ✓ | — | — | — |
| **Time to scale**  | ✓ | — | — | — |
| **Coverage x-ray** | ✓ | — | — | — |

Script-drawn layouts need no interaction mode: selecting a step opens its full record.

The last three are **analytical** rather than sequential: they answer a question about the
map instead of walking through it. Offer them alongside a sequential mode, not instead of
one — a room that has never seen the journey needs the walk first.

### Selection Logic

```
# Step 1: Interaction mode (from step count)
if step_count <= 15:       interaction = scroll-driven
elif step_count <= 60:     interaction = focus+context
else:                      interaction = zoom-pan

# Step 2: Rendering mode (from what the user asked)
rendering = journey-map  # default. Always scroll-driven, whatever the step count:
                         # it summarises by milestone, so 60 steps still fit one table
                         # (every script-drawn layout is scroll-driven)

# Leave the default only when the user names another layout or asks the question it
# answers; a filled field is not a reason. Journeys often carry service layers and
# durations, and the journey map has rows for both.
if the user asks for a service blueprint, or who does what behind the scenes:
    rendering = swimlane

if the user asks how long steps take, or says only "timeline" and at least half the
   steps have a duration or waitTime:
    rendering = duration-timeline

if the user asks in what order things happen, or says only "timeline" and most
   steps have no length:
    rendering = classic-timeline      # folded-timeline to get every step on one page

if audience should move through the journey scene by scene (narrative/empathy):
    rendering = storyboard   # the visual cousin of the Storyline express format

# Analytical modes — these answer a question ABOUT the map. Offer, don't substitute.
if the map branches (>1 branchCondition, or any exitPoint besides the last step,
   or a parallelPath) AND the question is "where does this actually go?":
    offer flow-graph        # the only mode that can show a step with no way out

if duration/waitTime are populated AND the waits dwarf the actions
   (or the user says "how much of this is waiting?"):
    offer time-to-scale     # one strip: the share of waiting is the picture

if the audience is the map's own authors — "where is this thin?", "what are we
   asserting without evidence?", a review/health pass:
    offer coverage-xray     # steps × categories, with provenance overlaid

# Step 3: Medium. web unless the user says where it will be used
"for my slides / deck"            -> slide      "in the document / report / spec" -> doc
"print it / for the wall / A3"    -> print      "to post / share as an image"    -> share

# Step 4: Overlays and multi-view (web only)
if active_categories include emotional AND rendering != emotion-curve:
    offer emotion-curve as overlay OR as multi-view tab

if audience is mixed (multiple needs):
    offer multi-view with relevant rendering modes as tabs

# User can always override any recommendation
```

---

## Color Strategy

### Principles

1. **Palette type must match data semantics.**
   - **Categorical** (distinct hues, equal perceptual weight): unordered groups — personas, channels, service layers. Limit to 6–8 distinct hues; beyond that, group as "Other" or restructure.
   - **Sequential** (single hue, light-to-dark): ordered magnitude — duration, drop-off rate, priority score. Never use rainbow gradients.
   - **Diverging** (two ends meeting at a neutral midpoint): data with meaningful center — emotion valence (negative ↔ positive), satisfaction delta. Here the two ends are ground and ink, not two hues.

2. **Use perceptually uniform color space (LCH/CIELAB) for interpolation.** Equal numerical steps must produce equal perceived color change. HSL/RGB create misleading brightness variation that biases interpretation. When generating intermediate steps between two brand colors, interpolate in LCH, not HSL.

3. **Encoding hierarchy: Position > Size > Shape > Color.** Color is reinforcement, never the sole encoding. Every color-coded element must carry a secondary indicator (icon, pattern, text label, or position) so the visualization reads in grayscale.

4. **Encode with the right color dimension.**
   - Hue → categorical/nominal (no inherent order)
   - Lightness → ordinal/sequential (intensity encodes magnitude)
   - Saturation → emphasis only (not for primary data encoding)

5. **Red means one thing here: the moment of truth.** Not "bad", not "failed", not "urgent". Negative emotion is dark; a failure is a glyph or a word.

6. **One accent on the page, in every preset.** The accent is red and it belongs to the moment of truth. The default palette is neutral: white paper, near-black ink, a grey scale between. The other presets tint the ground and the ink within one hue family and add no second accent. Emotion valence is encoded by **lightness and fill**, not by hue — positive points are hollow (paper), negative points are solid (ink), neutral sits between — so the one colour on the page is always the one thing to look at. Never add a second bright colour for failures, pain points, opportunities, links or search hits: use ink, weight, a glyph or a label. A user's own brand seeds may bring in one more hue (`--primary`); if that hue is red, tell the user it will compete with the moment of truth and offer their ink colour instead.

### The token layer — where colour actually comes from

**Renderings do not contain colours. They contain token names.** The palette ships as
`assets/theme/journey-tokens.css` and is *inlined* into each rendering (a rendering must
survive being emailed, so it cannot link a stylesheet). Marked regions carry it:

```
/* tokens:begin */   the shipped three-tier system, written by the script   /* tokens:end */
/* theme:begin */    this artifact's own colour seeds, usually empty        /* theme:end */
/* font:begin */     this artifact's own font seeds, if a font was chosen   /* font:end */
```

One more region, `<!-- switcher:begin -->`, carries two small menus that ship with the
tokens, **Color** and **Font**. They list exactly the shipped presets and fonts: the command
fills them in from `assets/theme/`. A rendering opens in the colour and font it was given
(default: light, sans), and the reader can try the others live — the menus write Tier-1 values as
inline properties on `<html>`, which beats every stylesheet rule and so sidesteps the
specificity trap below entirely. Pass `--no-switcher`
only for artifacts that must carry no chrome.

Never write these regions by hand. `journey.sh theme <file>` owns them:

```
journey.sh theme map.html --init                 # tokens + switcher; opens light
journey.sh theme map.html --color paper          # default | paper | blueprint | contrast | graphite | midnight | cyanotype
journey.sh theme map.html --font serif           # sans | serif | rounded | condensed
journey.sh theme map.html --primary '#6C2BD9' --surface '#fff' --text '#1a1320'
journey.sh theme map.html --clear                # back to the default colour and font
journey.sh theme map.html                        # report what it currently carries
```

Which colour, when the user describes one instead of naming it:

| Name | Looks like | People say |
|---|---|---|
| `default` | white paper, near-black ink | black and white, clean |
| `paper` | warm off-white | paper, cream, 纸 |
| `blueprint` | pale blue ground, dark blue ink | light blue, 蓝图 |
| `contrast` | pure black on white | high contrast, for a projector |
| `graphite` | soft charcoal ground | dark grey, 石墨 |
| `midnight` | near-black ground | dark mode, 午夜, 深色 |
| `cyanotype` | white lines on deep blue | sun print, architect's blue, 晒图 |

A font name picks a family of typefaces already on the reader's computer. There is no option for one
particular typeface: use the nearest of the four and tell the user.

**The three tiers**

| Tier | What | Who writes it |
|------|------|---------------|
| 1 · seed | ~10 brand values | the user, or `journey.sh theme` — **the only place a literal colour belongs** |
| 2 · semantic | valence, markers, layers, ink, rules — all derived from Tier 1 | the shipped token file |
| 3 · component | local aliases inside one rendering (`--mot-color: var(--marker-critical)`) | you, when writing the rendering |

**When you write a rendering, you consume Tier 2.** Every colour is `var(--…)`. If you
find yourself typing `#` in a rendering, that value belongs in Tier 1 instead.

**Tier 2 vocabulary**

```
ground      --bg  --surface-1  --surface-2  --surface-3
ink         --ink  --ink-muted  --ink-faint  --ink-ghost
rules       --line  --line-soft  --line-strong
accent      --accent  --accent-soft  --accent-line  --accent-ink  --ink-on-accent
valence     --valence-n2  --valence-n1  --valence-0  --valence-p1  --valence-p2
markers     --marker-critical (momentOfTruth)   --marker-fail (failureMode)
            --marker-opportunity                --marker-pain (painPoint)
            --marker-machine (automation)
layers      --layer-customer-bg/-ln  --layer-backstage-bg/-ln  --layer-support-bg/-ln
actors      --actor-primary  --actor-system  --actor-backstage  --actor-none
categorical --cat-1 … --cat-5 (+ -soft)  — unordered groups only: milestones, lanes, channels
time        --time-acting  --time-machine  --time-waiting  — three textures, as `background`,
            drawn in the element's own text colour
fixed       --ink-on-fill  --shadow-ink  — pair with data, NOT with the page; never flip these
```

**Three rules that are not style preferences:**

1. **Semantic colours are independent of the brand.** `--marker-critical` seeds from
   `--brand-attention`, not `--brand-primary`. A marker that repaints itself when the
   logo changes is not a marker.
2. **Valence is the field; markers are annotations laid on top of it.** The valence stops
   are held one step back from full strength on purpose. A marker that reads as just
   another data point has failed.
3. **`--ink-on-fill` and `--shadow-ink` do not flip with the theme.** They pair with
   saturated data fills and with shadows, both of which stay put. Inverting them is the
   classic dark-mode bug.

### Dark mode, and the specificity trap

Dark is a *theme*, not a file. The token file re-derives the dark palette from the same
seeds — mixing toward ink instead of toward surface, never an inversion — and is selected
by **both** `prefers-color-scheme` and `[data-theme]`, so a manual toggle wins in either
direction.

The trap, which `journey.sh theme` exists to handle for you: the dark blocks are selected
by `:root:not([data-theme="light"])` and `:root[data-theme="dark"]`, and **both
out-specify a bare `:root`**. So

- an artifact that reseeds Tier 1 must also pin `data-theme` on `<html>`, or its theme
  silently does nothing for every reader whose system is set to dark;
- and a **dark** reseed must additionally match that specificity
  (`:root, :root[data-theme="dark"]{…}`), because pinning dark alone still loses.

Pinning light is enough on its own. Pinning dark is not. The command derives the mode from
the surface colour and writes the matching selector; hand-edit and you own this.

### Accessibility floor (unchanged by theming)

- 3:1 contrast for data shapes, 4.5:1 for text, in **both** themes.
- Colour is never the sole encoding — pair with position, a glyph, a numeral, or a label.
- The categorical seeds are Okabe-Ito: distinguishable under all three common
  colour-vision deficiencies. A brand that overrides them owns redoing that check.
- No shipped layout uses the categorical colours. Use them only when the user asks to
  colour-code groups, and leave out `--cat-2`: it sits too close to the red.


### Color Application Rules

1. **Layer color > emotion color** in Swimlane mode. Show emotion via left-border bar instead.
2. **Dual encoding**: every color-coded element must also carry a non-color indicator (icon, pattern, or text label).
3. **Print**: the ground is white whatever the colour choice, and tints, markers and labels are kept. A dark colour turns over: its ground becomes the ink, so cyanotype prints as blue lines on white. The token layer does this; do not write print colours in a rendering.
4. **10–20 color range**: when persona count, channel count, or category count exceeds 8, shift from distinct hues to a lightness-stepped single-hue palette grouped by semantic cluster. Never display 20 equally-weighted distinct hues.
5. **Brand colors for chrome, semantic colors for data.** Do not repurpose brand red as "negative valence" — brand identity and data encoding must remain independent channels.

### Icons

`journey.sh theme <file> --init` puts a small icon set into the rendering, right after `<body>`
(`--no-icons` leaves it out). Nothing is loaded from the network. Icons take the colour of the text,
never the accent, and their line width, caps and joins follow the font. They sit beside a word and
never replace it.

**In a script-drawn layout** the template places them, for example one before each touchpoint. The word that comes
first in the touchpoint's text decides (at the same place, the longest one); the words each icon
answers to are in `assets/icons/words.txt`. No matching word means text only. Do not reword a
touchpoint to get an icon.

**In another layout**, place one by name beside its label:

```
<svg class="journey-icon" aria-hidden="true"><use href="#icon-email"/></svg>
```

The slot is a square of 16 px; add `is-20` or `is-24` to the class for the larger sizes. If no name
fits, leave the slot out. Never draw an icon by hand and never use an emoji in its place.

For touchpoints:
`email`, `phone`, `message`, `chat`, `app`, `web`, `screen`, `search`, `social`, `notification`,
`form`, `document`, `payment`, `receipt`, `ticket`, `store`, `person`, `team`, `meeting`,
`support`, `package`, `delivery`, `car`, `transit`, `flight`, `place`, `home`, `office`, `video`,
`qr-code`, `login`, `food`, `health`, `ai`.

For fields:
`time`, `wait`, `warning`, `idea`, `metric`, `system`.

**The user's own icons** go in `.journey/icons/<name>.svg`. A file with one of the names above
replaces that icon; any other name adds one, which answers to its own name (`wechat.svg` appears where
a touchpoint says WeChat; `微信.svg` works too). Run `theme <file> --init` again after adding files.
The journey file itself never mentions icons.

- An icon needs a **square canvas** and plain outlines. One colour works best: every colour in it
  becomes the colour of the text.
- The script never copies the file in. It writes a new drawing from the shapes alone, so scripts,
  event handlers and links cannot get through. **Never paste a user's SVG into a rendering yourself.**
- A file it cannot use (not square, a picture or text inside, colours in a `<style>` block) is skipped
  with a note, and the shipped icon stays. Pass the note on to the user.
- Line width follows the font only for outline icons on a 24 × 24 canvas. Others keep their own; solid
  icons have no line to change.

---

## Script-drawn layouts

User journey map, storyboard, classic timeline, folded timeline, duration timeline, time to scale, flow
graph and coverage x-ray. Templates: `assets/templates/rendering/<name>.html`. They all read the same
data block, so a journey copied once can be pasted into any of them.

### Making one

1. Copy the template. Set `<html lang>` and `<title>`. For another medium than a web page, add it:
   `<html lang="en" data-medium="slide">` (see "Mediums").
2. Replace the JSON in `<script id="journey">` with the journey, **copied field by field**: every
   step, in file order, every field it has, the values as written. Keep the arrows
   (`"next": "→ create-account"`, or a list when `next` has several: `["no match → outcome-a",
   "match → outcome-b"]`). Nested sub-bullets become an object. `_provenance: source: X` on a field
   goes into that step's `"sources": {"field": "X"}`. A step's `title` goes beside its `id`.
   Leave out what the block has no place for: other `_provenance` markers, and milestone fields the
   template does not show.
3. For a page that is not in English, fill `"labels"` from the **Label** column of
   `references/i18n/<lang>.md` for the fields used.
4. `journey.sh theme <file> --init`, plus `--color` / `--font` if asked.

**You do not summarise.** The script in the template decides what is shown, by the rules
below, so the same journey always gives the same page. Do not shorten, merge or reword values in the
JSON to make a cell read better; if a cell reads badly, the fix belongs in the journey file (Modify),
for example a step `title`. Do not edit the script or the CSS. If the user wants the map in another
language than the file, translate the values (people's and systems' names stay as written) and nothing
else: field names, step ids and arrows stay as they are.

The part all eight share is kept in `assets/templates/journey-kit.css` and `journey-kit.js`. Each
template already contains a copy; you never need to open or link these two files.

### Rules they share

- **The moment of truth** is a red dot beside the step's name, or the step's whole bar where the
  picture is bars. Nothing else is red.
- **Emotion** is a small round mark: hollow is good, grey is neutral, solid is bad, dotted is not
  recorded.
- **How long.** Read from the words of `duration` and `waitTime`. A range counts at its upper end;
  "several" and "a few" count as 3, a bare plural ("weeks") as 2. `duration` is the whole step and
  `waitTime` the part of it spent waiting. "Never" or "indefinite" is drawn with an open end. On a
  step that ends the journey, "two weeks after applying" is a date, not a length. A zero is no length. Text with no length
  in it is shown as written, with "No length recorded". **Never add or change a length to get a bar.**
- **Acting, machine, waiting** are three textures. A step counts as machine time when everyone in its
  `persona` has `type: system`.
- **The main path**, where a layout can draw only one way through: from the first step, the way on
  that passes the most moments of truth, then the longest one, then the one written first. The page
  says how many steps are on it.
- A page that leaves something out says so under the picture.

## Mediums

`<html data-medium="…">`. Without it the page is a web page.

| Medium | Size | Shows | Title |
|---|---|---|---|
| `web` | the window | every step; selecting one opens its record | the journey's |
| `slide` | 1280 × 720, 16:9 | milestones | one conclusion |
| `doc` | 720 wide, as tall as needed | milestones | a caption below, with a figure number |
| `print` | A3 landscape | every step, every line, white ground | the journey's |
| `share` | 1200 × 675 | at most a few milestones, largest type | one conclusion |

**The conclusion.** For `slide`, `doc` and `share`, put one sentence in the data block as
`"conclusion"`, 15 words or fewer: what this picture shows, as a claim the journey supports ("Applicants wait weeks for
an answer that may never come"), not a topic ("Application journey"). Use a claim the user made if
there is one. A number in it must be in the journey or on the
page itself (the share of waiting that time to scale works out); say "about" for one that is worked out. Without a conclusion the
journey's title is used. For `doc`, `"figure"` is the number as the document writes it ("Figure 3");
leave it out if you do not know it.

**What fits.**

|                    | web | slide | doc | print | share |
|--------------------|:---:|:---:|:---:|:---:|:---:|
| **User journey map** | ✓ | ✓ | ✓ | ✓ | ✓ |
| **Card grid**      | ✓ | storyboard | storyboard | ✓ | storyboard |
| **Storyboard**     | ✓ | ✓ | ✓ | ✓ | ✓ |
| **Classic timeline** | ✓ | ✓ | ✓ | ✓ | ✓ |
| **Folded timeline** | ✓ | ✓ | — | ✓ | — |
| **Duration timeline** | ✓ | ✓ | ✓ | ✓ | ✓ |
| **Swimlane**       | ✓ | rows | rows | ✓ | — |
| **Emotion curve**  | ✓ | rows | rows | rows | rows |
| **Flow graph**     | ✓ | ✓ | ✓ | ✓ | ✓ |
| **Time to scale**  | ✓ | ✓ | ✓ | ✓ | ✓ |
| **Coverage x-ray** | ✓ | — | — | ✓ | — |

- **✓** the layout's own template. For the card grid and the swimlane, `print` means the web page
  printed from the browser, without `data-medium`.
- **storyboard** use the storyboard: the same cards, one per milestone.
- **rows** use the user journey map with `"rows"`: `["touchpoint", "backstage", "systems"]` for a
  swimlane (drop a row that would be empty), `["emotion"]` for the curve.
- **—** too much for that size. Say so and offer the user journey map instead. A script-drawn
  template asked for a medium it does not have shows itself as a web page, with a note.

**How a small page is cut down.** By rule, not by you. One column, card or node per milestone, quoting
the step that speaks for it (see "Which step speaks for a milestone"). When there are more milestones
than fit, those with a moment of truth stay, then those with the lowest emotion, in the order of the
journey, and the page says how many are missing. The duration timeline keeps the longest steps. The flow
graph draws the main path and lists where people leave it. If the text is still too tall, the last row
goes first, then the picture is drawn a little smaller.

**Getting the file out.** All five are HTML pages.

- `print`, or any web page: print from the browser. The page is A3 landscape and "Background
  graphics" may stay off.
- `slide`, `share` and `doc` as a picture: take a screenshot of the page area if you have a browser,
  otherwise tell the user to. "Save as PDF" also gives a page of exactly that size.

---

## User journey map

The default layout. Template: `assets/templates/rendering/journey-map.html`.

### What it shows

These are the rules the script follows. Use them to explain a map, and to fill the cells by hand
only where a script cannot run (a table in a Markdown document or an email).

On paper (`print`) no cell is cut, and two rows are added at the end: Numbers, and Evidence, which lists
each source with the fields that name it.

**Columns.** One per milestone, in file order. A journey with a single milestone uses its steps as
columns instead, with the milestone's title above them; nothing needs summarising then, and the first
row says what happens.

**Rows.** Always in this order. *Core* rows appear when at least one step has data for them. If
fewer than seven do, *extra* rows with data join, in the order Numbers, Time, What can go wrong,
Behind the scenes, until there are seven. No row appears for data nobody recorded.

| Row | Fields | Lines per cell |
|---|---|---|
| Steps (core) | the step's `title`; without one, its id as words, or for Chinese and Japanese the first clause of `description` | every step |
| Moment of truth (core) | `momentOfTruth` | every one, never cut |
| Thoughts (core) | `thinking` | 1 |
| Touchpoints (core) | `touchpoint`, else `channel`; each once, in journey order; with an icon where a word matches | 4 |
| Emotion (core) | `emotionValence` as a curve, with the words of `emotion` below it | 1 |
| Time | the longer of `waitTime` and `duration` for each step; longest first | 2 |
| Numbers | `dropoffRate`, else `conversionRate`, `metric`, `kpi` | 2 |
| Pain points (core) | `painPoint` | 2 |
| What can go wrong | `failureMode` | 2 |
| Behind the scenes | `backstage`, else `backstageAction`, `systems` | 2 |
| Opportunities (core) | `opportunity` | 2 |

When the user asks for particular rows, list them in `"rows"`, for example
`["steps", "painPoint", "responsibleTeam"]`; any schema field works. Steps and Moment of truth are
added if left out.

**Which step speaks for a milestone.** A cell never blends steps. It quotes some of them, and names
the step under each quote. The order is:

1. a step with a `momentOfTruth`;
2. then by `priority`: must-fix, should-fix, nice-to-have, none;
3. then the lowest `emotionValence` (a step without one comes last);
4. then file order.

Each step gives one line before any step gives a second. What does not fit is counted (`+2 more`) and
opens in place.

**The moment of truth survives.** Its step carries the red dot in the Steps row and on the curve, its
text is always in its own row, and it speaks first in every other cell of its column. Several moments
of truth all get their dot. Nothing else on the map is red. `momentOfTruth: true` marks the step
without a text; `false` is the same as leaving it out.

**Long texts.** A line shows the first sentence. If that is wider than 120 characters (60 in Chinese
or Japanese) it is cut at a word or a comma. `…` marks anything left out, and the step's panel has
the full text.

**Branches.** All steps are listed, in file order. A step that a plain `next` leads to is an ordinary
step. One reached only through a condition is indented with the condition ("If no match"); one
reached only through `recoveryPath` is indented as "If that fails". Steps started by a
`parallelPath` are marked "At the same time". No branch is dropped and none is picked as the main one.

**The curve.** Drawn when at least half the steps, and at least three, have an `emotionValence`;
otherwise the row shows the words only. One point per step, numbered like the Steps row. Points above
neutral are hollow, below are solid. A solid line is a plain `next`, a dashed one a condition or a
recovery. A step without a value gets a `?` and a dotted line across it. **Never guess a value.**

**Empty cells** show "—", meaning not recorded. Do not fill them.

---

## Data Mapping

How journey schema fields map to visual elements in the layouts composed by hand: card grid, swimlane
and emotion curve.

**Field labels.** Wherever a field's name is shown (card sections, lane headers, legends,
tooltips), use the **Label** column of the language pack for the user's language,
`references/i18n/<lang>.md`; `en.md` holds the English labels. Set `<html lang>` to match.
Field values are shown as written.

### Card Collapsed State

| Schema field | Visual |
|--------------|--------|
| Step `id` | Card anchor / URL hash target |
| `description` | Body text (1 line, truncated) |
| `emotion` | Colored badge with text |
| `emotionValence` | Left border bar color |
| `dropoffRate` / primary metric | Top-right numeric badge |
| `momentOfTruth` | Red dot marker |
| `failureMode` | Ink dot marker (`--marker-fail`), with a label |
| `persona` | Avatar initial pill |
| `duration` | `time` icon + text |
| `channel` | Small pill tag |

### Card Expanded State (additional)

| Schema field | Visual |
|--------------|--------|
| `frontstage` | Expandable section, `--layer-customer-bg` |
| `backstage` | Expandable section, `--layer-backstage-bg` |
| `supportProcess` / `systems` | Expandable section, `--layer-support-bg` |
| `painPoint` | Label with a solid underline (`--marker-pain`) |
| `opportunity` | Label with a dashed border (`--marker-opportunity`) |
| `failureMode` (detail) | Risk section with description |
| `next` | Solid flow arrow to target step |
| `recoveryPath` | Dashed flow arrow to recovery step |
| `_provenance` | A short text mark on relevant fields ("source", "edited"), detail on hover |

### Swimlane Lane Mapping

| Lane | Source fields | Color |
|------|-------------|-------|
| Customer Actions | `description`, `doing` | `--layer-customer-bg` / `--layer-customer-ln` |
| Frontstage | `frontstage`, `frontstageAction` | `--layer-customer-bg` / `--layer-customer-ln` |
| Backstage | `backstage`, `backstageAction` | `--layer-backstage-bg` / `--layer-backstage-ln` |
| Support Processes | `supportProcess`, `systems` | `--layer-support-bg` / `--layer-support-ln` |

Divider lines between lanes:
- **Line of Interaction** — between Customer and Frontstage
- **Line of Visibility** — between Frontstage and Backstage
- **Line of Internal Interaction** — between Backstage and Support

### Emotion Curve Mapping

| Schema field | Visual |
|--------------|--------|
| Step sequence | X-axis |
| `emotionValence` | Y-axis value (-2 to +2) |
| `emotion` (text) | Tooltip on hover |
| Milestone boundaries | Vertical divider lines with labels |

---

## Technical Constraints

- Zero external dependencies — no CDN, no framework, no build step
- Single self-contained HTML file with embedded CSS + vanilla JS
- File size < 200KB including all styles, scripts, and journey data
- Browser support: Chrome, Safari, Firefox (last 2 versions)
- Offline-capable, embeddable as iframe
- Interactions (filter, sort, search, expand/collapse, keyboard nav) are baked into templates
