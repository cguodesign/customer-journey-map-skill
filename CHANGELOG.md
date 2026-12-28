# Changelog

All notable changes to the journey skill are listed here. Versions follow
[Semantic Versioning](https://semver.org): a patch release fixes bugs, a minor
release adds capability, a major release changes a file format in a way that
older journey files or logs cannot be read.

## [0.4.0] - 2026-12-28

This release is about how a journey looks. An interactive map now opens as a
**user journey map** instead of a card grid, and any map can also be made as a
slide, a figure for a document, an A3 print or a share image. Journey files and
changelogs are unchanged: 0.3 and 0.4 read and write the same ones.

### Changed
- **The default layout is the user journey map, no longer the card grid.**
  Milestones are columns, and the experience (steps, moment of truth, thoughts,
  touchpoints, emotion, pain points, opportunities) is rows, so the whole
  journey is one table. Selecting a step opens its full record. To get the card
  grid back, ask for it: "show it as cards". A layout is never switched because
  certain fields are filled, only because you ask.
- The `timeline` layout is now called `duration-timeline`, and its bars are
  measured from `duration` and `waitTime`. Asking for "a timeline" gives this
  one when steps have a length, and the new classic timeline when they do not.
- The storyboard is one card per step, in order, instead of a film table.
- Storyboard, duration timeline, time to scale, flow graph and coverage x-ray
  draw themselves from a data block, like the user journey map: the agent
  copies the journey in, and fixed rules decide what is shown. The same journey
  always gives the same page. They no longer combine with focus+context or
  zoom-pan; select a step to read it in full.
- Red now means the moment of truth in every colour and layout. `contrast`
  used orange, and three presets had a second red or a green for emotion. The
  storyboard had the colours of failure and moment of truth swapped.
- Printed pages have a white ground in every colour. A dark colour turns over:
  cyanotype prints as blue lines on white.
- Muted text is slightly darker, and the red of the dark palettes is truer.
- `theme` reports colour and font separately.

### Added
- Four more mediums beside the web page: slide (16:9), document figure, A3
  print and share image (1200 × 675). Each is laid out for its size, with one
  conclusion as its title. The rendering guide has a table of which layout works
  in which medium.
- Two layouts: **classic timeline** (one axis, a node per step) and **folded
  timeline** (the axis turns back at the edge, so every step fits on one page).
- Colour and font are set separately: `theme --color <name>` and
  `theme --font sans|serif|rounded|condensed`. A font also sets the corners and
  the icon strokes. `--preset` still works as the older spelling of `--color`.
- Two colours: `graphite` (soft charcoal) and `cyanotype` (white on Prussian
  blue).
- Icons. `theme --init` puts a small set into the page (nothing is loaded from
  the network), and touchpoints get one where a word matches. Your own go in
  `.journey/icons/<name>.svg`; the script redraws them from their shapes, so a
  script or link inside the file never reaches the page. `--no-icons` leaves
  them out.
- The control on each page is two menus, colour and font, that list exactly
  what ships, in English, Chinese, Japanese or French.
- A step may have a short `title`, shown on maps in place of its id. It is for
  display only; older versions accept it too.

### Fixed
- `verify-log` could print `OK` and exit 0 on a changelog with a very long list
  of errors.
- Corner radii in the templates were fixed values and ignored the font choice.

### Removed
- `assets/templates/rendering/timeline.html` (now `duration-timeline.html`) and
  the three `timeline-*` wireframes.

## [0.3.0] - 2026-12-28

This release changes the changelog format and adds a format version to
journey files. Before 1.0 a minor release may do that; this one does, and
it is not backward compatible for logs: **0.2's `audit` cannot read the
new log rows**, and 0.3 writes only the new rows. Journey files stay
readable by 0.2 (0.2 ignores the new `format:` key).
What to do when you update, and what changes for scripts and tools that
read journeys: [`UPGRADING.md`](UPGRADING.md).

### Changed (breaking)
- `.journey/<name>.log` rows are now 18 tab-separated columns starting
  with `v2`: entry id, parents, status, time, author, machine, skill
  version, format, journey, op, target, block hash before and after, file
  rev before and after, batch id, note. Existing 0.2 rows stay in the file
  and are read as history before the first v2 row. `audit` prints the six
  0.2 columns first, followed by the v2 columns (empty for 0.2 rows). Tools
  that read the log file directly must be updated. `new` is now logged as
  op `new` on target `@preamble`, and `register-field` on `@preamble` with
  the field name in the note.
- Exit codes are now distinct: 1 invalid content or argument, 2 usage
  error, 3 conflict, 5 lock timed out or broken, 6 the file needs a newer
  version of the skill. Usage errors used to exit 1.
- `last-modified` is no longer rewritten on every write (it made git
  merges of one journey edited on two machines conflict on that line
  every time). `new` sets it to `created`; after that only a person
  changes it. The changelog holds the real write times.
- Journey files carry `format: <major>.<minor>` in the preamble. A file
  without it is format 0.2; the first 0.3 write adds `format: 0.3`.

### Fixed
- Two concurrent writes to the same journey could silently lose one of
  them. Every write (`new` and every `commit` op) now takes a lock in
  `.journey/.locks/`, builds its result from what it read under the lock,
  and re-checks the file right before replacing it. A change made in the
  meantime by something that does not lock (an editor, `git pull`, an
  older version) stops the write with exit 3 instead of being overwritten;
  only a change landing in the last instant before the replace cannot be
  caught. Stale locks (crashed or suspended writers) are detected by a
  heartbeat and broken safely.
- The result was written to the system temp dir and moved across file
  systems, which is not atomic; it is now built in `.journey/.tmp/`.
  Validation output no longer goes to a fixed path under `/tmp`.
- A commit tidied blank lines across the whole file; it now tidies only
  the block it writes, and leaves every other block byte for byte as it
  was. `insert-milestone --after` no longer leaves a doubled `---`
  separator before the new milestone and none before the next one.
- The field-table cache was keyed on the schema's mtime in a shared temp
  dir, so two schema versions could read each other's fields and other
  users on a shared machine were blocked. It is keyed on the schema's
  content, in `$XDG_CACHE_HOME/journey-skill` (mode 700).
- A journey left half-merged by git (with `<<<<<<<` / `=======` /
  `>>>>>>>` conflict markers) passed `validate`, and a write on top of it
  succeeded and kept the markers in the file. `validate` now reports each
  marker line as an error, and a write whose result still contains
  markers is refused (exit 1), leaving the file as it was.
- `validate` on a file with thousands of errors took seconds to sort them.

### Added
- `show-step <journey> <id>` prints a block with its hash and the file's
  rev. `commit … --expect-block <hash>` refuses (exit 3) if that block
  changed since it was read; writes by others to other steps do not
  conflict. `--expect <rev>` does the same for the whole file. Both are
  optional. Every write prints the new rev and block hash.
- Every write is traced: the log row is written before the file is
  replaced, and an `abort` row withdraws it if the write does not land. A
  write interrupted after logging is withdrawn by the next write; a change
  made outside journey.sh (git merge, hand edit) is recorded as an
  `external` entry; logs merged from two machines are joined by the next
  write, with a warning.
- `verify-log <journey>` checks that a changelog reads as one history.
- `.journey/.gitattributes` is written with `*.log merge=union` so git
  merges changelogs from two machines line by line; `validate` warns when
  that rule is not in effect.
- `journey.schema.md` gives every field a **Since** column. A write sets
  `format` to the higher of the file's format and what its words need; it
  never goes down. On a file of a newer minor format, `validate` reports
  unknown fields already in the file as warnings and a write keeps them
  (`replace-step` puts them back if the new block leaves them out); an
  unknown field in a line the write adds is still an error. A file of a
  newer major format is read-only (exit 6).
- `scripts/README.md` and `journey.format.md` document the write path, the
  changelog, format versions, and how to share journeys through git
  (sync folders such as iCloud Drive or Dropbox are not supported). The
  script needs bash 3.2 (it is not a POSIX `sh` script).

## [0.2.1] - 2026-11-01

### Fixed
- `journey.sh validate` no longer reports a dangling cross-ref for `→` used
  as ordinary text, as in `emotion: Confusion → overwhelm` or
  `branchCondition: If paid → happy path`. Step links are read from `next`,
  `previous`, `recoveryPath`, `branchCondition` and `parallelPath`; the
  format reference describes which targets count. The plan-express example
  journey now validates.

## [0.2.0] - 2026-11-01

### Added
- Language packs: `references/i18n/en.md`, `fr.md`, `ja.md` and `zh.md` list
  every schema field with its display label in that language and the words
  people use for it. The skill reads the pack for the conversation language
  to match the user's words to an existing field instead of inventing a
  custom one, and to label fields the same way in every rendering. Field
  keys in journey files stay the English schema names.
- `journey.sh validate` suggests the field to use for an unknown key:
  `unknown field (not in schema): "waitingTime" — did you mean "waitTime"?`.
  It catches case and separator variants, small typos, near-misses of a
  registered custom field, and labels or synonyms from the language packs.

### Changed
- `journey.sh validate` rejects a step line whose key is not a field name at
  all, such as `- Wait time: 3 days` or `- 等待时间: 3 天`, and names the
  field it most likely means. These lines used to pass without being checked.
- The default palette is neutral: white paper, near-black ink, a grey scale
  between them, and one red reserved for the moment of truth. Emotion valence
  is drawn as a lightness ramp (hollow points for positive, solid for negative)
  instead of a green/red pair, and automation is a grey dashed line. The old
  warm dark seed with an orange accent is gone. The in-page **Dark** switch
  gives the neutral dark; `theme --preset midnight` keeps its own blue-black
  palette.
- Renderings open light. The in-page switch reads **Light · Dark · Paper ·
  Brand**, with Light selected; it used to open dark.
- Dark mode re-derives from the same neutral seed (zinc-950 paper, zinc-50
  ink, a lighter red), including `--brand-on-primary`, which the dark blocks
  did not set before.
- The `opportunity` marker is derived darker than the positive valence fill it
  shares a seed with, so a dashed opportunity border stays visible on a light
  fill.
- Templates take their typeface from the `--font` token instead of a
  hard-coded system stack, and the emotion-curve template draws a flat ink
  tint under the curve instead of a green-to-red gradient.
- Default type stack prefers Geist / Geist Mono when installed, falling back
  to the system faces; default radius is 6px.

## [0.1.2] - 2026-10-19

### Fixed
- `journey.sh commit … insert-milestone` logs the new milestone as the target
  and puts the anchor in the default note, so `audit --target <new-id>` shows
  the insert; it used to log the anchor. The block must start with a
  `## Milestone: <id>` line, a positional id that disagrees with the block is
  refused, and an id that already exists is refused with a message naming it.
- `journey.sh commit … register-field` refuses a name without a namespace
  prefix and suggests one (`urgency` → `team_urgency`). It used to register
  the name with a warning, but `validate` rejects any non-schema field without
  a `<scope>_` prefix, so the field could never be used. A bare prefix such as
  `team_` and names with spaces or other characters a field line cannot hold
  are refused too.

## [0.1.1] - 2026-10-11

### Fixed
- `journey.sh`: `new`, `commit` and `validate` no longer fail on Linux. The
  schema-mtime lookup tried BSD `stat -f` first, which GNU `stat` also accepts
  (as "filesystem status"), so the field-list cache path was corrupted and every
  field was rejected.
- `journey.sh validate` rejects a top-level `- _provenance:` line. It has to be
  indented under the field it annotates, and the error shows the correct form.
- `journey.sh query moment-no-evidence` now counts a source only when it sits on
  `momentOfTruth` itself (or the step has `metric`, `kpi` or `dropoffRate`). A
  source on an unrelated field, such as `emotionValence`, no longer hides a
  moment of truth that has no backing.
- `journey.sh audit` keeps records written in the same second in the order they
  were written; they used to be ordered by author, journey and operation.
- `journey.sh commit … insert-step` logs the new step as the target and puts the
  anchor in the default note, so `audit --target <new-id>` shows the insert.
  The block must now start with a `### Step: <id>` line, a positional id that
  disagrees with the block is refused, and an id that already exists is refused
  with a message naming it.

## [0.1.0] - 2026-10-11

First tagged release: a snapshot of the skill as it stood, with the mode
playbooks, schema and format references, the `journey.sh` data layer, the HTML
templates and renderings, and the examples.
