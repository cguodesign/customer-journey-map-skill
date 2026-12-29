# Gallery — sample outputs

Finished artifacts produced by the journey skill. The **canonical sample** is
`job-application-portal.md` — 15 steps, 4 milestones, 2 forks, 5 endings, and the
widest field coverage of any map here (12 of the schema's 13 categories). Everything
in the rendering showcase below is drawn from that one file, so you can see the range
of what a single map turns into.

| File | Format | Shows |
|------|--------|-------|
| `job-application-portal.md` | **Canonical source journey** | The map everything below is built from — 15 steps, persona Maya, an AI screening fork, four ways it can end. |
| `job-application-storyline.md` | Express → **Storyline** | Character-driven narrative for a kickoff; footnote provenance. |
| `job-application-brief.md` | Express → **One-page brief** | Leadership decision doc; problem→fix→ask→cost; inline attribution. |
| `job-application-handoff.md` | Express → **Engineering handoff** | *(regenerate via `scripts/02`)* spec with `- [ ]` acceptance criteria. |
| `food-delivery-order.md` | Source journey (service blueprint) | A 5-step backstage fan-out, kept as the service-layer teaching example and as the second brand in the theming demo. |

Every artifact above comes from **one** journey file. The storyline, the brief and the
eight renderings are the same fifteen steps read for different rooms — which is the
claim the gallery exists to make.

## Rendering showcase — explore live

Each rendering opens live from the table below. The
[showcase site](https://cguodesign.github.io/customer-journey-map-skill/examples/) also has
interactive views of the same journey.
The interactive HTML lives on the showcase site (kept out of the installed skill so clones
stay lean); the source journeys stay here.

**One journey, eleven layouts.** Rendering is a choice, not a fixed output:

| Layout | What it shows | Live |
|---|---|---|
| **User journey map** (the default) | The whole journey in one table | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--journey-map.html) |
| **Card grid** | Every step as a card, opened on demand | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--card-grid.html) |
| **Storyboard** | One card per step, in order | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--storyboard.html) |
| **Classic timeline** | What happens in what order | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--classic-timeline.html) |
| **Folded timeline** | Every step on one page | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--folded-timeline.html) |
| **Duration timeline** | The wait dwarfs every step | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--duration-timeline.html) |
| **Time to scale** | An hour of work, then weeks of nothing | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--time-to-scale.html) |
| **Emotion curve** | Rejection is not the low point | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--emotion-curve.html) |
| **Swimlane**, on a zoom-pan canvas, brand-themed | What the customer never sees | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--swimlane-zoompan.html) |
| **Flow graph** | A journey is not a line: it forks, and it has several endings | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--flow-graph.html) |
| **Coverage x-ray** | What the map knows, and how it knows it | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--coverage-xray.html) |
| Multi-view (emotion / timeline / cards) | One map, three audiences, one tab each | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--multiview.html) |

**The same journey, for other places than a web page:**

| Medium | Layout | Live |
|---|---|---|
| Slide, 16:9 | User journey map | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--journey-map-slide.html) |
| Document figure | Flow graph | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--flow-graph-doc.html) |
| Print, A3 | User journey map | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--journey-map-print.html) |
| Share image, 1200 × 675 | Time to scale | [open ↗](https://cguodesign.github.io/customer-journey-map-skill/renderings/job-application--time-to-scale-share.html) |

All of them come from **one** file. One more rendering,
[`food-delivery--swimlane-themed`](https://cguodesign.github.io/customer-journey-map-skill/renderings/food-delivery--swimlane-themed.html),
is deliberately kept off that list: it runs on the other source journey and is here as the
service-layer teaching example, not as part of the one-map showcase.

## Colour is a token, not a rewrite

Every colour in **all** renderings resolves to
[`assets/theme/journey-tokens.css`](../../assets/theme/journey-tokens.css) — Tier 1 is ten
brand seed values, Tier 2 derives the semantic palette from them in OKLab, Tier 3 is local
to each file. The renderings themselves contain **no literal colour values at all**, except where an
artifact reseeds Tier 1 on purpose — which is the whole point of Tier 1:

Every rendering carries two menus, **Color** and **Font**, so the look is something the reader tries
rather than something the gallery asserts:

| Menu | What it does |
|---|---|
| Color | re-seeds the Tier-1 colours from a shipped preset, and sets `data-theme` for its light or dark ground |
| Font | re-seeds the Tier-1 font values: the face, the corners and the icon strokes |

The seeds are written as inline custom properties on `<html>`, which outranks every stylesheet
rule — so the control never loses the specificity fight that a hand-written `:root` override
does.

Semantic colours — `momentOfTruth`, `failureMode`, valence — are deliberately **not**
derived from the brand: a marker that repaints itself when the logo changes is not a
marker.

The tokens and the journey data are inlined into each rendering at build time, between
marked `tokens:` and `data:` regions, so the files stay single-file and self-contained
while still having one source of truth.

## How these were made / how to refresh them

The storyline and brief here are real skill outputs, lightly curated. The interactive
HTML and engineering handoff are best **generated live** — run
`../scripts/02-express-four-ways.md` in a session with the skill loaded and save the
outputs here.

> **Provenance note.** The source journeys carry **no `_provenance: source:` markers** —
> every field is model-authored from conversation. That's why the storyline and brief
> honestly frame the abandonment as a *hypothesis*, not a measured statistic, and why
> the coverage x-ray shows the Business / Metrics column completely empty: with no
> analytics behind the map, no drop-off number was invented to fill it. The only
> provenance markers present are `auto-composite`, generated by the schema's own
> composite rules. This is the skill's provenance discipline on display, not a gap.
