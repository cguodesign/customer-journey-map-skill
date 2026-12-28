# Upgrading

## From 0.3.0 to 0.4.0

Pull the new version (see "Update the skill" below). Journey files, changelogs and exit codes are the
same as in 0.3, so there is nothing to convert, and people on 0.3 and 0.4 can work on one journey.

- **Interactive maps look different by default.** The default is now the user journey map. Ask for
  "cards" to get the card grid.
- **Maps you already made stay as they are.** A rendering is one self-contained file. Running
  `journey.sh theme <file> --init` on an old one updates its colours and adds the font menu and icons;
  it does not change the layout. For that, make the map again.
- **If a script of yours names a template file:** `rendering/timeline.html` is now
  `rendering/duration-timeline.html`, and `wireframes/timeline-*.html` are gone.
- `theme --preset <name>` keeps working. The new spelling is `--color <name>`.

# Upgrading from 0.2.x to 0.3.0

0.3.0 makes writes safe when several agents, people or machines change the same journey,
and lets changelogs from two machines merge through git. Journey files keep their shape; the
changelog (`.journey/<name>.log`) has a new row format. The full list is in
[`CHANGELOG.md`](CHANGELOG.md).

## Who needs to do anything

- **You use the skill with an agent, and keep `.journey/` in git.** Update the skill, then
  commit `.journey/.gitattributes` the first time it appears. That's it. The agent already
  knows the new read-then-write steps from `SKILL.md`.
- **You write a tool or script that reads journey files or calls `scripts/journey.sh`.** Read
  the whole guide. In short: usage errors now exit 2, not 1; don't parse `.log` yourself;
  ignore `.journey/.tmp/` and `.journey/.locks/` in watchers; pass `--expect-block` when you
  write back a block you read.

## Update the skill

The skill is a git clone (see Quickstart in [`README.md`](README.md)). Pull in the folder
you cloned it into:

```bash
git -C <skill-dir> pull --ff-only
```

If you cloned once and symlinked the other location to it, pull once.

The script is still bash (it needs bash 3.2, the version macOS ships), not a POSIX `sh` script.

## What happens in an existing project

Nothing changes until the first write with 0.3. 0.2 journey files and logs keep working
unchanged: 0.3 reads them, `validate` passes them as before, and you don't need to convert
anything.

On the first write to a journey (`new` or any `commit` op):

- **`.journey/.gitattributes` is created** with the line `*.log merge=union`, unless an
  equivalent rule is already in effect. If the file exists without that line, the line is
  appended; nothing else in it is touched. **Commit this file.** Until it exists, `validate`
  prints a warning that logs appended on two machines will conflict when merged.
- **`format: 0.3` is added to the preamble**, right after `journey:`. A file without a
  `format:` key counts as format 0.2. The value only goes up when a write uses a newer word;
  it never goes down.
- **The changelog gets new rows.** Existing 0.2 rows stay in the file, untouched, and are read
  as history before the first new row. From then on only new (v2) rows are written. Adding
  `format:` changes the preamble, so that first write logs two rows: one for the block you
  wrote and one for `@preamble`.
- **`.journey/.tmp/` and `.journey/.locks/` are created**, each with a `.gitignore` of `*`, so
  git ignores them without changes to your own `.gitignore`. (`show-step` also creates
  `.journey/.tmp/`.)

`last-modified` is no longer rewritten on every write. `new` sets it to `created`; after that
only a person changes it. The changelog has the real write times.

## Behavior changes that can affect you

### Writes are locked

**What changed.** Every write takes a lock on that journey in `.journey/.locks/`, builds its
result from what it read under the lock, and checks the file again right before replacing it.
Two concurrent writes no longer lose one of them: the second waits.

- A write waits up to `JOURNEY_LOCK_TIMEOUT` seconds (default 10), then gives up with
  **exit 5** and writes nothing.
- A lock left by a crashed or suspended writer is detected and broken. The holder refreshes
  the lock at each step of a write; a lock is treated as alive while that refresh is under
  30 s old, or under 120 s old when the holder is on another machine or is still running on
  this one. A lock dir with no owner yet is treated as alive for 60 s. Breaking a lock prints
  `broke a stale lock on <name>` and adds a note to the log row; the dead lock is kept as
  `<name>.lock.dead.<token>` inside `.journey/.locks/`.
- If something that does not lock (an editor, `git pull`, an older version of the skill)
  changes the file while a write is in progress, the write stops with **exit 3** instead of
  overwriting it. If the lock was broken during the write, it stops with **exit 5**. Only a
  change landing in the last instant before the replace cannot be caught, so avoid editing a
  journey by hand while an agent writes it.

**What to do.** Nothing, unless a script calls journey.sh: treat exit 5 as "retry later", and
raise `JOURNEY_LOCK_TIMEOUT` if your writers queue up. Keep `.journey/` on a local disk or in a
git working tree; sync folders don't keep the lock working and are not supported.

### Writes are atomic

**What changed.** The new file is built in `.journey/.tmp/` (same file system as the journey)
and moved into place, so a reader never sees a half-written journey. Validation output is
also kept there instead of a fixed path under `/tmp`. Because the file is replaced, not
rewritten, each write gives `<name>.md` a new inode.

**What to do.** In file watchers, ignore `.journey/.tmp/` and `.journey/.locks/`; their
contents are short-lived and local. Watch `.journey/*.md` by path, and expect a rename or
create event on each write rather than an in-place modify. Re-open the path after a change
instead of keeping the old file open.

### The changelog format (log v2)

**What changed.** `.journey/<name>.log` rows are now 18 tab-separated columns, starting with
`v2`. Each write is an entry with an id and parent entries, so the log is a history graph that
survives git merges. A write is logged before the file is replaced, and an `abort` row
withdraws it if the write does not land. A change made outside journey.sh (a git merge, a hand
edit) is recorded on the next write as an `external` entry by `unknown`. `new` is logged as op
`new` on target `@preamble`.

**What to do.** Don't parse `.log` files yourself. Use the script:

- `journey.sh audit [--journey X] [--since DATE] [--author A] [--target T]` prints one line per
  entry, 0.2 and v2 alike: time, author, journey, op, target, note first (the 0.2 columns),
  then the v2 columns (empty for 0.2 rows). Entries withdrawn by an abort show status
  `aborted`; rows repeated by a git merge are shown once.
- `journey.sh verify-log <journey>` checks that the log reads as one history.

If a tool already reads the log directly, it must be updated: 0.2 rows started with a
timestamp; v2 rows start with `v2`, and the columns differ.

### Logs merge with `merge=union`; run `verify-log` after a merge

**What changed.** With `.journey/.gitattributes` committed, git merges a changelog changed on
two machines line by line instead of reporting a conflict. After such a merge the log has two
heads; the next write joins them with an `external` entry and prints a warning that lists the
writes on each side.

**What to do.** After `git pull` or `git merge` brings in changes to `.journey/`, run:

```bash
scripts/journey.sh verify-log <journey>
```

It prints `OK: …` with the number of entries and heads, plus a `WARN` for two heads or a file
changed outside journey.sh. These warnings are expected after a merge. Look at the merged
journey to check that both sides' changes are there. `verify-log` exits 1 if the log has
errors (for example conflict markers in the log itself).

If `validate` warns that the log is merged with something other than `union`, a rule with
higher precedence (for example in `.git/info/attributes`) overrides `.journey/.gitattributes`.

### Files with git conflict markers are rejected

**What changed.** Two people editing the same step on two machines still get a normal git
conflict in the journey file. In 0.2 a file with `<<<<<<<` / `=======` / `>>>>>>>` lines
passed `validate`, and a write on top kept the markers. Now `validate` reports each marker
line as an error (exit 1), and a write whose result still contains markers is refused (exit 1);
the journey file is left as it was.

**What to do.** Resolve the conflict in the file, then run `journey.sh validate <journey>` and
`journey.sh verify-log <journey>`.

### Files of a newer format

**What changed.** journey.sh compares the file's `format:` with the format it writes (0.3).
Versions compare as major, then minor, each as a whole number (0.10 is newer than 0.9).

| The file's format | `validate` | Writes |
|---|---|---|
| Newer major (first number higher) | Checks structure only; exit 6 | Refused, exit 6 |
| Same major, newer minor (second number higher) | Fields it doesn't know are warnings if they're already in the file | Allowed. Unknown fields are kept; `replace-step` puts them back if the new block leaves them out. An unknown field in a line the write adds is still an error |
| Same or older | Unknown fields are errors, as before | Normal |

**What to do.** Exit 6 means "update the skill"; don't try to write the file another way.
`show-step`, `search` and `query` still read it.

### Exit codes

Usage errors (missing arguments, unknown flags, ops or commands) now exit **2**; they used to
exit 1. A script that treated any non-zero exit as "invalid content" should tell them apart.
See the table below.

## For tool authors

### Exit codes

| Code | Meaning |
|---|---|
| 0 | OK |
| 1 | Invalid content or argument: the result would not validate, no such journey or step, `verify-log` found errors. Nothing written |
| 2 | Usage error: missing argument, unknown flag, op or command |
| 3 | Conflict: the file (`--expect`) or the target block (`--expect-block`) changed since it was read, or something that does not lock changed the file during the write. Nothing written |
| 4 | Reserved for an ambiguous address. Listed in the usage text; no command in 0.3.0 returns it yet, so a script can treat it like 1 |
| 5 | Lock timed out (after `JOURNEY_LOCK_TIMEOUT`, default 10 s) or was broken during the write. Nothing written |
| 6 | The file has a newer major format; read-only for this version. Nothing written |

A write stopped by a signal exits 130 (INT), 143 (TERM) or 129 (HUP).

"Nothing written" is about the journey file. Once it holds the lock, a write first records in
the log what it found (an earlier outside change, or a write that never landed), so the log
can gain a row even when the write is then refused.

### Read, then write back with `--expect-block`

If your tool shows a step, lets someone edit it, and writes it back, read it with
`show-step` and pass the block hash back on the write. The write is refused (exit 3) if that
step changed in the meantime. Writes by others to other steps don't conflict.

`show-step <journey> <id>` prints the file's rev, the block's hash, a blank line, then the
block. `<id>` is a step id, a milestone id, or `@preamble`:

```
rev: 759a62bf224ab6cf
block: 99b60f76d1852595

### Step: land
- persona: Sam
- description: Lands on the home page
```

A small save script, `save.sh <journey> <step> <block-hash> <block-file>`:

```bash
J="$JOURNEY_SH"   # path to scripts/journey.sh
"$J" commit "$1" replace-step "$2" --block-file "$4" \
  --expect-block "$3" --note "edited in review"
case $? in
  0) echo "saved" ;;
  3) echo "changed since it was read: run show-step again and merge" ;;
  5) echo "another writer holds the lock: retry later" ;;
  6) echo "needs a newer version of the skill: read-only" ;;
  *) echo "rejected: see the message above" ;;
esac
```

Used against a journey `signup` with a step `land`:

```console
$ hash=$("$JOURNEY_SH" show-step signup land | sed -n 's/^block: //p')
$ echo "$hash"
99b60f76d1852595
$ bash save.sh signup land "$hash" edited.md
committed replace-step land on signup — logged to ./.journey/signup.log
rev: a94b75520a5d4904
block: 90fc56c8d51734c0
saved
$ bash save.sh signup land "$hash" edited.md     # same, now stale, hash
journey.sh: conflict: land changed since it was read (block 90fc56c8d51734c0, not 99b60f76d1852595) — re-read it (show-step signup land) and retry; nothing written
changed since it was read: run show-step again and merge
```

Notes:

- Every successful write prints `rev:` (the file's new rev) and `block:` (the written block's
  new hash; `-` when the block was removed). Keep them if you write the same block again
  without re-reading.
- `--expect-block` works with `replace-step`, `remove-step` and `remove-milestone`. On an
  insert it is a usage error (exit 2): there is no block to expect yet. Use
  `--expect <rev>` instead when the whole file must be unchanged.
- Both flags are optional. Without them a write still takes the lock and can't lose another
  write, but it doesn't know whether the block changed since your tool showed it.
- A rev and a block hash are the first 16 hex digits of a sha256. Compare them as strings;
  don't compute them yourself.

### What to watch and what to ignore in `.journey/`

| Path | What it is | Watch? |
|---|---|---|
| `<name>.md` | The journey. Replaced atomically on each write | Yes, by path |
| `<name>.log` | The changelog. Appended on each write | Only as a "something changed" signal; read it with `audit` |
| `.gitattributes` | `*.log merge=union`. Commit it | No |
| `.tmp/` | Write candidates and scratch files. Local, ignored by git | No, ignore it |
| `.locks/` | Lock dirs (`<name>.lock`, `<name>.lock.break`, `<name>.lock.dead.<token>`). Local, ignored by git | No, ignore it |

journey.sh also keeps a per-user cache (field table, a random machine id) in
`$XDG_CACHE_HOME/journey-skill` (`~/.cache/journey-skill` when that is unset). It is
not part of the dataset.

## Rolling back to 0.2

Check out a 0.2 release of the skill in the folder you cloned it into. What happens with
journeys that 0.3 already wrote:

- **Journey files still work.** 0.2 `validate`, `search`, `query` and `commit` accept a file
  with `format: 0.3`; a 0.2 write keeps the `format:` line.
- **0.2's `audit` cannot read the new log rows.** It prints v2 rows as raw lines, unparsed,
  and its `--author` / `--target` / `--since` filters read the wrong columns for them, so
  filtering by author drops every v2 row.
- **0.2 doesn't lock and doesn't log v2 rows.** It appends 0.2 rows to the log and stamps
  `last-modified` again. If you move to 0.3 later, the next 0.3 write records the 0.2 changes
  as an `external` entry, and `audit` shows the 0.2 rows alongside the rest.
- `.journey/.gitattributes`, `.journey/.tmp/` and `.journey/.locks/` are left alone by 0.2.
  Keep `.gitattributes` committed if anyone still uses 0.3.
