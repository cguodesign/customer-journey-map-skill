#!/usr/bin/env bash
#
# journey.sh — the deterministic toolbelt for the Journey Skill.
#
# One bash dispatcher (bash 3.2 + awk/grep/sed, no Python/Node) that does the
# mechanical work the LLM should not: place, validate, log, query. The LLM decides
# *what* (composes node blocks, writes prose); this script enforces *how*
# (placement, validation, logging, search). See scripts/README.md for the design.
#
# Commands:
#   validate <journey>                 well-formed + field names ∈ schema
#   commit   <journey> <op> [args]     block-level node CRUD → place + validate + log
#   query    '<filter>'                structured filters across the dataset
#   search   <text>                    free-text search with step context
#   audit    [filters]                 read the changelogs (who / what / when)
#   show-step <journey> <id>           a block, its hash and the file rev
#   verify-log <journey>               check a changelog reads as one history
#   help                               this message
#
set -euo pipefail

# ---------------------------------------------------------------------------
# Paths & config
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

# The shared dataset. Override with JOURNEY_DIR for tests / shared storage.
JOURNEY_DIR="${JOURNEY_DIR:-./.journey}"

# The schema the validator derives its field vocabulary from. Shipped beside the
# script under references/; override with JOURNEY_SCHEMA.
JOURNEY_SCHEMA="${JOURNEY_SCHEMA:-$SCRIPT_DIR/../references/journey.schema.md}"

# Language packs (references/i18n/<lang>.md): localized labels and synonyms per
# field. validate reads them to suggest the schema name for a localized key.
JOURNEY_I18N_DIR="${JOURNEY_I18N_DIR:-$SCRIPT_DIR/../references/i18n}"

# Per-user cache (field table, machine id): $XDG_CACHE_HOME/journey-skill, mode 700.
# Never a shared /tmp path: on a multi-user machine another user could pre-create
# it, and its permissions would block everyone but the first user.
_cache_root() {
  local d="${XDG_CACHE_HOME:-$HOME/.cache}/journey-skill"
  [ -d "$d" ] || ( umask 077; mkdir -p "$d" )
  chmod 700 "$d" 2>/dev/null || true
  printf "%s" "$d"
}

JOURNEY_SKILL_VERSION="0.3.0"
JOURNEY_FORMAT_SUPPORTED="0.3"   # the newest journey format this script writes

die()       { printf 'journey.sh: %s\n' "$*" >&2; exit 1; }   # invalid content / bad argument
usage_die() { printf 'journey.sh: %s\n' "$*" >&2; exit 2; }   # usage error
fail()      { local c="$1"; shift; printf 'journey.sh: %s\n' "$*" >&2; exit "$c"; }
MID=""

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# Resolve a journey name (with or without .md) to a file path under JOURNEY_DIR.
_journey_file() {
  local name="$1" f
  name="${name%.md}"
  f="$JOURNEY_DIR/$name.md"
  [ -f "$f" ] || die "no such journey: $name ($f)"
  printf '%s' "$f"
}

# Where the per-user saved author lives. MUST be per-machine (home config), never
# inside the shared ./.journey/ dataset — otherwise shared data would collide on a
# single author and attribution would be wrong. Override with JOURNEY_AUTHOR_FILE.
_author_file() {
  printf '%s' "${JOURNEY_AUTHOR_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/journey-skill/author}"
}

# Resolve author + its source. Precedence: saved config > git > OS-user fallback.
# (An explicit --author flag overrides all of this, handled at the call site.)
# Prints "<name>\t<source>".
_resolve_author() {
  local cf saved g
  cf="$(_author_file)"
  if [ -f "$cf" ]; then
    saved="$(awk 'NF{print; exit}' "$cf")"
    [ -n "$saved" ] && { printf '%s\tsaved' "$saved"; return; }
  fi
  g="$(git config user.name 2>/dev/null || true)"
  [ -n "$g" ] && { printf '%s\tgit' "$g"; return; }
  printf '%s\tfallback' "${USER:-unknown}"
}
_default_author() { _resolve_author | cut -f1; }

_now_utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }
_today_utc() { date -u +%Y-%m-%d; }

# Extract the field vocabulary from the schema (cached per schema content). A field name is
# any first-column table cell wrapped entirely in backticks, not ending in `_`
# (those are custom-field namespace prefixes, not fields).
_field_list() {
  [ -f "$JOURNEY_SCHEMA" ] || die "schema not found: $JOURNEY_SCHEMA"
  local key cache dir
  # Key on the schema's path, size and content (cksum: CRC + byte count), not its
  # mtime: two copies of different schema versions can share an mtime, and would
  # then read each other's field table.
  key="$( { printf '%s\n' "$JOURNEY_SCHEMA"; cksum < "$JOURNEY_SCHEMA"; } | cksum | tr ' ' '-')"
  dir="$(_cache_root)/fields"
  cache="$dir/fields2-$key.txt"   # fields2: name + since
  if [ ! -f "$cache" ]; then
    mkdir -p "$dir"
    # one line per word: <name> TAB <since> (the table's Since column; 0.1 when
    # a table has none)
    awk -F'|' '
      !/^\|/ { sc = 0; next }
      { for (i = 2; i < NF; i++) { h = $i; gsub(/^[ \t]+|[ \t]+$/, "", h); if (h == "Since") { sc = i; next } } }
      {
        c=$2; gsub(/^[ \t]+|[ \t]+$/,"",c)
        if (c ~ /^`[^`]+`$/) {
          name=c; gsub(/`/,"",name); if (name ~ /_$/) next
          s = ""; if (sc) { s = $sc; gsub(/^[ \t]+|[ \t]+$/, "", s) }
          if (!(name in S) || S[name] == "") S[name] = s
        }
      }
      END { for (n in S) printf "%s\t%s\n", n, (S[n] != "" ? S[n] : "0.1") }' "$JOURNEY_SCHEMA" | sort > "$cache.$$"
    mv -f "$cache.$$" "$cache"
  fi
  printf '%s' "$cache"
}

# ---------------------------------------------------------------------------
# validate
# ---------------------------------------------------------------------------
# Validate a journey file. Args: <file> <display-name> <quiet:0|1>.
# Structural validity + field-name vocabulary (+ registered custom fields) +
# provenance notation + id rules + cross-ref integrity.
# Exit 0 = OK (prints summary unless quiet), 1 = errors (always printed).
_validate_path() {
  local f="$1" disp="$2" quiet="$3" old="${4:-}" fields packs
  fields="$(_field_list)"
  shopt -s nullglob
  packs=("$JOURNEY_I18N_DIR"/*.md)
  shopt -u nullglob
  LC_ALL=C awk -v FNAME="$disp" -v quiet="$quiet" -v VF="$fields" -v JF="$f" -v OF="$old" -v S="$JOURNEY_FORMAT_SUPPORTED" '
    FILENAME==VF { if ($0!="") { split($0,X,"\t"); vocab[X[1]]=1; since[X[1]]=X[2]; vnorm[norm(X[1])]=X[1] } next }
    # the file before this write (the snapshot a commit read): which lines each block
    # already had. A line is "new" when its block did not have it.
    OF!="" && FILENAME==OF {
      if ($0 ~ /^## Milestone:/) { k=$0; sub(/^## Milestone:[ \t]*/,"",k); sub(/[ \t]+$/,"",k); ob="M:" k; oc[ob]++; if (oc[ob]>1) ob=ob "#" oc[ob] }
      else if ($0 ~ /^### Step:/) { k=$0; sub(/^### Step:[ \t]*/,"",k); sub(/[ \t]+$/,"",k); ob="S:" k; oc[ob]++; if (oc[ob]>1) ob=ob "#" oc[ob] }
      if (ob!="") oldl[ob SUBSEP $0]=1
      next
    }
    # language-pack rows: | `field` | Label | synonym, synonym |
    FILENAME!=JF {
      if ($0 !~ /^\|[ \t]*`[^`]+`[ \t]*\|/) next
      nf=split($0,C,"|"); fld=C[2]; gsub(/[ \t`]/,"",fld)
      if (!(fld in vocab)) next
      terms=C[3] "," C[4]
      nt=split(terms,T,/,|，|、/)
      for (i=1;i<=nt;i++) { t=norm(T[i]); if (t!="" && !(t in term)) term[t]=fld }
      next
    }

    function add(l,m){ NE++; EL[NE]=l; EM[NE]=m }
    function warn(l,m){ NW++; WL[NW]=l; WM[NW]=m }
    function isnew(){ return (OF!="" && !((ck SUBSEP $0) in oldl)) }
    # versions compare as <major>.<minor>, each part a whole number (0.10 > 0.9)
    function vcmp(a,b,  A,B){ split(a,A,"."); split(b,B,"."); if (A[1]+0!=B[1]+0) return (A[1]+0<B[1]+0)?-1:1; if (A[2]+0!=B[2]+0) return (A[2]+0<B[2]+0)?-1:1; return 0 }
    # the format the words in the file need: the highest Since among them
    function need(v){ if (v!="" && (REQ=="" || vcmp(v,REQ)>0)) REQ=v }
    BEGIN { split("next previous recoveryPath branchCondition parallelPath",LF," "); for (i in LF) linkf[LF[i]]=1 }
    # normalized form for lookups: ASCII lowercase, no spaces/_/-/./apostrophes
    function norm(s){ s=tolower(s); gsub(/[ \t_.\047-]/,"",s); gsub(/’/,"",s); return s }
    function lev(a,b,   la,lb,i,j,c,d,P,Q){
      la=length(a); lb=length(b)
      for (j=0;j<=lb;j++) P[j]=j
      for (i=1;i<=la;i++) {
        Q[0]=i
        for (j=1;j<=lb;j++) {
          c=(substr(a,i,1)==substr(b,j,1))?0:1
          d=P[j]+1; if (Q[j-1]+1<d) d=Q[j-1]+1; if (P[j-1]+c<d) d=P[j-1]+c
          Q[j]=d
        }
        for (j=0;j<=lb;j++) P[j]=Q[j]
      }
      return P[lb]
    }
    # closest schema (or registered custom) field for a name that is not one
    function suggest(k,   n,best,bd,lim,c,d,lc){
      n=norm(k)
      if (n=="") return ""
      if (n in vnorm) return vnorm[n]
      if (n in term)  return term[n]
      if (k !~ /^[A-Za-z0-9 _.\047-]+$/) return ""
      lim=(length(n)<=4)?1:((length(n)<=8)?2:3)
      bd=lim+1; best=""
      for (c in vnorm) {
        if (length(c)-length(n)>lim || length(n)-length(c)>lim) continue
        d=lev(n,c); if (d<bd || (d==bd && vnorm[c]<best)) { bd=d; best=vnorm[c] }
      }
      for (c in reg) {
        lc=tolower(c)
        if (length(lc)-length(n)>lim || length(n)-length(lc)>lim) continue
        d=lev(n,lc); if (d<bd || (d==bd && c<best)) { bd=d; best=c }
      }
      return best
    }
    function dym(k,   s){ s=suggest(k); return (s=="" || s==k) ? "" : " — did you mean \"" s "\"?" }
    function flush(){
      if (ctx=="milestone") {
        if (!hT) add(bl,"milestone \"" cid "\": missing required field: title")
        if (!hD) add(bl,"milestone \"" cid "\": missing required field: description")
      } else if (ctx=="step") {
        if (!hP) add(bl,"step \"" cid "\": missing required field: persona")
        if (!hD) add(bl,"step \"" cid "\": missing required field: description")
      }
    }

    # a git merge left this file half-merged: it is not a journey until resolved
    /^(<<<<<<<|>>>>>>>|\|\|\|\|\|\|\|)( |$)/ || $0=="=======" {
      add(FNR,"git conflict marker: resolve the merge in this file first (then validate and verify-log)"); next
    }
    {
      # --- preamble fence tracking ---
      if ($0=="---") {
        fc++
        if (fc==2) {
          if (!p_j) add(1,"preamble missing required key: journey")
          if (!p_c) add(1,"preamble missing required key: created")
          if (!p_l) add(1,"preamble missing required key: last-modified")
          if (!p_p) add(1,"preamble missing required key: personas")
          # F (the format of the file) against S (what this script supports):
          # a newer major is read-only; a newer minor may hold words we do not know
          F = hasf ? fv : "0.2"; split(F,FA,"."); split(S,SA,".")
          if (F ~ /^[0-9]+\.[0-9]+$/) {
            if (FA[1]+0 > SA[1]+0) newmaj=1
            else if (FA[1]+0 == SA[1]+0 && FA[2]+0 > SA[2]+0) newmin=1
          }
          ctx=""; incf=0
        }
        next
      }
      if (fc<2) {
        # collect registered custom fields from the custom-fields: block
        if ($0 ~ /^custom-fields:/) { incf=1; next }
        if (incf) {
          if ($0 ~ /^[ \t]+-/) { cn=$0; sub(/^[ \t]+-[ \t]*/,"",cn); sub(/:.*/,"",cn); gsub(/[ \t]/,"",cn); if (cn!="") reg[cn]=1; next }
          else incf=0
        }
        if ($0 ~ /^journey:/)       p_j=1
        if ($0 ~ /^created:/)       p_c=1
        if ($0 ~ /^last-modified:/) p_l=1
        if ($0 ~ /^personas:/)      p_p=1
        if ($0 ~ /^format:/) { fv=$0; sub(/^format:[ \t]*/,"",fv); sub(/[ \t]+$/,"",fv); hasf=1; fl=FNR }
        if (match($0,/^[a-z][a-zA-Z0-9-]*:/)) { pk=substr($0,1,RLENGTH-1); if (pk in vocab) need(since[pk]) }
        next
      }

      # --- milestone header ---
      if ($0 ~ /^## Milestone:/) {
        flush()
        ctx="milestone"; bl=FNR; hT=0; hD=0; lk=""
        id=$0; sub(/^## Milestone:[ \t]*/,"",id); gsub(/[ \t]+$/,"",id); cid=id
        ck="M:" id; cc[ck]++; if (cc[ck]>1) ck=ck "#" cc[ck]
        if (id !~ /^[a-z0-9]+(-[a-z0-9]+)*$/) add(FNR,"milestone id not kebab-case: \"" id "\"")
        if (id in mseen) add(FNR,"duplicate milestone id: \"" id "\""); mseen[id]=1
        next
      }
      # --- step header ---
      if ($0 ~ /^### Step:/) {
        flush()
        ctx="step"; bl=FNR; hP=0; hD=0; lk=""
        id=$0; sub(/^### Step:[ \t]*/,"",id); gsub(/[ \t]+$/,"",id); cid=id
        ck="S:" id; cc[ck]++; if (cc[ck]>1) ck=ck "#" cc[ck]
        if (id !~ /^[a-z0-9]+(-[a-z0-9]+)*$/) add(FNR,"step id not kebab-case: \"" id "\"")
        if (id in sseen) add(FNR,"duplicate step id: \"" id "\""); sseen[id]=1
        next
      }

      # --- provenance notation (indented under the field it annotates) ---
      if ($0 ~ /_provenance:/) {
        if ($0 ~ /^- _provenance:/) add(FNR,"_provenance must be indented under the field it annotates (\"  - _provenance: ...\")")
        pv=$0; sub(/^.*_provenance:[ \t]*/,"",pv); gsub(/[ \t]+$/,"",pv)
        if (pv ~ /^user-modified, [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) {}
        else if (pv ~ /^source:[ \t]*.+/) {}
        else if (pv ~ /^auto-composite$/) {}
        else add(FNR,"malformed _provenance: \"" pv "\"")
        next
      }

      # --- top-level field line within a milestone/step ---
      if ($0 ~ /^- [a-zA-Z][a-zA-Z0-9_-]*:/) {
        fname=$0; sub(/^- /,"",fname); sub(/:.*/,"",fname)
        if (fname in vocab) need(since[fname])
        if (ctx=="milestone") {
          if (fname=="title") hT=1
          if (fname=="description") hD=1
        } else if (ctx=="step") {
          if (fname=="persona") hP=1
          if (fname=="description") hD=1
          if (!(fname in vocab) && !newmaj) {
            if (fname ~ /_/) {
              if (!(fname in reg))
                add(FNR,"custom field not registered in preamble: \"" fname "\"" dym(fname) " — run: journey.sh commit <journey> register-field " fname " \"<description>\"")
            } else if (newmin && !isnew()) {
              # a newer minor format may have added it: keep it, say so (no
              # did-you-mean: suggestions on every warning cost too much)
              warn(FNR,"field not known to this journey.sh: \"" fname "\" (the file is format " F ", newer than " S "; kept as it is)")
            } else {
              add(FNR,"unknown field (not in schema): \"" fname "\"" dym(fname) (newmin ? " — a line this write adds may only use words this journey.sh knows (format " S ")" : " — if user-confirmed, register it as a custom field with a namespace prefix (e.g. team_" fname ") via register-field"))
            }
          }
        }
      }
      # --- a step line keyed by something that is not a field name at all
      #     (a localized label, words with spaces): "- 等待时间: …", "- Wait time: …"
      else if (ctx=="step" && !newmaj && $0 ~ /^- [^ ]/) {
        p=index($0,":"); q=index($0,"：")
        if (q>0 && (p==0 || q<p)) p=q
        if (p>3) {
          key=substr($0,3,p-3); gsub(/[ \t]+$/,"",key)
          if (key!="" && length(key)<=60 && key !~ /[`"*()[]/ && index(key,"]")==0 && index(key,"→")==0) {
            s=suggest(key)
            if (s!="") add(FNR,"field key is not a schema field name: \"" key "\" — did you mean \"" s "\"? (keys stay the English schema names; labels are for display)")
            else       add(FNR,"field key is not a schema field name: \"" key "\" — keys stay the English schema names; look the word up in references/i18n/<lang>.md, or register a custom field")
          }
        }
      }

      # --- collect cross-references (→ step-id) ---
      # Only link fields carry step references; elsewhere → is prose
      # ("emotion: Confusion → overwhelm"). In next/previous every target is a
      # step id. In the other link fields a target counts when it is
      # hyphenated, ends the value, or is followed by , ; . ) or " (" — so
      # "branchCondition: If paid → happy path" stays prose.
      if (match($0,/^[ \t]*- [A-Za-z][A-Za-z0-9_-]*:/)) { lk=substr($0,1,RLENGTH); sub(/^[ \t]*- /,"",lk); sub(/:$/,"",lk) }
      if (index($0,"→")>0 && (lk in linkf)) {
        n=split($0,P,"→")
        for (i=2;i<=n;i++) {
          t=P[i]; sub(/^[ \t]+/,"",t)
          if (match(t,/^[a-z0-9]+(-[a-z0-9]+)*/)) {
            tok=substr(t,1,RLENGTH); rest=substr(t,RLENGTH+1)
            if (lk=="next" || lk=="previous" || index(tok,"-")>0 || rest ~ /^[ \t]*$/ || rest ~ /^[,;.)]/ || rest ~ /^[ \t]+\(/) {
              NR2++; RT[NR2]=tok; RL[NR2]=FNR
            }
          }
        }
      }
    }

    END {
      flush()
      for (i=1;i<=NR2;i++) if (!(RT[i] in sseen)) add(RL[i],"dangling cross-ref: → " RT[i] " (no such step)")
      ns=0; for (k in sseen) ns++
      nm=0; for (k in mseen) nm++
      # the format key: <major>.<minor>, and no older than the words need
      F = hasf ? fv : "0.2"
      if (hasf && fv !~ /^[0-9]+\.[0-9]+$/) add(fl, "format must be <major>.<minor> (e.g. 0.3): \"" fv "\"")
      else if (!newmaj && REQ!="" && vcmp(F,REQ)<0) add(hasf?fl:1, "format " F " is older than the words in this file need (" REQ "); any journey.sh write sets it")
      # one record per message, keyed by line then by the order found; sort(1)
      # puts them in line order (an in-awk sort is O(N^2) on a big file)
      if (!quiet) for (i=1;i<=NW;i++) printf "%d\t%d\tWARN %s:%d: %s\n", WL[i], NE+i, FNAME, WL[i], WM[i]
      if (NE==0 && newmaj) {
        if (!quiet) printf "0\t0\tREAD-ONLY: %s is format %s; this journey.sh reads it but writes only up to format %s — update the skill to change it (%d steps, %d milestones; structure checked, words not)\n", FNAME, F, S, ns, nm
        exit 6
      }
      if (NE==0) { if (!quiet) printf "0\t0\tOK: %s (%d steps, %d milestones%s)\n", FNAME, ns, nm, (NW ? ", " NW " warning(s)" : ""); exit 0 }
      for (i=1;i<=NE;i++) printf "%d\t%d\tERROR %s:%d: %s\n", EL[i], i, FNAME, EL[i], EM[i]
      if (!quiet) printf "999999999\t0\tFAILED: %d error(s)\n", NE
      exit 1
    }
  ' "$fields" ${old:+"$old"} ${packs[@]+"${packs[@]}"} "$f" | sort -t "$(printf '\t')" -k1,1n -k2,2n | cut -f3-
}

cmd_validate() {
  [ $# -ge 1 ] || usage_die "usage: journey.sh validate <journey>"
  local f attr name="${1%.md}"; f="$(_journey_file "$1")"
  # inside git: is the log merged with merge=union? (a warning, not an error)
  attr="$(_log_merge_attr "$name")"
  case "$attr" in
    ''|union) ;;
    unspecified) printf 'WARN %s: git has no merge=union rule for .journey/%s.log yet: logs appended on two machines will conflict when merged (the next write adds .journey/.gitattributes)\n' "$name" "$name";;
    *) printf 'WARN %s: git merges .journey/%s.log with merge=%s, not union: logs appended on two machines will conflict when merged (a rule with higher precedence, e.g. in .git/info/attributes, overrides .journey/.gitattributes)\n' "$name" "$name" "$attr";;
  esac
  _validate_path "$f" "$1" 0
}

# ---------------------------------------------------------------------------
# The write path — every write (new, every commit op) goes through it
# ---------------------------------------------------------------------------
#   1. lock      mkdir .journey/.locks/<name>.lock, then owner.<token> inside it
#   2. snapshot  read the journey once, after locking; every op builds from it
#   3. build     candidate in .journey/.tmp/<name>.<entry_id> (same filesystem)
#   4. validate  output also under .journey/.tmp
#   5. re-check  the file's rev, then our owner file, right before the mv
#   6. mv        atomic replace (same filesystem)
#   7. unlock    remove our owner file only, then rmdir the lock dir
#
# Exit codes: 0 ok · 1 invalid content or bad argument · 2 usage · 3 conflict
# (the file or target block changed) · 4 ambiguous address · 5 lock timed out or
# was broken · 6 the file needs a newer journey.sh (read-only here).

# Lock protocol (shared by every 0.3+ writer; do not change within a major):
#   heartbeat  the holder touches its owner file at each phase
#   alive      heartbeat ≤ 30 s old; or ≤ 120 s old and the holder is on another
#              machine, or on this one with its pid still running and started
#              at the time the owner file records
#   no owner   (between mkdir and the owner file) a fresh lock until the lock
#              dir itself is 60 s old
#   breaking   serialized by mkdir <name>.lock.break; the breaker re-reads the
#              owner inside it and renames the dead lock to .lock.dead.<token>
LOCK_HEARTBEAT_FRESH=30
LOCK_HEARTBEAT_DEAD=120
LOCK_NO_OWNER_GRACE=60
LOCK_BREAK_STALE=30
LOCK_DIR="" LOCK_OWNER="" LOCK_TOKEN="" LOCK_BROKE=""

# A dir the dataset owns but git must not track.
_ignored_dir() {
  [ -d "$1" ] || mkdir -p "$1"
  [ -f "$1/.gitignore" ] || printf '*\n' > "$1/.gitignore"
}

# <n> random bytes as hex, from /dev/urandom (awk's srand() is seeded by the
# second, so two runs in the same second would agree).
_rand_hex() { od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'; }

# sha256 of each file, first 16 hex digits, one line per file in argument order.
# One process for all files: a hash process costs ~10 ms.
_SHA=""
_hash_files() {
  if [ -z "$_SHA" ]; then
    if command -v sha256sum >/dev/null 2>&1; then _SHA="sha256sum"; else _SHA="shasum -a 256"; fi
  fi
  $_SHA "$@" | awk '{ h=$1; sub(/^\\/,"",h); print substr(h,1,16) }'
}

# mtime in epoch seconds, or nothing if the file is gone. The stat flavour is
# detected once: falling back from GNU `stat -c` to `stat -f` on a file that
# just vanished would run GNU's *filesystem* stat and print several lines.
_STAT=""
_mtime() {
  local m
  if [ -z "$_STAT" ]; then if stat -c %Y / >/dev/null 2>&1; then _STAT=gnu; else _STAT=bsd; fi; fi
  if [ "$_STAT" = gnu ]; then m="$(stat -c %Y "$1" 2>/dev/null || true)"; else m="$(stat -f %m "$1" 2>/dev/null || true)"; fi
  case "$m" in ''|*[!0-9]*) return 0;; esac
  printf '%s' "$m"
}

# Start time of a process, or empty if it is not running. ps first; /proc when
# ps is not installed (slim containers).
_proc_start() {
  if command -v ps >/dev/null 2>&1; then
    LC_ALL=C ps -p "$1" -o lstart= 2>/dev/null | sed 's/^ *//; s/ *$//' || true
  elif [ -r "/proc/$1/stat" ]; then
    awk '{ sub(/^.*\) /,""); print $20 }' "/proc/$1/stat" 2>/dev/null || true
  fi
}

# This machine's id: random, generated once, kept in the per-user cache dir (not
# ~/.config, which dotfiles often sync to every machine). Never the hostname. A
# local-only fingerprint of the hardware/OS id is stored beside it; when it no
# longer matches (the cache dir was copied to another machine) a new id is made.
_machine_fingerprint() {
  local s=""
  if command -v ioreg >/dev/null 2>&1; then
    s="$(ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null | awk -F'"' '/IOPlatformUUID/{print $4; exit}')"
  fi
  [ -n "$s" ] || { [ -r /etc/machine-id ] && s="$(cat /etc/machine-id)"; } || true
  [ -n "$s" ] || { [ -r /var/lib/dbus/machine-id ] && s="$(cat /var/lib/dbus/machine-id)"; } || true
  [ -n "$s" ] || s="$(hostname 2>/dev/null || uname -n)"
  printf '%s' "$s" | cksum | tr ' ' '-'
}
_machine_id() {
  local f id="" fp
  f="$(_cache_root)/machine"
  fp="$(_machine_fingerprint)"
  if [ -f "$f" ] && [ "$(sed -n 2p "$f")" = "$fp" ]; then id="$(sed -n 1p "$f")"; fi
  case "$id" in ''|*[!0-9a-f]*)
    id="$(_rand_hex 8)"
    printf '%s\n%s\n' "$id" "$fp" > "$f.$$" && mv -f "$f.$$" "$f" ;;
  esac
  printf '%s' "$id"
}

# entry id: <UTC compact time>-<machine id, 6 hex>-<8 random hex>
_new_entry_id() { printf '%s-%s-%s' "$(date -u +%Y%m%dT%H%M%SZ)" "$(printf '%s' "$MID" | cut -c1-6)" "$(_rand_hex 4)"; }

# Test hook: JOURNEY_DEBUG_PAUSE=<phase>:<file>. On reaching <phase> the writer
# writes its pid to <file>.at and waits while <file> exists (at most 60 s).
_debug_pause() {
  local spec="${JOURNEY_DEBUG_PAUSE:-}" i=0
  [ -n "$spec" ] && [ "${spec%%:*}" = "$1" ] || return 0
  printf "%s\n" "$$" > "${spec#*:}.at"   # the writer's pid, for a test that kills it
  while [ -e "${spec#*:}" ] && [ $i -lt 1200 ]; do sleep 0.05; i=$((i+1)); done
  return 0
}

_lock_beat() { [ -z "$LOCK_OWNER" ] || touch -c "$LOCK_OWNER" 2>/dev/null || true; }

_owner_field() { sed -n "s/^$2=//p" "$1" 2>/dev/null | head -1; }

# Is the lock at <dir> stale? Sets STALE_OWNER to the owner file judged dead
# ("" when there is none yet). Returns 1 when the holder may be alive.
STALE_OWNER=""
_lock_is_stale() {
  local d="$1" o now m age pid start mach cur
  now="$(date +%s)"
  o="$(ls -1 "$d" 2>/dev/null | grep '^owner\.' | head -1 || true)"
  if [ -z "$o" ]; then
    m="$(_mtime "$d")"; [ -n "$m" ] || return 1
    [ $((now - m)) -gt "$LOCK_NO_OWNER_GRACE" ] || return 1
    STALE_OWNER=""; return 0
  fi
  o="$d/$o"
  m="$(_mtime "$o")"; [ -n "$m" ] || return 1
  age=$((now - m))
  [ "$age" -gt "$LOCK_HEARTBEAT_FRESH" ] || return 1
  if [ "$age" -le "$LOCK_HEARTBEAT_DEAD" ]; then
    mach="$(_owner_field "$o" machine)"
    [ "$mach" = "$MID" ] || return 1          # another machine: wait for 120 s
    pid="$(_owner_field "$o" pid)"; start="$(_owner_field "$o" start)"
    cur=""; [ -n "$pid" ] && cur="$(_proc_start "$pid")"
    [ -z "$cur" ] || [ "$cur" != "$start" ] || return 1   # same process: alive
  fi
  STALE_OWNER="$o"; return 0
}

# Break a stale lock, serialized through <name>.lock.break.
_lock_break() {
  local d="$1" want="$2" b="$1.break" m
  if ! mkdir "$b" 2>/dev/null; then
    m="$(_mtime "$b")"
    if [ -n "$m" ] && [ $(( $(date +%s) - m )) -gt "$LOCK_BREAK_STALE" ]; then rmdir "$b" 2>/dev/null || true; fi
    return 0
  fi
  # inside the mutex: is it still the same dead owner?
  if _lock_is_stale "$d" && [ "$STALE_OWNER" = "$want" ]; then
    if mv "$d" "$d.dead.$LOCK_TOKEN" 2>/dev/null; then
      LOCK_BROKE="${want##*/owner.}"; [ -n "$LOCK_BROKE" ] || LOCK_BROKE="(no owner)"
      printf 'journey.sh: broke a stale lock on %s (owner %s)\n' "$W_NAME" "$LOCK_BROKE" >&2
    fi
  fi
  rmdir "$b" 2>/dev/null || true
}

_lock_acquire() {
  local locks="$JOURNEY_DIR/.locks" d deadline
  _ignored_dir "$locks"
  d="$locks/$1.lock"
  [ -n "$_STAT" ] || _mtime / >/dev/null    # detect the stat flavour once, in this shell
  LOCK_TOKEN="$(_rand_hex 8)"
  deadline=$(( $(date +%s) + ${JOURNEY_LOCK_TIMEOUT:-10} ))
  while :; do
    if mkdir "$d" 2>/dev/null; then
      LOCK_DIR="$d"
      printf 'token=%s\npid=%s\nstart=%s\nmachine=%s\nversion=%s\n' \
        "$LOCK_TOKEN" "$$" "$(_proc_start $$)" "$MID" "$JOURNEY_SKILL_VERSION" > "$d/.owner.$LOCK_TOKEN"
      mv "$d/.owner.$LOCK_TOKEN" "$d/owner.$LOCK_TOKEN"
      LOCK_OWNER="$d/owner.$LOCK_TOKEN"
      return 0
    fi
    if _lock_is_stale "$d"; then _lock_break "$d" "$STALE_OWNER"; continue; fi
    [ "$(date +%s)" -lt "$deadline" ] || \
      fail 5 "timed out after ${JOURNEY_LOCK_TIMEOUT:-10}s waiting for the lock on $1 (held: $d); nothing written"
    sleep "$(printf "0.%02d" $(( $(od -An -N1 -tu1 /dev/urandom | tr -d ' \n') % 15 + 5 )))"
  done
}

# Unlock: remove only our own owner file; rmdir only if it was still ours (after
# a break the dir at this path may be someone else's lock).
_lock_release() {
  [ -n "$LOCK_OWNER" ] || return 0
  if rm "$LOCK_OWNER" 2>/dev/null; then rmdir "$LOCK_DIR" 2>/dev/null || true; fi
  LOCK_OWNER=""
}

W_AUTHOR="" W_KEY="" W_NAME="" W_FILE="" W_TMPD="" W_EID="" W_TMP="" W_SNAP="" W_REV="" W_EXISTED=0
_write_cleanup() {
  _lock_release
  [ -z "$W_TMP" ] || rm -f "$W_TMP" "$W_TMP".* 2>/dev/null || true
}

# Set up the write: dirs, ids, cleanup. Before the lock (reading a block from
# stdin must not hold it).
_write_prepare() {
  W_NAME="$1"; W_FILE="$JOURNEY_DIR/$1.md"
  mkdir -p "$JOURNEY_DIR"
  W_TMPD="$JOURNEY_DIR/.tmp"; _ignored_dir "$W_TMPD"
  MID="$(_machine_id)"
  W_EID="$(_new_entry_id)"
  W_TMP="$W_TMPD/$1.$W_EID"
  trap '_write_cleanup' EXIT
  trap 'exit 130' INT; trap 'exit 143' TERM; trap 'exit 129' HUP
}

# git: .journey/*.log must merge with merge=union, or two machines appending to
# the same log conflict on every merge. A rule in the repository's root
# .gitattributes does not reach a .journey/ in a subdirectory, so the rule lives
# in .journey/.gitattributes, written on the first write that finds it missing
# (the user's own configuration is never touched). Whether it is in effect is
# asked of git (git check-attr), not read off the file.
_log_merge_attr() {   # prints the merge attribute git applies to <name>.log, or nothing outside git
  command -v git >/dev/null 2>&1 || return 0
  git -C "$JOURNEY_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0
  git -C "$JOURNEY_DIR" check-attr merge -- "$1.log" 2>/dev/null | awk -F': ' '{print $NF}'
}
_ensure_gitattributes() {
  local ga="$JOURNEY_DIR/.gitattributes"
  [ -f "$ga" ] && grep -qxF '*.log merge=union' "$ga" && return 0
  [ "$(_log_merge_attr "$1")" = union ] && return 0   # an equivalent rule is in effect
  if [ -s "$ga" ] && [ -n "$(tail -c 1 "$ga")" ]; then printf '\n' >> "$ga"; fi
  printf '*.log merge=union\n' >> "$ga"
}

# Lock, then read the snapshot every op builds from.
_write_lock() {
  _lock_acquire "$W_NAME"
  _ensure_gitattributes "$W_NAME"
  W_SNAP="$W_TMP.snap"
  if [ -f "$W_FILE" ]; then
    cp "$W_FILE" "$W_SNAP"; W_EXISTED=1
    W_REV="$(_hash_files "$W_SNAP")"
  else
    : > "$W_SNAP"; W_EXISTED=0; W_REV="-"
  fi
  _lock_beat
  # a file whose format has a newer major version is read-only here; refuse
  # before anything is written (the log included)
  if [ "$W_EXISTED" = 1 ]; then _format_writable "$(_file_format "$W_SNAP")" "$W_NAME"; fi
  _log_reconcile
  _debug_pause snapshot
}

_current_rev() { if [ -f "$W_FILE" ]; then _hash_files "$W_FILE"; else printf -- '-'; fi; }

# Validate the candidate ($W_TMP), log, re-check, replace.
_write_finish() {
  local op="$1" target="$2" note="$3" author="$4"; W_AUTHOR="$4"
  local log; log="$(_log_path "$W_NAME")"
  _lock_beat
  # last-modified is not stamped: it is a reference value (rewriting it on
  # every write made git merges of the same journey from two machines conflict
  # on that line every time). The log holds the real write times.

  # format = max(the file's format, what its words need); never lower
  local exfmt
  if [ "$W_EXISTED" = 1 ]; then exfmt="$(_file_format "$W_SNAP")"; else exfmt="$(_file_format "$W_TMP")"; fi
  _stamp_format "$W_TMP" "$exfmt"

  # validate the candidate before it touches the real file
  # (the snapshot tells validate which lines this write adds)
  if ! _validate_path "$W_TMP" "$W_NAME" 1 "$W_SNAP" > "$W_TMP.val" 2>&1; then
    cat "$W_TMP.val" >&2
    die "commit rejected: result would be invalid (no changes written)"
  fi

  # which blocks changed: the target first, then any other (remove-milestone
  # takes its steps with it). One hash process for the file and every block.
  local only=""; [ "$op" = new ] && only=only
  _block_diff "$W_SNAP" "$W_TMP" "$W_TMP.bd" "$W_KEY" $only > "$W_TMP.bdl"
  local -a paths=("$W_TMP")
  local key o n
  while IFS="$(printf '\t')" read -r key o n; do
    [ "$o" = "-" ] || paths+=("$o")
    [ "$n" = "-" ] || paths+=("$n")
  done < "$W_TMP.bdl"
  _hash_files "${paths[@]}" > "$W_TMP.hashes"
  local newrev; newrev="$(sed -n 1p "$W_TMP.hashes")"
  local fmt; fmt="$(_file_format "$W_TMP")"
  [ -z "$LOCK_BROKE" ] || note="$note (broke stale lock $LOCK_BROKE)"

  # the rows: one per changed block; several share a batch id (= the node id)
  local nrec hi=1 k=0 bb ba eid batch fa tgt newblk="-"
  nrec="$(grep -c . "$W_TMP.bdl" || true)"
  : > "$W_TMP.rows"
  while IFS="$(printf '\t')" read -r key o n; do
    k=$((k+1)); bb="-"; ba="-"
    [ "$o" = "-" ] || { hi=$((hi+1)); bb="$(sed -n "${hi}p" "$W_TMP.hashes")"; }
    [ "$n" = "-" ] || { hi=$((hi+1)); ba="$(sed -n "${hi}p" "$W_TMP.hashes")"; }
    [ "$k" -gt 1 ] || newblk="$ba"
    if [ "$nrec" -gt 1 ]; then eid="$W_EID.$k"; batch="$W_EID"; else eid="$W_EID"; batch="-"; fi
    fa="-"; [ "$k" -lt "$nrec" ] || fa="$newrev"
    tgt="${key#S:}"; tgt="${tgt#M:}"
    _log_row "$eid" "$W_PARENTS" ok "$op" "$tgt" "$bb" "$ba" "$W_REV" "$fa" "$batch" "$note" "$author" "$fmt" >> "$W_TMP.rows"
  done < "$W_TMP.bdl"

  # log first, then replace: a crash in between leaves a row whose temp file
  # is still in .journey/.tmp, and the next write records it as aborted
  _lock_beat
  _log_append "$log" "$W_TMP.rows"
  _debug_pause logged

  # re-check right before the mv: the rev first (a hash process, the slow part),
  # then our owner file, so only a file test sits between the last check and mv
  if [ "$(_current_rev)" != "$W_REV" ]; then
    _write_abort "$op" "the file changed during the write"
    fail 3 "$W_NAME changed while this write was in progress (a writer that does not lock: git, an editor, an older journey.sh); nothing written — re-read and retry"
  fi
  if [ ! -f "$LOCK_OWNER" ]; then
    _write_abort "$op" "the lock was broken during the write"
    fail 5 "the lock on $W_NAME was broken while this write was in progress; nothing written — retry"
  fi
  mv -f "$W_TMP" "$W_FILE"

  _write_cleanup
  printf 'committed %s %s on %s — logged to %s\n' "$op" "$target" "$W_NAME" "$log"
  printf 'rev: %s\nblock: %s\n' "$newrev" "$newblk"
}

# The write logged its rows but will not replace the file: withdraw them.
_write_abort() {
  _log_row "$(_new_entry_id)" - abort "$1" "$W_EID" - - "$(_current_rev)" - - "$2" "$W_AUTHOR" "$(_file_format "$W_SNAP")" > "$W_TMP.ab"
  _log_append "$(_log_path "$W_NAME")" "$W_TMP.ab"
}

# ---------------------------------------------------------------------------
# The changelog (log v2)
# ---------------------------------------------------------------------------
# .journey/<name>.log — one TSV row per changed block, 18 columns:
#   1 v2   2 entry_id   3 parents   4 status (ok|abort)   5 time (UTC, display only)
#   6 author   7 machine   8 skill version   9 format after the write
#   10 journey   11 op   12 target (step / milestone id, @preamble; abort: the
#   aborted entry)   13 block_before   14 block_after   15 file_before (rev)
#   16 file_after (rev)   17 batch_id   18 note
# A write that changes several blocks (remove-milestone and its steps) logs one
# row per block; they share batch_id and form one node, and only the last row
# carries file_after. History is a graph of entries, not of file contents:
# parents are entry ids (a batch is referred to by its batch_id), a head is an
# ok node no other node names as a parent and no abort row withdraws. Rows are
# de-duplicated by entry_id (cherry-pick + merge copies them); a parent that is
# missing (git revert removed it) is treated as a root. Rows that do not start
# with v2 are 0.2 rows (time, author, journey, op, target, note): history
# before the graph. Later versions only add columns at the end.

_log_path() { printf '%s' "$JOURNEY_DIR/$1.log"; }

# The file's format (preamble `format:`; none = 0.2).
_file_format() {
  awk '$0 == "---" { fc++; if (fc == 2) exit; next }
       fc == 1 && /^format:/ { v = $0; sub(/^format:[ \t]*/, "", v); sub(/[ \t]+$/, "", v); print v; found = 1; exit }
       END { if (!found) print "0.2" }' "$1" 2>/dev/null || printf '0.2'
}

# Exit 6 when <format> has a newer major version than this script writes.
_format_writable() {
  local f="$1" fm sm
  case "$f" in *[!0-9.]*|'') return 0;; esac    # malformed: validate reports it
  fm="${f%%.*}"; sm="${JOURNEY_FORMAT_SUPPORTED%%.*}"
  [ "$fm" -le "$sm" ] || fail 6 "$2 is format $f; this journey.sh writes only up to format $JOURNEY_FORMAT_SUPPORTED — read-only here: update the skill to change it (nothing written)"
}

# Versions compare as <major>.<minor>, each part a whole number: as one number
# 1.10 would equal 1.1, as strings "1.10" < "1.9".
_vcmp() {   # prints -1, 0 or 1
  awk -v a="$1" -v b="$2" 'BEGIN { split(a,A,"."); split(b,B,".")
    if (A[1]+0 != B[1]+0) { print (A[1]+0 < B[1]+0) ? -1 : 1; exit }
    if (A[2]+0 != B[2]+0) { print (A[2]+0 < B[2]+0) ? -1 : 1; exit }
    print 0 }'
}

# The format a file's words need: the highest Since (journey.schema.md) among
# its preamble keys and fields, counting the format key itself (a write always
# writes it).
_format_required() {
  local fields; fields="$(_field_list)"
  awk -F'\t' -v VF="$fields" '
    function vcmp(a,b,  A,B){ split(a,A,"."); split(b,B,"."); if (A[1]+0!=B[1]+0) return (A[1]+0<B[1]+0)?-1:1; if (A[2]+0!=B[2]+0) return (A[2]+0<B[2]+0)?-1:1; return 0 }
    function need(v){ if (v != "" && vcmp(v, R) > 0) R = v }
    BEGIN { R = "0.1" }
    FILENAME == VF { S[$1] = $2; next }
    $0 == "---" { fc++; next }
    fc == 1 { if (match($0, /^[a-z][a-zA-Z0-9-]*:/)) { k = substr($0, 1, RLENGTH - 1); if (k in S) need(S[k]) } next }
    /^- [a-zA-Z][a-zA-Z0-9_-]*:/ { k = $0; sub(/^- /, "", k); sub(/:.*/, "", k); if (k in S) need(S[k]) }
    END { if ("format" in S) need(S["format"]); print R }
  ' "$fields" "$1"
}

# Set the preamble's format to max(<existing>, what the words need). It never
# goes down, and does not rise just because a newer journey.sh wrote the file.
_stamp_format() {   # <file> <existing format>
  local req want
  req="$(_format_required "$1")"
  want="$2"; [ "$(_vcmp "$req" "$want")" = 1 ] && want="$req"
  # an existing format line is updated in place; otherwise it goes right after
  # journey: (or at the end of the preamble)
  local has=0
  if awk '$0 == "---" { fc++; if (fc == 2) exit } fc == 1 && /^format:/ { f = 1; exit } END { exit !f }' "$1"; then has=1; fi
  awk -v v="$want" -v has="$has" '
    $0 == "---" { fc++; if (fc == 2 && !done) { print "format: " v; done = 1 } print; next }
    fc == 1 && /^format:/ { print "format: " v; done = 1; next }
    { print }
    fc == 1 && !has && /^journey:/ && !done { print "format: " v; done = 1 }
  ' "$1" > "$1.fmt" && mv "$1.fmt" "$1"
}

# Read a log as a graph. mode=heads prints one line per head:
#   node <TAB> file_before <TAB> file_after <TAB> op <TAB> target <TAB> author <TAB> machine
# mode=verify prints ERROR/WARN/INFO lines for verify-log.
_log_graph() {
  awk -F'\t' -v mode="$2" -v rev="${3:-}" '
    function nodeof() { return ($17 != "" && $17 != "-") ? $17 : $2 }
    /^(<<<<<<<|=======|>>>>>>>)/ { conflict++; if (mode == "verify") printf "ERROR %d: git conflict marker in the log\n", FNR; next }
    $0 ~ /^[ \t]*$/ { next }
    $1 == "v2" {
      if (NF < 18) { if (mode == "verify") printf "WARN %d: malformed v2 row (%d columns; a crashed append?) — ignored\n", FNR, NF; next }
      e = $2
      if (e in row) { if (row[e] != $0) { if (mode == "verify") printf "ERROR %d: entry id %s appears twice with different content\n", FNR, e; bad++ } ; dups++; next }
      row[e] = $0; nent++
      n = nodeof()
      if ($4 == "ok") {
        if (!(n in ok)) { ok[n] = 1; ORD[++nn] = n; par[n] = $3; fb[n] = $15; first[n] = FNR }
        else if (par[n] != $3 && mode == "verify") { printf "ERROR %d: batch %s rows disagree on parents\n", FNR, n; bad++ }
        if ($16 != "-") fa[n] = $16
        lop[n] = $11; ltg[n] = $12; lau[n] = $6; lma[n] = $7
      } else if ($4 == "abort") {
        aborted[$12] = 1; nab++; abrow[$12] = FNR
      } else if (mode == "verify") { printf "ERROR %d: unknown status \"%s\"\n", FNR, $4; bad++ }
      next
    }
    $1 ~ /^[0-9][0-9][0-9][0-9]-/ { v1++; next }
    { if (mode == "verify") printf "WARN %d: unrecognised line — ignored\n", FNR }
    END {
      for (i = 1; i <= nn; i++) {
        n = ORD[i]; if (n in aborted) continue
        np = split(par[n], P, ",")
        for (j = 1; j <= np; j++) if (P[j] != "-" && P[j] != "") {
          isparent[P[j]] = 1
          if (!(P[j] in ok) && !(P[j] in missing)) { missing[P[j]] = 1; nmiss++; if (mode == "verify") printf "WARN %d: parent %s of %s is not in the log (removed by git revert?) — treated as a root\n", first[n], P[j], n }
        }
      }
      for (a in aborted) if (!(a in ok) && mode == "verify") printf "WARN %d: abort names %s, which is not in the log\n", abrow[a], a
      nh = 0
      for (i = 1; i <= nn; i++) { n = ORD[i]; if ((n in aborted) || (n in isparent)) continue; H[++nh] = n }
      if (mode == "heads") {
        for (i = 1; i <= nh; i++) { n = H[i]; printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\n", n, fb[n], (n in fa ? fa[n] : "-"), lop[n], ltg[n], lau[n], lma[n] }
        exit
      }
      if (nh > 1) printf "WARN -: %d heads (the log forked, e.g. writes on two machines merged by git): %s — the next write records the merge\n", nh, join(H, nh)
      if (nh == 1 && rev != "" && (H[1] in fa) && fa[H[1]] != rev) printf "WARN -: the file (rev %s) is not what the last logged write left (%s): changed outside journey.sh; the next write records it\n", rev, fa[H[1]]
      printf "INFO\t%d\t%d\t%d\t%d\t%d\t%d\n", nent, nn, nh, nab, v1, dups
    }
    function join(A, k,   s, i) { s = A[1]; for (i = 2; i <= k; i++) s = s "," A[i]; return s }
  ' "$1"
}

# Ensure the log ends in a newline (a crash mid-append leaves a half line, and
# the next row must not be glued onto it), then append rows from <file>.
_log_append() {
  local log="$1" rows="$2"
  if [ -s "$log" ] && [ -n "$(tail -c 1 "$log")" ]; then printf '\n' >> "$log"; fi
  cat "$rows" >> "$log"
}

# One v2 row. Args: entry parents status op target block_before block_after
# file_before file_after batch note author format
_log_row() {
  printf 'v2\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$1" "$2" "$3" "$(_now_utc)" "$(printf '%s' "${12}" | tr '\t\n' '  ')" "$MID" "$JOURNEY_SKILL_VERSION" "${13}" \
    "$W_NAME" "$4" "$5" "$6" "$7" "$8" "$9" "${10}" "$(printf '%s' "${11}" | tr '\t\n' '  ')"
}

# Step 3 of the write path: the log graph must have one head whose file_after
# is the snapshot's rev. Otherwise record what happened, then go on:
#   - the head's write never landed (the rev is still its file_before and its
#     temp file is still in .journey/.tmp): an abort row for it;
#   - anything else (git merge, a hand edit, an older script, a write undone by
#     git checkout): an external row, author "unknown";
#   - several heads (writes on two machines merged by git): one external row
#     whose parents are all the heads, with a warning.
# Sets W_PARENTS.
W_PARENTS="-"
_log_reconcile() {
  local log rows heads nh node fb fa op tg au ma i=0 fmt eid
  log="$(_log_path "$W_NAME")"
  rows="$W_TMP.rec"
  fmt="$(_file_format "$W_SNAP")"
  W_PARENTS="-"
  [ -f "$log" ] || return 0
  while [ $i -lt 8 ]; do
    i=$((i+1))
    heads="$(_log_graph "$log" heads)"
    nh="$(printf '%s' "$heads" | grep -c . || true)"
    [ "$nh" -gt 0 ] || { W_PARENTS="-"; return 0; }
    if [ "$nh" -gt 1 ]; then
      eid="$(_new_entry_id)"
      W_PARENTS="$eid"
      printf 'journey.sh: warning: the log of %s had %s heads (writes on several machines merged by git); recording the merge. Check that the merged file kept every change:\n%s\n' \
        "$W_NAME" "$nh" "$(printf '%s\n' "$heads" | awk -F'\t' -v r="$W_REV" '{ printf "  %s  %s %s by %s%s\n", $1, $4, $5, $6, ($3 == r ? "  (the file is exactly this write: changes on the other heads may be missing)" : "") }')" >&2
      _log_row "$eid" "$(printf '%s\n' "$heads" | cut -f1 | sort | paste -sd, -)" ok external - - - - "$W_REV" - "merge of $nh heads" unknown "$fmt" > "$rows"
      _log_append "$log" "$rows"; return 0
    fi
    IFS="$(printf '\t')" read -r node fb fa op tg au ma <<EOF
$heads
EOF
    if [ "$fa" = "$W_REV" ]; then W_PARENTS="$node"; return 0; fi
    if [ "$fb" = "$W_REV" ] && [ -f "$W_TMPD/$W_NAME.$node" ]; then
      _log_row "$(_new_entry_id)" - abort "$op" "$node" - - "$W_REV" - - "never landed: the write was interrupted after logging (its temp file was left behind)" "$au" "$fmt" > "$rows"
      _log_append "$log" "$rows"
      rm -f "$W_TMPD/$W_NAME.$node"
      continue
    fi
    eid="$(_new_entry_id)"
    _log_row "$eid" "$node" ok external - - - "$fa" "$W_REV" - "changed outside journey.sh (git, an editor, an older script)" unknown "$fmt" > "$rows"
    _log_append "$log" "$rows"
    W_PARENTS="$eid"; return 0
  done
  die "could not make sense of the log of $W_NAME (run: journey.sh verify-log $W_NAME)"
}

# verify-log <journey>: check the log reads as a graph.
cmd_verify_log() {
  [ $# -ge 1 ] || usage_die "usage: journey.sh verify-log <journey>"
  local name="${1%.md}" log f out info rev=""
  log="$(_log_path "$name")"
  [ -f "$log" ] || die "no log for $name ($log)"
  f="$JOURNEY_DIR/$name.md"
  [ -f "$f" ] && rev="$(_hash_files "$f")"
  out="$(_log_graph "$log" verify "$rev")"
  printf '%s\n' "$out" | grep -v '^INFO' || true
  info="$(printf '%s\n' "$out" | grep '^INFO' | tail -1)"
  # count, not grep -q: that stops at the first match, and under pipefail the printf it cuts off
  # would make a long list of errors look like none
  if [ "$(printf '%s\n' "$out" | grep -c '^ERROR')" -gt 0 ]; then
    printf 'FAILED: %s.log has %s error(s)\n' "$name" "$(printf '%s\n' "$out" | grep -c '^ERROR')"
    return 1
  fi
  printf '%s\n' "$info" | awk -F'\t' -v n="$name" '{ printf "OK: %s.log — %d entries, %d writes, %d head(s), %d aborted, %d v1 rows\n", n, $2, $3, $4, $5, $6 }'
}


# ---------------------------------------------------------------------------
# Blocks and their hashes
# ---------------------------------------------------------------------------
# A block is a heading (`## Milestone: <id>` or `### Step: <id>`) and the lines
# up to the next heading, minus trailing blank lines and `---` separators; the
# preamble, fences included, is the pseudo-block @preamble. Keys: @preamble,
# M:<id>, S:<id> (a repeated id gets #2, #3 …). A block's hash is the sha256
# of its lines (each ending in a newline), first 16 hex digits — the same
# shape as a file's rev. Neighbours inserting or removing blocks, or blank
# lines between blocks, do not change it.
#
# _block_diff <old> <new> <out-prefix> [force-keys]
# Writes each changed block (and each forced key, comma-separated) to
# <out-prefix>.o.<n> / .n.<n> and prints "key<TAB>old-path<TAB>new-path" ("-"
# when the block is absent on that side). Forced keys come first, then the
# rest in document order (removed blocks last); with a 5th argument, only the
# forced keys.
_block_diff() {
  awk -v pfx="$3" -v force="${4:-}" -v only="${5:-}" '
    function flushb(   k, last, i, t) {
      if (cur == "") return
      last = 0; for (i = 1; i <= nl; i++) if (BL[i] ~ /[^ \t]/ && BL[i] != "---") last = i
      t = ""; for (i = 1; i <= last; i++) t = t BL[i] "\n"
      if (cside == "o") { OT[cur] = t; if (!(cur in seen)) { seen[cur] = 1; ORD[++no] = cur } }
      else             { NT[cur] = t; if (!(cur in seen)) { seen[cur] = 1; NRD[++nn] = cur } }
      cur = ""; nl = 0
    }
    function begin(k) { flushb(); cnt[side, k]++; if (cnt[side, k] > 1) k = k "#" cnt[side, k]; cur = k; cside = side; nl = 0 }
    FNR == 1 { flushb(); fc = 0; inpre = 0; delete_seen() }
    function delete_seen(  k) { for (k in seen) delete seen[k] }
    {
      if (FNR == 1 && $0 == "---") { begin("@preamble"); inpre = 1; BL[++nl] = $0; next }
      if (inpre) { BL[++nl] = $0; if ($0 == "---") { inpre = 0; flushb() } ; next }
      if ($0 ~ /^## Milestone:/) { id = $0; sub(/^## Milestone:[ \t]*/, "", id); sub(/[ \t]+$/, "", id); begin("M:" id) }
      else if ($0 ~ /^### Step:/) { id = $0; sub(/^### Step:[ \t]*/, "", id); sub(/[ \t]+$/, "", id); begin("S:" id) }
      if (cur != "") BL[++nl] = $0
    }
    function emit(k,   o, n) {
      if (k in done) return; done[k] = 1; m++
      o = "-"; n = "-"
      if (k in OT) { o = pfx ".o." m; printf "%s", OT[k] > o; close(o) }
      if (k in NT) { n = pfx ".n." m; printf "%s", NT[k] > n; close(n) }
      printf "%s\t%s\t%s\n", k, o, n
    }
    END {
      flushb()
      nf = split(force, F, ",")
      for (i = 1; i <= nf; i++) if (F[i] != "") emit(F[i])
      if (only != "") exit
      for (i = 1; i <= nn; i++) { k = NRD[i]; if (!(k in OT) || OT[k] != NT[k]) emit(k) }
      for (i = 1; i <= no; i++) { k = ORD[i]; if (!(k in NT)) emit(k) }
    }
  ' side=o "$1" side=n "$2"
}

# Hash of one block of <file> ("-" when absent). <key> as in _block_diff.
_block_hash() {
  local line p
  line="$(_block_diff "$1" /dev/null "$3" "$2" only)"
  p="$(printf '%s' "$line" | cut -f2)"
  if [ -n "$p" ] && [ "$p" != "-" ]; then _hash_files "$p"; else printf -- '-'; fi
}

# show-step <journey> <id|@preamble> — print a block with its hash and the
# file's rev, to pass back as --expect-block / --expect on the next write.
# An id that names no step is looked up as a milestone.
cmd_show_step() {
  [ $# -ge 2 ] || usage_die "usage: journey.sh show-step <journey> <step-id|milestone-id|@preamble>"
  local name="${1%.md}" id="$2" f d key line rev hash
  f="$(_journey_file "$name")"
  d="$JOURNEY_DIR/.tmp"; _ignored_dir "$d"
  SHOW_TMP="$d/$name.show.$$"; local p="$SHOW_TMP"
  trap 'rm -f "$SHOW_TMP".*' EXIT
  case "$id" in
    @preamble) key="@preamble";;
    *) key="S:$id"; grep -qxF "### Step: $id" "$f" || key="M:$id";;
  esac
  line="$(_block_diff "$f" /dev/null "$p" "$key" only)"
  [ "$(printf '%s' "$line" | cut -f2)" != "-" ] || die "show-step: no step or milestone \"$id\" in $name"
  set -- $(_hash_files "$f" "$(printf '%s' "$line" | cut -f2)")
  printf 'rev: %s\nblock: %s\n\n' "$1" "$2"
  cat "$(printf '%s' "$line" | cut -f2)"
}

# ---------------------------------------------------------------------------
# commit — block-level node CRUD
# ---------------------------------------------------------------------------
# Tidy a supplied block, and only that: drop leading blank lines and collapse
# runs of blank lines inside it to one. The rest of the file is left byte for
# byte as it was (tidying the whole file changed blocks nobody wrote).
_tidy_block() {
  awk 'NF==0 { if (seen) blank=1; next }
       { if (blank) print ""; blank=0; seen=1; print }' "$1"
}

# Place, replace or delete one block in <file>; print the result.
#   _splice <file> <mode> <kind> <id> [blockfile]
#   mode: replace | before | after | delete      kind: step | milestone
# A step block runs from its heading to the next heading or `---` separator; a
# milestone region (after, delete) runs to the next milestone heading, its steps
# and trailing separator included. Exit 3 when <id> is not found.
_splice() {
  awk -v mode="$2" -v kind="$3" -v id="$4" -v bf="${5:-}" '
    BEGIN { if (bf != "") while ((getline l < bf) > 0) B[++nb] = l
            hdr = (kind == "step" ? "### Step: " : "## Milestone: ") id }
    { L[++n] = $0; t = $0; sub(/[ \t]+$/, "", t); if (!h && t == hdr && (kind == "milestone" || $0 !~ /^## /)) h = n }
    function blk() { for (i = 1; i <= nb; i++) print B[i] }
    function out(a, b,  i) { for (i = a; i <= b; i++) print L[i] }
    END {
      if (!h) exit 3
      # e = last line of the block (step) or of the region (milestone)
      e = n
      for (j = h + 1; j <= n; j++) {
        if (kind == "step" && (L[j] ~ /^### Step:/ || L[j] ~ /^## Milestone:/ || L[j] == "---")) { e = j - 1; break }
        if (kind == "milestone" && L[j] ~ /^## Milestone:/) { e = j - 1; break }
      }
      ln = h; for (j = h; j <= e; j++) if (L[j] ~ /[^ \t]/) ln = j   # last non-blank
      if (kind == "step") {
        if (mode == "replace") { out(1, h - 1); blk(); out(ln + 1, n) }
        else if (mode == "before") { out(1, h - 1); blk(); print ""; out(h, n) }
        else if (mode == "after")  { out(1, ln); print ""; blk(); out(ln + 1, n) }
        else if (mode == "delete") {
          if (e == n) { k = h - 1; while (k > 0 && L[k] !~ /[^ \t]/) k--; out(1, k) }
          else { out(1, h - 1); out(e + 1, n) }
        }
      } else {
        if (mode == "before") { out(1, h - 1); blk(); print ""; print "---"; print ""; out(h, n) }
        else if (mode == "after") {
          if (e < n) { out(1, e); blk(); print ""; print "---"; print ""; out(e + 1, n) }
          else { out(1, ln); print ""; print "---"; print ""; blk() }
        }
        else if (mode == "delete") {
          if (e == n) { k = h - 1; while (k > 0 && (L[k] !~ /[^ \t]/ || L[k] == "---")) k--; out(1, k) }
          else { out(1, h - 1); out(e + 1, n) }
        }
      }
    }
  ' "$1"
}

# Print one step block (heading through its last non-blank line).
_step_block() {
  awk -v hdr="### Step: $2" '
    !h { t = $0; sub(/[ \t]+$/, "", t); if (t == hdr) { h = 1; print; next } next }
    $0 ~ /^### Step:/ || $0 ~ /^## Milestone:/ || $0 == "---" { exit }
    { buf = buf $0 "\n"; if ($0 ~ /[^ \t]/) { printf "%s", buf; buf = "" } }
  ' "$1"
}

# Carry provenance forward on replace: for each top-level field in the OLD block
# that carried a _provenance line, if the NEW block has the identical field line
# (value unchanged) and no provenance of its own, re-attach the old provenance.
# (Phase 1: top-level fields only; nested provenance is left to the LLM.)
_preserve_provenance() {
  local oldb="$1" newb="$2"
  awk '
    NR==FNR {
      if ($0 ~ /^- [a-zA-Z]/) { lastline=$0; have=1 }
      else if (have && $0 ~ /^[ ]+- _provenance:/) { prov[lastline]=$0; have=0 }
      else have=0
      next
    }
    { A[++N]=$0 }
    END {
      for (i=1;i<=N;i++) {
        print A[i]
        if (A[i] in prov) {
          nxt = (i<N)?A[i+1]:""
          if (nxt !~ /_provenance:/) print prov[A[i]]
        }
      }
    }
  ' "$oldb" "$newb"
}

# Carry forward on replace (a file whose format has a newer minor version):
# a field this script does not know that the old block has and the new block
# lacks is put back, with its sub-lines, at the end of the new block. An older
# version cannot delete what it cannot read; it never drops it silently.
# Writes the merged block to <out>; prints the carried field names.
_carry_forward() {   # <old block> <new block> <out>
  local fields; fields="$(_field_list)"
  awk -F'\t' -v VF="$fields" -v OUT="$3" '
    FILENAME == VF { known[$1] = 1; next }
    FILENAME == OB {
      if ($0 ~ /^- [a-zA-Z][a-zA-Z0-9_-]*:/) {
        k = $0; sub(/^- /, "", k); sub(/:.*/, "", k)
        cur = (!(k in known) && k !~ /_/) ? k : ""
        if (cur != "" && !(cur in txt)) { ORD[++n] = cur; txt[cur] = $0 "\n" } else if (cur != "") cur = ""
        next
      }
      if (cur != "" && $0 ~ /^[ \t]+[^ \t]/) { txt[cur] = txt[cur] $0 "\n"; next }
      cur = ""; next
    }
    { NB[++nb] = $0; if ($0 ~ /^- [a-zA-Z][a-zA-Z0-9_-]*:/) { k = $0; sub(/^- /, "", k); sub(/:.*/, "", k); have[k] = 1 } }
    END {
      for (i = 1; i <= nb; i++) print NB[i] > OUT
      sep = ""
      for (i = 1; i <= n; i++) if (!(ORD[i] in have)) { printf "%s", txt[ORD[i]] > OUT; list = list sep ORD[i]; sep = ", " }
      close(OUT); print list
    }
  ' "$fields" OB="$1" "$1" "$2"
}

_format_newer_minor() {   # true when <format> has this major and a newer minor
  local f="$1" fm fn sm sn
  case "$f" in *.*) ;; *) return 1;; esac
  case "$f" in *[!0-9.]*) return 1;; esac
  fm="${f%%.*}"; fn="${f#*.}"; sm="${JOURNEY_FORMAT_SUPPORTED%%.*}"; sn="${JOURNEY_FORMAT_SUPPORTED#*.}"
  [ "$fm" -eq "$sm" ] && [ "$fn" -gt "$sn" ]
}

cmd_commit() {
  [ $# -ge 2 ] || usage_die "usage: journey.sh commit <journey> <op> [args]   (op: insert-step|replace-step|remove-step|insert-milestone|remove-milestone|register-field)"
  local name="${1%.md}" op="$2"; shift 2
  _journey_file "$name" >/dev/null

  local anchor="" pos="" target="" note="" author="" blockfile="" new_id="" expect="" expect_block="" carried=""
  local -a pos_args=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --after)      [ $# -ge 2 ] || usage_die "--after needs a step id"; pos="after"; anchor="$2"; shift 2;;
      --before)     [ $# -ge 2 ] || usage_die "--before needs a step id"; pos="before"; anchor="$2"; shift 2;;
      --block-file) [ $# -ge 2 ] || usage_die "--block-file needs a path"; blockfile="$2"; shift 2;;
      --note)       [ $# -ge 2 ] || usage_die "--note needs text"; note="$2"; shift 2;;
      --author)     [ $# -ge 2 ] || usage_die "--author needs a name"; author="$2"; shift 2;;
      --expect)     [ $# -ge 2 ] || usage_die "--expect needs a rev (from show-step or the last write)"; expect="$2"; shift 2;;
      --expect-block) [ $# -ge 2 ] || usage_die "--expect-block needs a block hash (from show-step)"; expect_block="$2"; shift 2;;
      --*)          usage_die "unknown flag: $1";;
      *)            pos_args+=("$1"); shift;;   # positionals (id; field+desc for register-field)
    esac
  done
  [ ${#pos_args[@]} -gt 0 ] && target="${pos_args[0]}"
  [ -n "$author" ] || author="$(_default_author)"

  # usage checks that need no file content
  case "$op" in
    insert-step|insert-milestone) [ -n "$anchor" ] || usage_die "$op requires --after <id> or --before <id>";;
    replace-step|remove-step)     [ -n "$target" ] || usage_die "$op requires a step id";;
    remove-milestone)             [ -n "$target" ] || usage_die "remove-milestone requires a milestone id";;
    register-field)
      [ -n "${pos_args[0]:-}" ] || usage_die "register-field requires: <field_name> \"<description>\""
      [ -n "${pos_args[1]:-}" ] || usage_die "register-field requires a description: register-field ${pos_args[0]} \"<description>\"";;
    *) usage_die "unknown op: $op";;
  esac
  case "$op" in
    replace-step|remove-step) W_KEY="S:$target";;
    remove-milestone)         W_KEY="M:$target";;
    register-field)           W_KEY="@preamble";;
    *) [ -z "$expect_block" ] || usage_die "--expect-block is for replace-step, remove-step and remove-milestone (an insert has no block to expect yet; use --expect)";;
  esac

  _write_prepare "$name"
  local f="$W_FILE" tmp="$W_TMP"

  # block content (insert/replace) from --block-file or stdin
  local blk=""
  case "$op" in
    insert-step|replace-step|insert-milestone)
      blk="$W_TMP.block"
      if [ -n "$blockfile" ]; then cp "$blockfile" "$blk"; else cat > "$blk"; fi
      # tidy the supplied block (and nothing else): no leading/trailing blank
      # lines, blank runs inside it collapsed to one
      _tidy_block "$blk" > "$blk.t" && mv "$blk.t" "$blk"
      [ -s "$blk" ] || die "empty block (provide via --block-file or stdin)"
      ;;
  esac

  # checks on the block itself (no lock needed)
  case "$op" in
    insert-step)
      # the log target is the step being inserted, not the anchor it is placed next to
      new_id="$(awk 'NF { if ($0 ~ /^### Step:/) { sub(/^### Step:[ \t]*/,""); gsub(/[ \t]+$/,""); print } exit }' "$blk")"
      [ -n "$new_id" ] || die "insert-step: block must start with a '### Step: <id>' line"
      [ -z "$target" ] || [ "$target" = "$new_id" ] || die "insert-step: id argument '$target' does not match the block's '### Step: $new_id'"
      W_KEY="S:$new_id"
      target="$new_id";;
    insert-milestone)
      new_id="$(awk 'NF { if ($0 ~ /^## Milestone:/) { sub(/^## Milestone:[ \t]*/,""); gsub(/[ \t]+$/,""); print } exit }' "$blk")"
      [ -n "$new_id" ] || die "insert-milestone: block must start with a '## Milestone: <id>' line"
      [ -z "$target" ] || [ "$target" = "$new_id" ] || die "insert-milestone: id argument '$target' does not match the block's '## Milestone: $new_id'"
      W_KEY="M:$new_id"
      target="$new_id";;
    register-field)
      local field="${pos_args[0]}"
      target="$field"
      # a custom field needs a <scope>_ prefix: validate only accepts a non-schema field
      # name that has one, so an unprefixed name could be registered but never used
      if ! printf '%s' "$field" | grep -qE '^[a-zA-Z][a-zA-Z0-9-]*_[a-zA-Z0-9_-]+$'; then
        case "$field" in
          *[!a-zA-Z0-9_-]*|[!a-zA-Z]*) die "register-field: invalid field name \"$field\" — use letters, digits, '-' and '_', starting with a letter, with a namespace prefix (e.g. team_urgency)";;
          *_) die "register-field: \"$field\" is only a prefix — add the field name after it (e.g. ${field}urgency)";;
          *) die "register-field: \"$field\" has no namespace prefix — custom fields are <scope>_<name> (team_ / vertical_ / experiment_ / any <scope>_), e.g. team_$field";;
        esac
      fi;;
  esac

  # ---- locked from here: every check and every op reads the snapshot ----
  _write_lock
  [ "$W_EXISTED" = 1 ] || die "no such journey: $name ($f)"
  local snap="$W_SNAP"

  case "$op" in
    insert-step)
      grep -qxF "### Step: $new_id" "$snap" && die "insert-step: step id already exists: $new_id"
      _splice "$snap" "$pos" step "$anchor" "$blk" > "$tmp" || die "insert-step: anchor step not found: $anchor"
      [ -z "$note" ] && note="inserted step $pos $anchor"
      ;;

    replace-step)
      # provenance on unchanged fields is carried over from the old block
      local oldb="$W_TMP.old"
      _step_block "$snap" "$target" > "$oldb"
      [ -s "$oldb" ] || die "replace-step: step not found: $target"
      _preserve_provenance "$oldb" "$blk" > "$blk.merged" && mv "$blk.merged" "$blk"
      if _format_newer_minor "$(_file_format "$snap")"; then
        carried="$(_carry_forward "$oldb" "$blk" "$blk.cf")"; mv "$blk.cf" "$blk"
      fi
      _splice "$snap" replace step "$target" "$blk" > "$tmp" || die "replace-step: step not found: $target"
      [ -z "$note" ] && note="replaced step $target"
      [ -z "$carried" ] || note="$note; carried: $carried"
      ;;

    remove-step)
      _splice "$snap" delete step "$target" > "$tmp" || die "remove-step: step not found: $target"
      [ -z "$note" ] && note="removed step $target"
      ;;

    insert-milestone)
      grep -qxF "## Milestone: $new_id" "$snap" && die "insert-milestone: milestone id already exists: $new_id"
      _splice "$snap" "$pos" milestone "$anchor" "$blk" > "$tmp" || die "insert-milestone: anchor not found: $anchor"
      [ -z "$note" ] && note="inserted milestone $pos $anchor"
      ;;

    remove-milestone)
      _splice "$snap" delete milestone "$target" > "$tmp" || die "remove-milestone: not found: $target"
      [ -z "$note" ] && note="removed milestone $target"
      ;;

    register-field)
      local desc="${pos_args[1]}"
      # idempotency: already in the preamble custom-fields block?
      if awk -v ff="$field" 'BEGIN{fc=0} /^---$/{fc++} fc==1 && $0 ~ ("^[ \t]*-[ \t]*" ff ":") {print "Y"; exit}' "$snap" | grep -q Y; then
        die "custom field already registered: $field"
      fi
      awk -v field="$field" -v desc="$desc" '
        BEGIN{ fc=0; inserted=0; has_cf=0; in_cf=0 }
        function newline(){ return "  - " field ": \"" desc "\"" }
        /^---$/ {
          fc++
          if (fc==2 && !inserted) {
            if (!has_cf) { print "custom-fields:"; print newline() }
            else if (in_cf) { print newline() }
            inserted=1
          }
          print; next
        }
        fc==1 {
          if ($0 ~ /^custom-fields:[ \t]*$/) { has_cf=1; in_cf=1; print; next }
          if (in_cf) {
            if ($0 ~ /^[ \t]+-/) { print; next }
            else { if (!inserted) { print newline(); inserted=1 } in_cf=0; print; next }
          }
          print; next
        }
        { print }
      ' "$snap" > "$tmp"
      [ -z "$note" ] && note="registered custom field $field"
      ;;
  esac

  # --expect / --expect-block (optional): refuse with exit 3 when the file, or
  # the target block, is no longer what the caller read (show-step gives both).
  # Built from the locked snapshot, so others' changes to other blocks are kept.
  if [ -n "$expect" ] && [ "$expect" != "$W_REV" ]; then
    fail 3 "conflict: $name is at rev $W_REV, not $expect — re-read it (show-step) and retry; nothing written"
  fi
  if [ -n "$expect_block" ]; then
    local curb; curb="$(_block_hash "$snap" "$W_KEY" "$W_TMP.eb")"
    [ "$curb" = "$expect_block" ] || \
      fail 3 "conflict: $target changed since it was read (block $curb, not $expect_block) — re-read it (show-step $name $target) and retry; nothing written"
  fi

  _write_finish "$op" "$target" "$note" "$author"
}

# ---------------------------------------------------------------------------
# new — create a journey file (the create path; commit edits an existing one)
# ---------------------------------------------------------------------------
# The LLM composes the full initial journey (preamble + milestones + steps); the
# script validates it, writes it, and logs a `create` entry. Refuses to clobber an
# existing journey — use `commit` to edit that. The check is made under the lock,
# so two concurrent creators cannot overwrite each other.
cmd_new() {
  [ $# -ge 1 ] || usage_die "usage: journey.sh new <name>   (full journey markdown via --block-file or stdin)"
  local name="$1"; shift
  local note="" author="" blockfile=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --block-file) [ $# -ge 2 ] || usage_die "--block-file needs a path"; blockfile="$2"; shift 2;;
      --note)       [ $# -ge 2 ] || usage_die "--note needs text"; note="$2"; shift 2;;
      --author)     [ $# -ge 2 ] || usage_die "--author needs a name"; author="$2"; shift 2;;
      --*)          usage_die "unknown flag: $1";;
      *)            usage_die "unexpected arg: $1";;
    esac
  done
  [ -n "$author" ] || author="$(_default_author)"
  name="${name%.md}"
  [ -f "$JOURNEY_DIR/$name.md" ] && die "journey already exists: $name (use 'commit' to edit it)"
  _write_prepare "$name"
  if [ -n "$blockfile" ]; then cp "$blockfile" "$W_TMP"; else cat > "$W_TMP"; fi
  [ -s "$W_TMP" ] || die "empty journey content (provide via --block-file or stdin)"
  _tidy_block "$W_TMP" > "$W_TMP.t" && mv "$W_TMP.t" "$W_TMP"   # all of it is new
  _format_writable "$(_file_format "$W_TMP")" "$name"
  # last-modified starts equal to created (added after it when missing); from
  # then on only a person changes it
  awk '
    $0 == "---" { fc++; if (fc == 2 && !have && held != "") print held; print; next }
    fc == 1 && /^created:/ { cr = $0; sub(/^created:[ \t]*/, "", cr); sub(/[ \t]+$/, "", cr)
                             print; if (!have) print "last-modified: " cr; have = 1; next }
    fc == 1 && /^last-modified:/ { if (!have) held = $0; next }
    { print }
  ' "$W_TMP" > "$W_TMP.lm" && mv "$W_TMP.lm" "$W_TMP"
  _write_lock
  [ "$W_EXISTED" = 0 ] || die "journey already exists: $name (use 'commit' to edit it)"
  [ -z "$note" ] && note="created journey"
  W_KEY="@preamble"
  _write_finish new "$name" "$note" "$author"
}

# ---------------------------------------------------------------------------
# search — free text across the dataset, with step context
# ---------------------------------------------------------------------------
cmd_search() {
  [ $# -ge 1 ] || usage_die "usage: journey.sh search <text>"
  local pat="$1" any=0
  shopt -s nullglob
  for f in "$JOURNEY_DIR"/*.md; do
    any=1
    awk -v J="$(basename "${f%.md}")" -v pat="$pat" '
      /^## Milestone:/ { m=$0; sub(/^## Milestone:[ \t]*/,"",m) }
      /^### Step:/     { s=$0; sub(/^### Step:[ \t]*/,"",s) }
      index(tolower($0),tolower(pat))>0 && $0 !~ /^### Step:/ {
        printf "%s\t%s\t%s\t%s\n", J, (s==""?"-":s), FNR, $0
      }
    ' "$f"
  done
  [ "$any" = 1 ] || die "no journeys found in $JOURNEY_DIR"
}

# ---------------------------------------------------------------------------
# query — structured filters across the dataset
# ---------------------------------------------------------------------------
# Filters:
#   failure-no-recovery   steps with failureMode but no recoveryPath
#   moment-no-evidence    steps with momentOfTruth but no source/metric/evidence
#   user-modified         steps carrying any user-modified provenance
#   persona:<name>        steps whose persona array includes <name>
#   field:<name>          steps that have field <name>
#   missing:<name>        steps that lack field <name>
cmd_query() {
  [ $# -ge 1 ] || usage_die "usage: journey.sh query '<filter>'   (failure-no-recovery|moment-no-evidence|user-modified|persona:X|field:X|missing:X)"
  local filter="$1" mode arg
  case "$filter" in
    persona:*) mode="persona"; arg="${filter#persona:}";;
    field:*)   mode="field";   arg="${filter#field:}";;
    missing:*) mode="missing"; arg="${filter#missing:}";;
    *)         mode="$filter"; arg="";;
  esac

  shopt -s nullglob
  local any=0
  for f in "$JOURNEY_DIR"/*.md; do
    any=1
    awk -v J="$(basename "${f%.md}")" -v mode="$mode" -v arg="$arg" '
      function flush(){
        if (sid=="") return
        hit=0; why=""
        if (mode=="failure-no-recovery")      { if (f_failure && !f_recovery){hit=1; why="failureMode without recoveryPath"} }
        else if (mode=="moment-no-evidence")  { if (f_moment && !f_evidence){hit=1; why="momentOfTruth without source/metric"} }
        else if (mode=="user-modified")       { if (f_usermod){hit=1; why="has user-modified field(s)"} }
        else if (mode=="field")               { if (f_has){hit=1; why="has " arg} }
        else if (mode=="missing")             { if (!f_has){hit=1; why="missing " arg} }
        else if (mode=="persona")             { if (f_persona){hit=1; why="persona includes " arg} }
        if (hit) printf "%s\t%s\t%s\n", J, sid, why
      }
      /^### Step:/ {
        flush()
        sid=$0; sub(/^### Step:[ \t]*/,"",sid); gsub(/[ \t]+$/,"",sid)
        f_failure=f_recovery=f_moment=f_evidence=f_usermod=f_has=f_persona=0; lastf=""
        next
      }
      /^## Milestone:/ { flush(); sid=""; next }
      sid!="" {
        if ($0 ~ /^- failureMode:/)   f_failure=1
        if ($0 ~ /^- recoveryPath:/)  f_recovery=1
        if ($0 ~ /^- [a-zA-Z][a-zA-Z0-9_-]*:/) { lastf=$0; sub(/^- /,"",lastf); sub(/:.*/,"",lastf) }
        if ($0 ~ /^- momentOfTruth:/) f_moment=1
        # evidence for the moment = a source marker on momentOfTruth itself, or a measured field
        # on the step. A source on some other field (say emotion) does not back the moment.
        if (($0 ~ /^[ \t]+- _provenance:[ \t]*source:/ && lastf=="momentOfTruth") || $0 ~ /^- metric:/ || $0 ~ /^- kpi:/ || $0 ~ /^- dropoffRate:/) f_evidence=1
        if ($0 ~ /_provenance:[ \t]*user-modified/) f_usermod=1
        if (mode=="field"   && $0 ~ ("^- " arg ":")) f_has=1
        if (mode=="missing" && $0 ~ ("^- " arg ":")) f_has=1
        if (mode=="persona" && $0 ~ /^- persona:/ && index($0,arg)>0) f_persona=1
      }
      END{ flush() }
    ' "$f"
  done
  [ "$any" = 1 ] || die "no journeys found in $JOURNEY_DIR"
}

# ---------------------------------------------------------------------------
# audit — read the changelogs (who / what / when)
# ---------------------------------------------------------------------------
cmd_audit() {
  local journey="" since="" author="" target=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --journey) [ $# -ge 2 ] || usage_die "--journey needs a name"; journey="${2%.md}"; shift 2;;
      --since)   [ $# -ge 2 ] || usage_die "--since needs a date or time"; since="$2"; shift 2;;
      --author)  [ $# -ge 2 ] || usage_die "--author needs a name"; author="$2"; shift 2;;
      --target)  [ $# -ge 2 ] || usage_die "--target needs an id"; target="$2"; shift 2;;
      *) usage_die "audit: unknown arg: $1";;
    esac
  done
  shopt -s nullglob
  local logs=()
  if [ -n "$journey" ]; then
    [ -f "$JOURNEY_DIR/$journey.log" ] && logs=("$JOURNEY_DIR/$journey.log")
  else
    logs=("$JOURNEY_DIR"/*.log)
  fi
  [ ${#logs[@]} -gt 0 ] || { printf '(no changelog entries)\n'; return 0; }
  # One line per entry, v1 and v2 alike:
  #   time author journey op target note | status entry_id parents machine version
  #   format block_before block_after file_before file_after batch_id
  # (the first six are the 0.2 columns; a 0.2 row leaves the rest empty). An ok
  # entry withdrawn by an abort row shows status "aborted"; rows repeated by a
  # git merge are shown once. Ordered by time, then by position in the log.
  awk -F'\t' -v since="$since" -v author="$author" -v target="$target" '
    function keep(t, a, g) { return !((since != "" && t < since) || (author != "" && a != author) || (target != "" && g != target)) }
    $1 == "v2" && NF >= 18 {
      if ($2 in seen) next; seen[$2] = 1
      n++; T[n] = $5; A[n] = $6; Jn[n] = $10; O[n] = $11; G[n] = $12; N[n] = $18
      X[n] = $4 "\t" $2 "\t" $3 "\t" $7 "\t" $8 "\t" $9 "\t" $13 "\t" $14 "\t" $15 "\t" $16 "\t" $17
      ST[n] = $4; ND[n] = ($17 != "-" ? $17 : $2)
      if ($4 == "abort") gone[$12] = 1
      next
    }
    $1 ~ /^[0-9][0-9][0-9][0-9]-/ {
      if (("v1:" $0) in seen) next; seen["v1:" $0] = 1   # a 0.2 row has no id: a repeat of the whole line is a copy
      n++; T[n] = $1; A[n] = $2; Jn[n] = $3; O[n] = $4; G[n] = $5; N[n] = $6
      X[n] = "\t\t\t\t\t\t\t\t\t\t"; ST[n] = ""
    }
    END {
      for (i = 1; i <= n; i++) {
        if (!keep(T[i], A[i], G[i])) continue
        x = X[i]; if (ST[i] == "ok" && (ND[i] in gone)) sub(/^ok/, "aborted", x)
        printf "%s\t%d\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", T[i], i, T[i], A[i], Jn[i], O[i], G[i], N[i], x
      }
    }
  ' "${logs[@]}" | sort -t "$(printf '\t')" -k1,1 -k2,2n | cut -f3-
}

# ---------------------------------------------------------------------------
# whoami / set-author — change attribution identity
# ---------------------------------------------------------------------------
cmd_whoami() {
  local line name src
  line="$(_resolve_author)"
  name="$(printf '%s' "$line" | cut -f1)"
  src="$(printf '%s' "$line" | cut -f2)"
  printf 'author: %s\nsource: %s\n' "$name" "$src"
  if [ "$src" = fallback ]; then
    printf 'note: no git user.name and no saved author — using the OS username as a guess.\n'
    printf '      ask the user what name/team to attribute changes to, then run:\n'
    printf '        journey.sh set-author "<name>"\n'
  fi
}

cmd_set_author() {
  [ $# -ge 1 ] || usage_die "usage: journey.sh set-author <name>"
  local name="$1" cf dir
  cf="$(_author_file)"; dir="$(dirname "$cf")"
  mkdir -p "$dir"
  printf '%s\n' "$name" > "$cf"
  printf 'saved author: %s → %s\n' "$name" "$cf"
}

# ---------------------------------------------------------------------------
# usage / dispatch
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# theme — the token layer inside a rendering
# ---------------------------------------------------------------------------

THEME_DIR="${JOURNEY_THEME:-$SCRIPT_DIR/../assets/theme}"

# A rendering must be self-contained (one file, works offline, survives being
# emailed), so the token layer is inlined rather than linked. Three marked
# regions carry it: tokens = the shipped three-tier system, theme = this
# artifact's own colour seeds, font = its font seeds. Colour and font are separate
# regions so that setting one never touches the other. Everything between the
# markers is generated; everything outside is the author's.
_TOK_BEGIN='/* tokens:begin */'
_TOK_END='/* tokens:end */'
_THM_BEGIN='/* theme:begin */'
_THM_END='/* theme:end */'
_FNT_BEGIN='/* font:begin */'
_FNT_END='/* font:end */'
_SW_BEGIN='<!-- switcher:begin -->'
_SW_END='<!-- switcher:end -->'
_ICO_BEGIN='<!-- icons:begin -->'
_ICO_END='<!-- icons:end -->'

# Light or dark? Read it off the surface colour instead of asking, because the
# answer decides a specificity fight the author cannot see: the token file's dark
# blocks are selected by :root:not([data-theme="light"]), which out-specifies a
# bare :root override. Seed a dark surface without pinning dark and the theme
# silently does nothing for half the readers.
_theme_mode_for_surface() {
  local c="$1"
  case "$c" in
    oklch\(*)                                  # oklch(15% ...) — L is the first number
      awk -v s="$c" 'BEGIN{ sub(/^[^(]*\(/,"",s); l=s+0; print (l<50)?"dark":"light" }' ;;
    \#*)                                       # hex — perceived luminance.
      # Hand-rolled hex parsing: strtonum() is a gawk extension and this script
      # has to run under the awk that ships with macOS.
      awk -v s="$c" 'function hx(p,   i,n,d){ n=0
          for(i=1;i<=length(p);i++){ d=index("0123456789abcdef",substr(p,i,1))-1
            if(d<0) d=0; n=n*16+d }
          return n }
        BEGIN{
          gsub(/#/,"",s); s=tolower(s)
          if (length(s)==3) s=substr(s,1,1) substr(s,1,1) substr(s,2,1) substr(s,2,1) substr(s,3,1) substr(s,3,1)
          r=hx(substr(s,1,2)); g=hx(substr(s,3,2)); b=hx(substr(s,5,2))
          print (0.2126*r + 0.7152*g + 0.0722*b < 128) ? "dark" : "light" }' ;;
    *) printf 'light' ;;
  esac
}

# Replace a marked region in place. Creates the region after <style> if absent.
_theme_write_region() {
  local file="$1" begin="$2" end="$3" body="$4" tmp
  tmp="$(mktemp)"
  BEGIN="$begin" END="$end" BODY="$body" awk '
    BEGIN { b=ENVIRON["BEGIN"]; e=ENVIRON["END"]; body=ENVIRON["BODY"]; done=0; skip=0 }
    index($0,b) { print b; if (body!="") print body; print e; skip=1; done=1; next }
    skip && index($0,e) { skip=0; next }
    skip { next }
    { print }
    END { if (!done) exit 3 }
  ' "$file" > "$tmp" || { rm -f "$tmp"; return 3; }
  mv "$tmp" "$file"
}

# Insert both regions into the first <style> of a file that has neither.
_theme_scaffold() {
  local file="$1" tmp
  tmp="$(mktemp)"
  awk -v tb="$_TOK_BEGIN" -v te="$_TOK_END" -v hb="$_THM_BEGIN" -v he="$_THM_END" '
    !done && /<style>/ { print; print tb; print te; print hb; print he; done=1; next }
    { print }
    END { if (!done) exit 3 }
  ' "$file" > "$tmp" || { rm -f "$tmp"; return 3; }
  mv "$tmp" "$file"
}

# Add an empty region right after another region's end marker, once.
_theme_add_region_after() {
  local file="$1" after="$2" begin="$3" end="$4" tmp
  grep -qF "$begin" "$file" && return 0
  tmp="$(mktemp)"
  awk -v a="$after" -v b="$begin" -v e="$end" '
    { print }
    !d && index($0,a) { print b; print e; d=1 }
    END { if (!d) exit 3 }
  ' "$file" > "$tmp" || { rm -f "$tmp"; return 3; }
  mv "$tmp" "$file"
}

# Set an attribute on <html>, or remove it when the value is empty.
_theme_set_attr() {
  local file="$1" attr="$2" value="$3" tmp
  tmp="$(mktemp)"
  awk -v attr="$attr" -v value="$value" '
    !done && /^[[:space:]]*<html[ >]/ {
      sub(" *" attr "=\"[a-z0-9-]*\"", "")
      if (value != "") sub(/<html/, "<html " attr "=\"" value "\"")
      done=1
    }
    { print }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

# Read an attribute off the document's own <html> tag: the first such line, since
# the token block's header shows a `<html data-theme="light">` example.
_theme_get_attr() {
  grep -m1 '<html' "$1" | sed -n "s/.*$2=\"\([a-z0-9-]*\)\".*/\1/p"
}

# Pin (or clear) data-theme on <html>. This is the half of theming that is pure
# mechanism, and the half authors get wrong.
_theme_pin_mode() {
  local mode="$2"
  [ "$mode" != auto ] || mode=""
  _theme_set_attr "$1" data-theme "$mode"
}

# Which color the file carries: its data-color; `custom` for seeds without a name
# (hand-written, or written before data-color existed); otherwise `default`.
_theme_color_of() {
  local c
  c="$(_theme_get_attr "$1" data-color)"
  if [ -z "$c" ] && awk -v b="$_THM_BEGIN" -v e="$_THM_END" '
       index($0,b){f=1;next} index($0,e){f=0} f && /--brand-/ {hit=1} END{exit !hit}' "$1"
  then c=custom; fi
  printf '%s' "${c:-default}"
}

# The names in assets/theme/<dir>, space-separated.
_theme_names() {
  ls "$THEME_DIR/$1" 2>/dev/null | sed -n 's/\.css$//p' | tr '\n' ' ' | sed 's/ $//'
}

# One seed file as a JS entry:  "paper":{mode:"light",seeds:{"--brand-…":"…"}}
# Values are CSS as shipped; backslashes and quotes are escaped for the string.
_theme_seeds_js() {
  awk -v name="$2" '
    /mode: *(light|dark)/ && mode=="" { mode = ($0 ~ /mode: *dark/) ? "dark" : "light" }
    /^[ ]*--brand-[a-z0-9-]*:/ {
      line=$0; sub(/^ */,"",line); k=line; sub(/:.*/,"",k)
      v=substr(line,length(k)+2); sub(/;.*/,"",v); gsub(/^ +| +$/,"",v)
      gsub(/\\/,"\\\\",v); gsub(/"/,"\\\"",v)
      out=out (out==""?"":",") "\"" k "\":\"" v "\""
    }
    END { if (name!="") printf "\"%s\":{mode:\"%s\",seeds:{%s}}", name, (mode==""?"light":mode), out
          else printf "{%s}", out }' "$1"
}

# switcher.js with its lists filled in from the preset and font files, and the
# default palettes read off the token file, so the menus cannot drift from them.
_theme_switcher() {
  local n colors="" fonts="" light dark tmp
  for n in $(_theme_names presets); do colors="$colors${colors:+,}$(_theme_seeds_js "$THEME_DIR/presets/$n.css" "$n")"; done
  for n in $(_theme_names fonts);   do fonts="$fonts${fonts:+,}$(_theme_seeds_js "$THEME_DIR/fonts/$n.css" "$n")"; done
  tmp="$(mktemp)"
  sed -n '/^:root{/,/^}/p; /^}/q' "$THEME_DIR/journey-tokens.css" | grep -v -- '--brand-\(font\|radius\|icon\)' > "$tmp"
  light="$(_theme_seeds_js "$tmp" "")"
  sed -n '/^:root\[data-theme="dark"\]{/,/^}/p' "$THEME_DIR/journey-tokens.css" > "$tmp"
  dark="$(_theme_seeds_js "$tmp" "")"
  rm -f "$tmp"
  C="$colors" F="$fonts" D="light:$light,dark:$dark" awk '
    function fill(mark, val,   i) { i=index($0,mark); if (i) $0=substr($0,1,i-1) val substr($0,i+length(mark)) }
    { fill("/*colors*/",ENVIRON["C"]); fill("/*fonts*/",ENVIRON["F"]); fill("/*defaults*/",ENVIRON["D"]); print }
  ' "$THEME_DIR/switcher.js"
}

# The icon region: every shipped icon as a <symbol>, with the user's own files from
# <JOURNEY_DIR>/icons/ in place of (or beside) them.
#
# A rendering is opened by people who never saw the icon file, so an SVG is not
# copied in and then scrubbed: it is read, and a new drawing is written from the
# few tags and attributes that are only geometry. Whatever is not on the list
# cannot come out. Files that would look wrong that way are refused by name, and
# the shipped icon stays. Notes about them go to stderr.
_theme_icons() {
  local dir="$SCRIPT_DIR/../assets/icons" f n list="" bad tab
  tab="$(printf '\t')"
  for f in "$JOURNEY_DIR"/icons/*.svg "$JOURNEY_DIR"/icons/*.SVG; do
    [ -f "$f" ] || continue
    n="${f##*/}"; n="$(printf '%s' "${n%.*}" | tr 'A-Z ' 'a-z-')"
    bad=""
    case "$n" in ''|*[\<\>\"\'\&\|\\\#\%\`]*) bad="a name with characters that cannot be used" ;; esac
    [ "$(printf '%s' "$n" | tr -d '[:cntrl:]')" = "$n" ] || bad="a name with characters that cannot be used"
    [ -n "$bad" ] || [ "$(wc -c < "$f")" -le 65536 ] || bad="over 64 KB"
    if [ -n "$bad" ]; then printf 'journey.sh: skipped icons/%s: %s\n' "$(printf '%s' "${f##*/}" | tr -d '[:cntrl:]')" "$bad" >&2; continue; fi
    list="$list$n${tab}user$tab$f
"
  done
  for f in "$dir"/*.svg; do n="${f##*/}"; list="$list${n%.svg}${tab}shipped$tab$f
"; done
  cat <<'EOF'
<!-- Icons: Lucide (ISC License, (c) Lucide Icons and Contributors), some from Feather (MIT, (c) Cole Bemis). lucide.dev/license -->
<style>
.journey-icon{display:inline-block;width:16px;height:16px;flex:none;stroke-width:var(--icon-stroke);stroke-linecap:var(--icon-cap);stroke-linejoin:var(--icon-join)}
.journey-icon.is-20{width:20px;height:20px}.journey-icon.is-24{width:24px;height:24px}
</style>
<svg aria-hidden="true" width="0" height="0" style="position:absolute">
EOF
  LIST="$list" WORDS="$dir/words.txt" LC_ALL=C awk '
    function trim(s) { gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", s); return s }
    # any paint becomes the colour of the text; only "none" stays
    function paint(v) {
      v = tolower(trim(v))
      if (v == "none" || v == "transparent") return "none"
      if (v !~ /^(currentcolor|inherit)$/ && !(v in PAINT)) { PAINT[v] = 1; paints++ }
      return "currentColor"
    }
    # read one tag into A[]: attributes, then style="" declarations over them
    function attributes(t,   k, v, q, i, n, D) {
      split("", A)
      sub(/^<[^ \t\r\n\/>]+/, "", t); sub(/\/?>$/, "", t)
      while ((t = trim(t)) != "") {
        if (!match(t, /^[^ \t\r\n=\/"\047]+/)) { t = substr(t, 2); continue }
        k = substr(t, 1, RLENGTH); t = trim(substr(t, RLENGTH + 1)); v = ""
        if (substr(t, 1, 1) == "=") {
          t = trim(substr(t, 2)); q = substr(t, 1, 1)
          if (q == "\"" || q == "\047") { t = substr(t, 2); i = index(t, q); if (!i) return; v = substr(t, 1, i - 1); t = substr(t, i + 1) }
          else { match(t, /^[^ \t\r\n]*/); v = substr(t, 1, RLENGTH); t = substr(t, RLENGTH + 1) }
        }
        A[k] = v
      }
      if ("style" in A) {
        n = split(A["style"], D, ";"); delete A["style"]
        for (i = 1; i <= n; i++) if ((q = index(D[i], ":"))) {
          k = trim(substr(D[i], 1, q - 1)); v = trim(substr(D[i], q + 1))
          if (k ~ /^(fill|stroke|opacity|display|visibility|transform)/ || k == "clip-rule") A[k] = v
        }
      }
    }
    function hidden() { return A["display"] == "none" || A["visibility"] ~ /^(hidden|collapse)$/ }
    # write back the attributes that are only geometry or one-colour painting
    function kept(   i, k, v, o) {
      o = ""
      for (i = 1; i <= nkeep; i++) {
        k = KEEP[i]; if (!(k in A)) continue
        v = trim(A[k]); gsub(/[ \t\r\n]+/, " ", v)
        if (k == "fill" || k == "stroke") v = paint(v)
        else if (k == "d") { if (v !~ /^[-+MmZzLlHhVvCcSsQqTtAaEe0-9., ]*$/) { err = "a path that cannot be read"; return "" } }
        else if (k == "points") { if (v !~ /^[-+eE0-9., ]*$/) { err = "a path that cannot be read"; return "" } }
        else if (k == "transform") { if (v !~ /^[-+a-zA-Z0-9(),. ]*$/) continue }
        else if (k ~ /-rule$/) { if (v !~ /^(evenodd|nonzero)$/) continue }
        else if (k ~ /^stroke-line/) { if (own || v !~ /^(butt|round|square|miter|bevel)$/) continue }
        else if (k == "stroke-width" && own) continue
        else if (k == "stroke-dasharray") { if (v !~ /^[0-9., ]+$/) continue }
        else if (v !~ /^[-+]?[0-9.]+([eE][-+]?[0-9]+)?(px|%)?$/) continue
        o = o " " k "=\"" v "\""
      }
      return o
    }
    # one file in, the inside of a <symbol> out; "" and err when it cannot be used
    function drawing(s,   out, depth, skip, tag, name, i, self, stack, V, n, shapes, open) {
      out = ""; depth = skip = shapes = open = 0; err = ""; own = 0
      while ((i = index(s, "<"))) {
        s = substr(s, i)
        if (substr(s, 1, 4) == "<!--")      { i = index(s, "-->"); if (!i) break; s = substr(s, i + 3); continue }
        if (substr(s, 1, 9) == "<![CDATA[") { i = index(s, "]]>"); if (!i) break; s = substr(s, i + 3); continue }
        if (substr(s, 1, 2) == "<?")        { i = index(s, "?>");  if (!i) break; s = substr(s, i + 2); continue }
        if (substr(s, 1, 2) == "<!") {
          i = index(s, ">"); if (!i) break
          if (index(substr(s, 1, i), "[")) { err = "a DOCTYPE with declarations"; return "" }
          s = substr(s, i + 1); continue
        }
        if (!match(s, /^<([^"\047<>]|"[^"]*"|\047[^\047]*\047)*>/)) { err = "a tag that cannot be read"; return "" }
        tag = substr(s, 1, RLENGTH); s = substr(s, RLENGTH + 1)
        if (substr(tag, 1, 2) == "</") {
          if (skip) { skip--; continue }
          if (!depth) break
          if (stack[depth] == "g") out = out "</g>"
          if (!--depth) { open = 0; break }
          continue
        }
        self = (tag ~ /\/>$/); name = substr(tag, 2); sub(/[ \t\r\n\/>].*$/, "", name)
        if (tolower(name) == "script") {     # its text is not markup: jump over it
          if (!self) { i = index(tolower(s), "</script"); if (!i) break; s = substr(s, i); sub(/^[^>]*>/, "", s) }
          continue
        }
        if (name == "style") { err = "colours set in a <style> block (export with plain attributes)"; return "" }
        if (skip) { if (!self) skip++; continue }
        attributes(tag)
        if (!depth) {
          if (name != "svg") break
          open = 1
          n = split(trim(A["viewBox"]), V, /[ \t\r\n,]+/)
          if (n != 4) { V[1] = V[2] = 0; V[3] = A["width"]; V[4] = A["height"]; sub(/px$/, "", V[3]); sub(/px$/, "", V[4]) }
          for (i = 1; i <= 4; i++) if (V[i] !~ /^[-+]?[0-9.]+$/) { err = "not on a square canvas"; return "" }
          if (V[3] <= 0 || V[3] - V[4] > V[3] / 100 || V[4] - V[3] > V[3] / 100) { err = "not on a square canvas"; return "" }
          box = V[1] " " V[2] " " V[3] " " V[4]
          own = (V[3] == 24)                 # same canvas as ours: lines follow the font
          delete A["width"]; delete A["height"]; delete A["x"]; delete A["y"]; delete A["transform"]
          if (!("fill" in A)) A["fill"] = "currentColor"
          if (!("stroke" in A)) A["stroke"] = "none"
          if (!own) {
            if (!("stroke-width" in A)) A["stroke-width"] = 1
            if (!("stroke-linecap" in A)) A["stroke-linecap"] = "butt"
            if (!("stroke-linejoin" in A)) A["stroke-linejoin"] = "miter"
          }
          root = kept(); if (err != "") return ""
          if (self) { open = 0; break }
          stack[++depth] = "svg"; continue
        }
        if (name ~ /^(use|image|text|mask|svg)$/) { err = "<" name "> inside; outlines only"; return "" }
        if (name == "a") { if (!self) stack[++depth] = "a"; continue }
        if (hidden() || name !~ /^(g|path|circle|ellipse|line|polyline|polygon|rect)$/) { if (!self) skip = 1; continue }
        if (name == "g") {
          i = kept(); if (err != "") return ""
          if (!self) { out = out "<g" i ">"; stack[++depth] = "g" }
          continue
        }
        i = kept(); if (err != "") return ""
        out = out "<" name i "/>"; shapes++
        if (!self) stack[++depth] = "shape"
      }
      if (!root && !open) err = "not an SVG"
      else if (open) err = "incomplete"
      else if (!shapes) err = "nothing drawn"
      return err == "" ? out : ""
    }
    BEGIN {
      nkeep = split("d points x y x1 y1 x2 y2 cx cy r width height rx ry transform fill stroke fill-rule clip-rule opacity fill-opacity stroke-opacity stroke-width stroke-linecap stroke-linejoin stroke-miterlimit stroke-dasharray stroke-dashoffset", KEEP, " ")
      while ((getline line < ENVIRON["WORDS"]) > 0) {
        if (line ~ /^#/ || split(line, P, /[ \t]*\|[ \t]*/) < 2) continue
        w = trim(P[3]); gsub(/[ \t]*,[ \t]*/, "|", w); W[trim(P[1])] = w
      }
      n = split(ENVIRON["LIST"], L, "\n")
      for (k = 1; k <= n; k++) {
        if (split(L[k], P, "\t") < 3) continue
        name = P[1]; mine = (P[2] == "user"); path = substr(L[k], length(P[1]) + length(P[2]) + 3)
        if (name in DONE) continue
        src = ""; while ((getline line < path) > 0) src = src line "\n"; close(path)
        split("", PAINT); paints = 0; root = ""
        body = drawing(src)
        file = path; sub(/.*\//, "", file)
        if (body == "") { printf "journey.sh: skipped icons/%s: %s\n", file, err | "cat >&2"; continue }
        if (mine && paints > 1) printf "journey.sh: icons/%s has %d colours; it is drawn in one, the colour of the text\n", file, paints | "cat >&2"
        DONE[name] = 1; used += mine
        w = (name in W) ? W[name] : name
        if (!(name in W)) gsub(/-/, " ", w)
        printf "<symbol id=\"icon-%s\" viewBox=\"%s\" data-words=\"%s\"%s>%s</symbol>\n", name, box, w, root, body
      }
      if (used) printf "journey.sh: %d of your icons used\n", used | "cat >&2"
    }'
  printf '</svg>\n'
}

cmd_theme() {
  local file="" preset="" font="" mode="" clear=0 init=0 show=1 no_switcher=0 no_icons=0
  local primary="" surface="" text="" on_primary="" secondary="" positive="" negative=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --color|--preset)                         # --preset is the 0.3 spelling
                     [ -n "${2:-}" ] || usage_die "theme: $1 needs a name (default $(_theme_names presets))"
                     preset="$2"; shift 2; show=0 ;;
      --font)        [ -n "${2:-}" ] || usage_die "theme: --font needs a name ($(_theme_names fonts))"
                     font="$2"; shift 2; show=0 ;;
      --primary)     primary="${2:-}"; shift 2; show=0 ;;
      --surface)     surface="${2:-}"; shift 2; show=0 ;;
      --text)        text="${2:-}"; shift 2; show=0 ;;
      --on-primary)  on_primary="${2:-}"; shift 2; show=0 ;;
      --secondary)   secondary="${2:-}"; shift 2; show=0 ;;
      --positive)    positive="${2:-}"; shift 2; show=0 ;;
      --negative)    negative="${2:-}"; shift 2; show=0 ;;
      --mode)        mode="${2:-}"; shift 2; show=0 ;;
      --clear)       clear=1; shift; show=0 ;;
      --init)        init=1; shift; show=0 ;;
      --no-switcher) no_switcher=1; shift ;;
      --no-icons)    no_icons=1; shift ;;
      -*)            usage_die "theme: unknown flag: $1" ;;
      *)             file="$1"; shift ;;
    esac
  done
  [ -n "$file" ] || die "theme: need a file (journey.sh theme <file.html> [options])"
  [ -f "$file" ] || die "theme: no such file: $file"

  local tokens="$THEME_DIR/journey-tokens.css"
  [ -f "$tokens" ] || die "theme: token file missing: $tokens (set JOURNEY_THEME)"

  # refuse a name that does not exist before anything is written
  local pf="$THEME_DIR/presets/$preset.css" ff="$THEME_DIR/fonts/$font.css"
  case "$preset" in ''|default) ;; *)
    [ -f "$pf" ] || die "theme: no such color: $preset (have: default $(_theme_names presets))" ;; esac
  [ -z "$font" ] || [ -f "$ff" ] || die "theme: no such font: $font (have: $(_theme_names fonts))"

  # --- show ---------------------------------------------------------------
  if [ "$show" -eq 1 ]; then
    local has_tok has_thm seeds pinned color
    has_tok=$(grep -cF "$_TOK_BEGIN" "$file" || true)
    has_thm=$(grep -cF "$_THM_BEGIN" "$file" || true)
    pinned="$(_theme_get_attr "$file" data-theme)"
    color="$(_theme_color_of "$file")"
    font="$(_theme_get_attr "$file" data-font)"
    printf '%s\n' "$file"
    printf '  token layer : %s\n' "$([ "$has_tok" -gt 0 ] && echo present || echo 'MISSING — run --init')"
    printf '  theme       : %s\n' "$([ "$has_thm" -gt 0 ] && echo 'region present' || echo 'no region')"
    printf '  mode        : %s\n' "${pinned:-auto (follows the reader)}"
    printf '  color       : %s\n' "$color"
    printf '  font        : %s\n' "${font:-sans}"
    if [ "$has_thm" -gt 0 ]; then
      seeds=$(awk -v b="$_THM_BEGIN" -v e="$_THM_END" 'index($0,b){f=1;next} index($0,e){f=0} f' "$file" \
              | grep -o -- '--brand-[a-z-]*:[^;]*;' || true)
      [ -n "$seeds" ] && printf '  seeds       :\n%s\n' "$(printf '%s\n' "$seeds" | sed 's/^/    /')" \
                      || printf '  seeds       : none (default palette)\n'
    fi
    return 0
  fi

  # --- init / refresh the token layer ------------------------------------
  if [ "$init" -eq 1 ] || ! grep -qF "$_TOK_BEGIN" "$file"; then
    grep -qF "$_TOK_BEGIN" "$file" || _theme_scaffold "$file" \
      || die "theme: no <style> block found in $file — add one, then re-run"
    # add the theme region directly after the token region, once
    _theme_add_region_after "$file" "$_TOK_END" "$_THM_BEGIN" "$_THM_END" \
      || die "theme: could not add the theme region in $file"
    _theme_write_region "$file" "$_TOK_BEGIN" "$_TOK_END" "$(cat "$tokens")" \
      || die "theme: could not write the token region in $file"
    printf 'journey.sh: token layer written to %s\n' "$file"

    # icons go in right after <body>, so they are there when the page's script runs
    if [ "$no_icons" -eq 1 ]; then
      if grep -qF "$_ICO_BEGIN" "$file"; then
        _theme_write_region "$file" "$_ICO_BEGIN" "$_ICO_END" "" || die "theme: could not clear the icon region in $file"
      fi
    elif grep -qF "$_ICO_BEGIN" "$file" || grep -q '<body[^>]*>' "$file"; then
      if ! grep -qF "$_ICO_BEGIN" "$file"; then
        awk -v b="$_ICO_BEGIN" -v e="$_ICO_END" '
          !d && match($0, /<body[^>]*>/) {
            print substr($0, 1, RSTART + RLENGTH - 1); print b; print e; $0 = substr($0, RSTART + RLENGTH); d = 1; if ($0 == "") next }
          { print }' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
      fi
      _theme_write_region "$file" "$_ICO_BEGIN" "$_ICO_END" "$(_theme_icons)" \
        || die "theme: could not write the icon region in $file"
    fi

    # the switcher ships with the tokens — a palette the reader cannot try is a
    # claim, not a demonstration
    if [ "$no_switcher" -eq 0 ] && [ -f "$THEME_DIR/switcher.js" ] && grep -q '</body>' "$file"; then
      if ! grep -qF "$_SW_BEGIN" "$file"; then
        awk -v b="$_SW_BEGIN" -v e="$_SW_END" '
          !d && /<\/body>/ { print b; print "<script>"; print "SWITCHER_JS"; print "</script>"; print e; d=1 }
          { print }' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
      fi
      _theme_write_region "$file" "$_SW_BEGIN" "$_SW_END" \
        "<script>
$(_theme_switcher)
</script>" || die "theme: could not write the switcher region in $file"
    fi
  fi

  local colour_flags="$preset$primary$secondary$surface$text$on_primary$positive$negative"

  # --- clear --------------------------------------------------------------
  if [ "$clear" -eq 1 ]; then
    _theme_write_region "$file" "$_THM_BEGIN" "$_THM_END" "" || die "theme: no theme region in $file"
    if grep -qF "$_FNT_BEGIN" "$file"; then
      _theme_write_region "$file" "$_FNT_BEGIN" "$_FNT_END" "" || die "theme: could not clear the font region in $file"
    fi
    _theme_pin_mode "$file" "${mode:-auto}"
    _theme_set_attr "$file" data-color ""
    _theme_set_attr "$file" data-font ""
    printf 'journey.sh: %s → default palette, default font, mode %s\n' "$file" "${mode:-auto}"
    return 0
  fi

  # --- font ---------------------------------------------------------------
  # Its own region, after the colour one. The dark blocks set no font seeds, so a
  # bare :root wins on order and the mode stays none of the font's business.
  if [ -n "$font" ]; then
    _theme_add_region_after "$file" "$_THM_END" "$_FNT_BEGIN" "$_FNT_END" \
      || die "theme: no theme region in $file — run with --init first"
    _theme_write_region "$file" "$_FNT_BEGIN" "$_FNT_END" "/* Font seeds — face, corners, icon strokes. Written by \`journey.sh theme --font\`. */
:root{
$(sed 's/^--/  --/' "$ff")
}" || die "theme: could not write the font region in $file"
    _theme_set_attr "$file" data-font "$font"
    printf 'journey.sh: %s → font %s\n' "$file" "$font"
    # font alone: the colour side stays exactly as it was
    [ -n "$colour_flags$mode" ] || return 0
  fi

  # Nothing said about colour: --init (or --font with --mode) only has the mode
  # left to pin, and keeps whatever palette the file already carries.
  if [ -z "$colour_flags" ] && { [ "$init" -eq 1 ] || [ -n "$font" ]; }; then
    [ -z "$mode" ] || _theme_pin_mode "$file" "$mode"
    mode="$(_theme_get_attr "$file" data-theme)"
    printf 'journey.sh: %s → %s palette, mode %s\n' "$file" "$(_theme_color_of "$file")" "${mode:-auto}"
    return 0
  fi

  # --- color --------------------------------------------------------------
  # `default` alone is the shipped palette: no seeds, nothing to pin.
  if [ "$preset" = default ] && [ "$colour_flags" = default ]; then
    _theme_write_region "$file" "$_THM_BEGIN" "$_THM_END" "" || die "theme: no theme region in $file"
    _theme_pin_mode "$file" "${mode:-auto}"
    _theme_set_attr "$file" data-color ""
    printf 'journey.sh: %s → default palette, mode %s\n' "$file" "${mode:-auto}"
    return 0
  fi
  local body="" ground="$surface"              # ground: the surface that decides light/dark
  if [ -n "$preset" ] && [ "$preset" != default ]; then
    body="$(cat "$pf")"
    [ -n "$mode" ] || mode="$(sed -n 's/.*mode: *\([a-z]*\).*/\1/p' "$pf" | head -1)"
    [ -n "$ground" ] || ground="$(grep -o -- '--brand-surface: *[^;]*' "$pf" | head -1 | sed 's/.*: *//')"
  fi

  # --- explicit seeds -----------------------------------------------------
  local seedlines=""
  # `return 0` is load-bearing: under `set -e` a helper whose last command is a
  # failed test takes the whole script down with it.
  _seed() {
    [ -n "$2" ] || return 0
    seedlines="$seedlines  --brand-$1: $2;
"
    return 0
  }
  _seed primary    "$primary"
  _seed secondary  "$secondary"
  _seed surface    "$surface"
  _seed text       "$text"
  _seed on-primary "$on_primary"
  _seed positive   "$positive"
  _seed negative   "$negative"

  if [ -n "$seedlines" ]; then
    if [ -n "$body" ]; then body="$body
$seedlines"; else body="$seedlines"; fi
  fi
  [ -n "$body" ] || die "theme: nothing to apply (give --color, --font, seed flags, or --clear)"

  [ -n "$mode" ] || mode="$(_theme_mode_for_surface "$ground")"

  # The selector has to match the mode, and the asymmetry is the whole reason
  # this command exists. Pinning light is enough on its own — the token file's
  # dark blocks are :root:not([data-theme="light"]), which then cannot match.
  # Pinning dark is NOT: :root[data-theme="dark"] out-specifies a bare :root, so
  # a dark override written at :root loses to the defaults it meant to replace.
  # Match that specificity and win on source order instead.
  local sel
  case "$mode" in
    dark)  sel=':root, :root[data-theme="dark"]' ;;
    light) sel=':root' ;;
    *)     sel=':root, :root[data-theme="dark"], :root:not([data-theme="light"])' ;;
  esac

  # Wrap the seeds. The comment is not decoration: it tells the next reader that
  # this is the ONE place a literal colour is allowed to live.
  body="/* Tier 1 override — the whole theme. Every colour in this file derives
   from these; nothing below Tier 1 may hold a literal. Written by
   \`journey.sh theme\`; edit here or re-run the command. */
$sel{
$(printf '%s' "$body" | sed 's/^  *--/  --/')
}"

  _theme_write_region "$file" "$_THM_BEGIN" "$_THM_END" "$body" \
    || die "theme: no theme region in $file — run with --init first"
  _theme_pin_mode "$file" "$mode"
  # a preset the user re-seeded is no longer that preset
  if [ -n "$seedlines" ]; then _theme_set_attr "$file" data-color custom
  else _theme_set_attr "$file" data-color "$preset"; fi

  printf 'journey.sh: %s → %s, mode %s\n' "$file" "${preset:-custom seeds}" "$mode"
  [ "$mode" = auto ] && printf 'journey.sh: note — mode auto means the reader'"'"'s dark preference re-seeds Tier 1 and your override is ignored in dark. Pin --mode light|dark to own the palette.\n' >&2
  return 0
}

usage() {
  cat <<'EOF'
journey.sh — deterministic toolbelt for the Journey Skill

USAGE
  journey.sh validate <journey>
  journey.sh new      <journey>            (full journey markdown via --block-file or stdin)
  journey.sh commit   <journey> <op> [args]
  journey.sh query    '<filter>'
  journey.sh search   <text>
  journey.sh show-step <journey> <id>      (a block, its hash, and the file rev)
  journey.sh verify-log <journey>         (check the changelog reads as one history)
  journey.sh audit    [--journey X] [--since DATE] [--author A] [--target T]
  journey.sh whoami
  journey.sh set-author <name>
  journey.sh theme    <file.html> [--init | --color <name> | --font <name> | --clear | seed flags]

COMMIT OPS
  insert-step      --after <id> | --before <id>   (block from --block-file or stdin)
  replace-step     <id>                            (block from --block-file or stdin)
  remove-step      <id>
  insert-milestone --after <id> | --before <id>    (block from --block-file or stdin)
  remove-milestone <id>
  register-field   <scope>_<name> "<description>"  (adds to preamble custom-fields; prefix required)
  common flags: --note <text>  --author <name>
                --expect <rev>          refuse (exit 3) unless the file is at this rev
                --expect-block <hash>   replace-step / remove-step / remove-milestone: refuse
                                        (exit 3) if the target block changed (hash: show-step)

EXIT CODES
  0 ok   1 invalid content or argument   2 usage   3 conflict (file or block changed)
  4 ambiguous   5 lock timed out or broken   6 the file needs a newer journey.sh (read-only)

THEME
  --init                 write/refresh the shipped token layer into the file
  --color <name>         default | paper | blueprint | contrast | graphite | midnight | cyanotype
                         (--preset <name> is the older spelling and keeps working)
  --font <name>          sans | serif | rounded | condensed; also sets corners and icon strokes.
                         --color and --font are independent: setting one leaves the other alone
  --primary/--surface/--text/--on-primary/--secondary/--positive/--negative <c>
  --mode light|dark|auto pin the artifact's theme (default: read off the surface)
  --clear                back to the default palette and font
  --no-switcher          skip the in-page theme control (print-only artifacts)
  --no-icons             with --init: leave the icons out. Your own go in <JOURNEY_DIR>/icons/<name>.svg
  (no flags)             report what theme the file currently carries

QUERY FILTERS
  failure-no-recovery   moment-no-evidence   user-modified
  persona:<name>        field:<name>         missing:<name>

ENV
  JOURNEY_DIR          dataset dir (default ./.journey)
  JOURNEY_SCHEMA       schema file (default <script>/../references/journey.schema.md)
  JOURNEY_I18N_DIR     language packs validate reads for suggestions (default <script>/../references/i18n)
  JOURNEY_AUTHOR_FILE  saved-author file (default $XDG_CONFIG_HOME/journey-skill/author)
  XDG_CACHE_HOME       per-user cache (field table, machine id): <dir>/journey-skill (default ~/.cache)
  JOURNEY_LOCK_TIMEOUT seconds to wait for a journey's lock before exit 5 (default 10)
  JOURNEY_DEBUG_PAUSE  testing hook: <phase>:<file> — at <phase> (snapshot | logged) write the pid to
                       <file>.at and wait while <file> exists
EOF
}

main() {
  [ $# -ge 1 ] || { usage; exit 2; }
  local cmd="$1"; shift
  case "$cmd" in
    validate)   cmd_validate "$@";;
    new)        cmd_new "$@";;
    commit)     cmd_commit "$@";;
    query)      cmd_query "$@";;
    search)     cmd_search "$@";;
    audit)      cmd_audit "$@";;
    show-step)  cmd_show_step "$@";;
    verify-log) cmd_verify_log "$@";;
    whoami)     cmd_whoami "$@";;
    set-author) cmd_set_author "$@";;
    theme)      cmd_theme "$@";;
    help|-h|--help) usage;;
    *) usage_die "unknown command: $cmd (try: journey.sh help)";;
  esac
}

main "$@"
