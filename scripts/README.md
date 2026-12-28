# scripts/ — the deterministic toolbelt

One bash dispatcher, **`journey.sh <cmd>`**, in bash + awk/grep/sed — no
Python/Node, so it runs in any agent's shell (Claude Code, Codex, …). It needs bash 3.2
(the one macOS ships; it uses arrays and `shopt`, so not a plain POSIX `sh`) and runs on
both the BSD userland of macOS and GNU/Linux. The design rationale and decisions are
summarized below.

**Principle:** the LLM decides *what*; these
scripts enforce *how* — placement, validation, logging, search. Generative/judgment work
stays with the model; mechanical/correctness work is deterministic here.

## Commands — build order

| # | `journey.sh …` | Does | Status |
|---|----------------|------|--------|
| 1 | `commit` | Block-level node CRUD (`insert`/`replace`/`remove` a step or milestone by id) → place + validate + log. **The write path.** | ✅ built + tested |
| 2 | `validate` | Well-formed file + field names ∈ schema (field list awk-extracted from `references/journey.schema.md`). An unknown key gets `did you mean` with the closest field: a case or separator variant, a small typo, or a label or synonym from `references/i18n/*.md`. Called by `commit`; also standalone. | ✅ built + tested |
| 3 | `query` / `search` / `audit` | Filter/search across `./.journey/*.md`; `audit` reads the changelogs. | ✅ built + tested |
| 4 | `theme` | Install the token layer inside a rendering; set its colour (`--color`, or seed flags) and its font (`--font`) independently; pins `data-theme` and writes the selector the specificity rules demand. `--init` also writes the icons in, the user's own from `.journey/icons/` first, redrawn from a whitelist of shapes. | ✅ built + tested |
| 5 | `show-step` / `verify-log` | `show-step` prints a block with its hash and the file's rev (to pass back as `--expect-block` / `--expect`); `verify-log` checks a changelog reads as one history. | ✅ built + tested |
| 6 | `render` | LLM picks mode/params; a fill step produces HTML. Lower priority (LLM does it today). | ⬜ stays LLM-side (no command) |

Plus: `register-field` (commit op — registers a custom field in the preamble), and
`whoami` / `set-author` (change-attribution identity, stored per-user, never in the dataset).

### Why `theme` is a script and not a prompt

Colour in a rendering is two jobs. Choosing the palette is judgment — the model's, or the
user's brand book. *Installing* it is mechanism, and the mechanism has a trap in it: the
token file's dark blocks are selected by `:root:not([data-theme="light"])`, which
out-specifies the bare `:root` an author would naturally write, so a hand-written brand
override silently does nothing for readers on dark — and a hand-written **dark** override
loses even after pinning `data-theme="dark"`, because `:root[data-theme="dark"]` outranks
it too. The command reads the mode off the surface colour and emits the selector that
wins. That is exactly the split this toolbelt exists for.

Tests: a regression suite (not shipped in this repo) covers validate / CRUD /
provenance-preserving replace / query / search / audit / author identity / custom-field
registration / theme / locking and concurrent writers / the changelog graph / format
versions, and runs on both macOS (BSD) and Linux (GNU) userlands.

### Deviations from the original design (be honest about the ceiling)
- **Linear `next:` regeneration is deferred, not automatic.** Auto-rewriting `next:` from
  document order corrupts branchy maps (failure steps, exit points). The LLM composes the
  correct `next:` in the block it hands to `commit`; `commit` does not touch links. (phase 2)
- **One gap a shell script cannot close.** A writer that does not lock (an editor, `git pull`)
  is caught if it changes the file while a write is in progress — except in the instant
  between the last check and the final `mv` (one file test). A change landing exactly there
  is overwritten. Keep `.journey/` on a local disk or in a git working tree; network file
  systems and sync folders (iCloud Drive, Dropbox) do not keep the lock's guarantees and are
  not supported.
- **Merged edits are not yet checked block by block.** When git merges writes from two
  machines, the next write records the merge (an `external` entry with both heads as parents)
  and warns; it does not yet verify that every block kept both sides' changes.
- **Provenance-preserving `replace` is top-level only.** Unchanged top-level field values keep
  their `_provenance`; nested provenance (under `backstage:` etc.) is the LLM's to reproduce.

## Key decisions

- **Ids** are stable semantic slugs; display numbers are render-time. Insert is positioned
  by `--after <id>` / `--before <id>`, never by index.
- **Document order is authoritative** for placement. `commit` puts the block where
  `--after` / `--before` says and leaves every `next:` as written; the caller's block
  carries its own links, and `validate` rejects one that points at a step that does not exist.
- **`replace` diffs** the new block against the old to preserve provenance on untouched
  fields (no clobber). In a file of a newer minor format it also keeps fields it does not
  know (see `references/journey.format.md` › Format versioning).
- **Only the written block is tidied**; every other block stays byte for byte as it was.

### The write path

Every write — `new` and every `commit` op — takes the same steps:

1. **Lock**: `mkdir .journey/.locks/<name>.lock`, then an `owner.<token>` file in it (token,
   pid, process start time, machine id). Wait up to `JOURNEY_LOCK_TIMEOUT` (10 s), then exit 5.
   The holder touches its owner file at each step. A lock is alive while that heartbeat is
   under 30 s old, or under 120 s old with the holder on another machine or still running here
   (same pid and start time); an empty lock dir is fresh for 60 s. Breaking a dead lock is
   serialized through `<name>.lock.break`; the dead lock is kept as `<name>.lock.dead.<token>`.
2. **Snapshot**: the journey is read once, under the lock; the op builds from that copy.
   `--expect <rev>` / `--expect-block <hash>` are checked against it (exit 3 on a mismatch).
3. **Reconcile the changelog** (below).
4. **Build** the result in `.journey/.tmp/<name>.<entry_id>` (same file system as the
   journey, so the final `mv` is atomic), set `format`, and **validate** it (output also in
   `.journey/.tmp/`). Invalid → exit 1, nothing written.
5. **Log first**: append the changelog rows.
6. **Re-check** the file's rev (changed by a writer that does not lock → an `abort` row,
   exit 3), then our owner file (lock broken → an `abort` row, exit 5).
7. **`mv`** the result into place; **unlock** by removing only our own owner file.

`.journey/.locks/` and `.journey/.tmp/` carry a `.gitignore` of `*`. `.journey/.gitattributes`
gets `*.log merge=union` (checked with `git check-attr`), so changelogs appended on two
machines merge without conflicts.

Exit codes: 0 ok · 1 invalid content or argument · 2 usage · 3 conflict (the file or target
block changed) · 4 ambiguous address · 5 lock timed out or broken · 6 the file needs a newer
journey.sh (read-only here).

### The changelog

Per-journey sidecar `./.journey/<name>.log`, written only by the write path. One TSV row per
changed block, 18 columns:

`v2 · entry_id · parents · status (ok|abort) · time (UTC) · author · machine · skill version ·
format · journey · op · target · block_before · block_after · file_before · file_after ·
batch_id · note`

- `entry_id` is `<UTC time>-<machine id>-<random>`; the machine id is random, kept in the
  per-user cache dir, never the hostname. `parents` are entry ids, so history is a graph of
  entries: a **head** is an `ok` entry no other entry names as parent and no `abort` row
  withdraws. `file_before` / `file_after` are the file's rev (sha256, 16 hex) before and after;
  `block_before` / `block_after` are the target block's hash.
- A write that changes several blocks (`remove-milestone` and its steps; the first write that
  adds `format`) logs one row per block, sharing a `batch_id`; `@preamble` names the preamble.
- Before writing, the log must have one head matching the file. A write that was logged but
  never landed (its temp file is still in `.journey/.tmp/`) gets an `abort` row; any other
  difference (git merge, a hand edit, an older version) is recorded as an `external` entry by
  `unknown`; several heads (a git merge of two machines' writes) are joined by one `external`
  entry.
- Rows repeated by git (cherry-pick, then merge) are read once. Rows that do not start with
  `v2` are 0.2 rows (`time · author · journey · op · target · note`); `audit` shows both,
  0.2 columns first. Later versions only add columns at the end.

## Efficiency

Edits become **O(change), not O(file)** — the model emits one block + an op instead of
re-writing the file. `query` reads the markdown live (no index) until portfolio scale
demands one. Scripts run in milliseconds; they exist to move mechanical work off the
expensive/slow model.
