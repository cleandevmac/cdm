#!/bin/bash
# The "claude-archived" rule kind (docs/DESIGN.md#claude-archived): the sessions
# archived in Claude desktop — the app's record of each, with the transcripts that
# record names — moved to one folder in the Trash.
#
# A session does not regenerate, so most of this is about what must stay:
#
#   * an open session, a pinned one, and any archived one whose transcript an open
#     record, a record that does not parse, a running process or an archived
#     session that stays still names;
#   * a session with files of its own left (a worktree, a scratch folder), whichever
#     field of the record names them: Claude desktop clears a scratch folder for good
#     once no record does;
#   * a session unarchived or resumed after the scan, while the menu was open;
#   * a record whose transcript could not be moved: left without its record, that
#     transcript would come back to the app's list as a session of its own.
#
# And about the way back: the folder in the Trash keeps every path, so the ditto
# the receipt prints has to restore exactly what was there.

. "$(dirname "$0")/lib.sh"

# The details view waits for a key on the terminal; here nobody presses one.
wait_any_key() { :; }

reset_cats() { CAT_ICON=(); CAT_NAME=(); CAT_DESC=(); CAT_METHOD=(); CAT_DEFAULT=()
               CAT_PATHS=(); CAT_KB=(); CAT_SEL=(); CAT_PMETHOD=(); CAT_SUMMARY=()
               CAT_PROCS=(); N=0; PARSED_OK=0; }

# A home with something outside it, for the paths the gate must refuse.
HOME="$TEST_HOME/home"; mkdir -p "$HOME"; HOME_P=$(cd -P "$HOME" && pwd -P)
CLAUDE_DIR="$HOME/.claude"
APP="$HOME/Library/Application Support/Claude"
ORG="$APP/claude-code-sessions/acct-a/org-a"
ORG2="$APP/claude-code-sessions/acct-b/org-b"
SCRATCH="$APP/scratch-workspaces/acct-a/org-a"
P="$CLAUDE_DIR/projects/-Users-me-app"
Q="$CLAUDE_DIR/projects/-Users-me-blog"
GLOBS="~/Library/Application Support/Claude/claude-code-sessions/*/*"
mkdir -p "$ORG" "$ORG2" "$P/memory" "$Q" "$CLAUDE_DIR/sessions"

# sid <n> — a transcript's id; rec <n> <folder> — the path of session n's record,
# whose own id is another one, as in the app.
sid() { printf '%08d-0000-4000-8000-%012d' "$1" "$1"; }
rec() { printf '%s/local_%s.json' "${2:-$ORG}" "$(sid $((9000 + $1)))"; }
# mkrec <n> <archived> [more fields] [folder] — session n's record, on one line.
mkrec() {
    printf '{"sessionId":"local_%s","cliSessionId":"%s","cwd":"/Users/me/app","lastActivityAt":%s,"title":"Session %s"%s,"isArchived":%s}' \
        "$(sid $((9000 + $1)))" "$(sid "$1")" "$((1780000000000 + $1 * 86400000))" "$1" "${3:-}" "$2" > "$(rec "$1" "${4:-$ORG}")"
}
# mktr <n> [folder] — a transcript and its folder of subagent files.
mktr() {
    mkdir -p "${2:-$P}/$(sid "$1")/subagents"
    echo "transcript $1" > "${2:-$P}/$(sid "$1").jsonl"
    echo "agent $1" > "${2:-$P}/$(sid "$1")/subagents/agent-a.jsonl"
}
# own <folder> — a folder with work in it.
own() { mkdir -p "$1"; echo work > "$1/work"; }

mkrec 1 true ',"isStarred":false'; mktr 1               # archived, all there...
cp "$(rec 1)" "$(rec 1).tmp"                            # ...with a copy a save left half way
mkrec 2 true                                            # its transcript aged out long ago
mkrec 3 false ',"parent":{"isArchived":true}'; mktr 3   # open, whatever it holds inside
mkrec 4 true;  mktr 4                                   # archived here...
mkrec 5 false ",\"priorCliSessionIds\":[\"$(sid 4)\"]" "$ORG2"; mktr 5  # ...in use from another account
mkrec 6 true;  mktr 6                                   # archived, and running
printf '{"pid":77,"sessionId":"%s"}' "$(sid 6)" > "$CLAUDE_DIR/sessions/77.json"
mkrec 7 true;  mktr 7                                   # a record cut short names it
printf '{"sessionId":"local_x","cliSessionId":"%s","isArch' "$(sid 7)" > "$(rec 70)"
mkrec 8 true ",\"priorCliSessionIds\":[\"$(sid 18)\"],\"overflowCliSessionIds\":[\"$(sid 28)\"],\"unarchivedCliSessionId\":\"$(sid 38)\""
mktr 8; mktr 18 "$Q"; mktr 28 "$Q"; mktr 38 "$Q"        # one session, four transcripts
dd if=/dev/zero of="$Q/$(sid 28)/big" bs=1024 count=256 2>/dev/null
own "$HOME/wt/live"
mkrec 9 true ",\"worktreePath\":\"$HOME/wt/live\"";  mktr 9    # its worktree is still there
own "$HOME/repo/.git/worktrees/gone"                     # its worktree is gone, git's note of it is not
mkrec 10 true ",\"worktreePath\":\"$HOME/wt/gone\",\"gitAnchors\":[{\"gitDir\":\"$HOME/repo/.git/worktrees/gone\"}]"; mktr 10
mkdir -p "$SCRATCH/scratch-2026-01-01-aaaaaa/sub" "$SCRATCH/scratch-2026-01-02-bbbbbb"
echo notes > "$SCRATCH/scratch-2026-01-01-aaaaaa/notes.md"
mkrec 11 true ",\"originCwd\":\"$SCRATCH/scratch-2026-01-01-aaaaaa/sub\""; mktr 11   # files of its own
mkrec 12 true ",\"originCwd\":\"$SCRATCH/scratch-2026-01-02-bbbbbb\"";     mktr 12   # an empty folder
mkrec 13 true ',"sshConfig":{"sshHost":"box"}'          # its transcript is on another machine
# Pinned, one that went on from it, and one that went on from that; twice, since
# the records are read in no set order.
for n in 14 16 19 31 32 33; do mktr "$n"; done
mkrec 14 true ',"isStarred":true'
mkrec 16 true ",\"priorCliSessionIds\":[\"$(sid 14)\"]"; mkrec 19 true ",\"priorCliSessionIds\":[\"$(sid 16)\"]"
mkrec 33 true ',"isStarred":true'
mkrec 32 true ",\"priorCliSessionIds\":[\"$(sid 33)\"]"; mkrec 31 true ",\"priorCliSessionIds\":[\"$(sid 32)\"]"
mkrec 15 true ",\"title\":\"Esc \\u001b[41m and\\nnewline\",\"priorCliSessionIds\":[\"$(sid 1)\"]"
mktr 15; mktr 15 "$Q"                                   # in two projects, and it went on from 1
# Work each of these left behind, named by a field of its own.
for n in 20 21 22 23; do own "$HOME/wt/$n"; mktr "$n"; done
mkrec 20 true ",\"keptWorktreeLeftover\":{\"path\":\"$HOME/wt/20\"}"
mkrec 21 true ",\"enteredWorktree\":{\"path\":\"$HOME/wt/21\"}"
mkrec 22 true ",\"folderWorktrees\":[{\"worktreePath\":\"$HOME/wt/22\"}]"
mkrec 23 true ",\"worktreeLazy\":{\"path\":\"$HOME/wt/23\"}"
own "$HOME/repo/.claude/worktrees/calm-owl"; mktr 24
mkrec 24 true ",\"folderPlace\":{\"cwd\":\"$HOME/repo/.claude/worktrees/calm-owl/app\"}"
own "$SCRATCH/scratch-2026-01-03-cccccc"; mktr 25
mkrec 25 true ",\"scratchCarried\":{\"from\":[\"$SCRATCH/scratch-2026-01-03-cccccc\"]}"
own "$SCRATCH/scratch-2026-01-04-dddddd"; mktr 26; chmod 000 "$SCRATCH/scratch-2026-01-04-dddddd"
mkrec 26 true ",\"originCwd\":\"$SCRATCH/scratch-2026-01-04-dddddd\""
echo note > "$P/memory/MEMORY.md"
# Beside the records, and none of them one.
printf '{"v":1,"archived":["local_%s"]}' "$(sid 9001)" > "$ORG/archived-sessions.idx"
printf '1780000000000' > "$ORG/deleted_$(sid 9099)"
printf '{"isArchived":true}' > "$ORG/scheduled-tasks.json"
printf '{"isArchived":true}' > "$(rec 3).tmp"
# A folder whose name is two lines: its first line must not become a path to move.
mkdir -p "$CLAUDE_DIR/projects/-odd${NL}name" "$CLAUDE_DIR/projects/-odd"
echo t > "$CLAUDE_DIR/projects/-odd${NL}name/$(sid 1).jsonl"; echo t > "$CLAUDE_DIR/projects/-odd/keep"

# ---- archived_sessions -----------------------------------------------------------

archived_sessions "$GLOBS" > "$HOME/list"
chmod 700 "$SCRATCH/scratch-2026-01-04-dddddd"
t_paths=$(awk -F'\037' '$1 == "P" { print $2 }' "$HOME/list")
offers() { case "$NL$t_paths$NL" in *"$NL$1$NL"*) return 0 ;; *) return 1 ;; esac; }
# keeps <n> <desc> — neither session n's record nor its transcript is offered.
keeps() {
    assert_fail "$2: its record stays"     offers "$(rec "$1")"
    assert_fail "$2: its transcript stays" offers "$P/$(sid "$1").jsonl"
}

assert_eq "$(printf '%s\n' "$P/$(sid 1)" "$P/$(sid 1).jsonl" "$(rec 1).tmp" "$(rec 1)" \
    "$(rec 2)" \
    "$P/$(sid 8)" "$P/$(sid 8).jsonl" "$Q/$(sid 18)" "$Q/$(sid 18).jsonl" \
    "$Q/$(sid 28)" "$Q/$(sid 28).jsonl" "$Q/$(sid 38)" "$Q/$(sid 38).jsonl" "$(rec 8)" \
    "$P/$(sid 10)" "$P/$(sid 10).jsonl" "$(rec 10)" \
    "$P/$(sid 12)" "$P/$(sid 12).jsonl" "$(rec 12)" \
    "$P/$(sid 15)" "$P/$(sid 15).jsonl" "$Q/$(sid 15)" "$Q/$(sid 15).jsonl" "$(rec 15)" | LC_ALL=C sort)" \
    "$(printf '%s\n' "$t_paths" | LC_ALL=C sort)" "every archived session nothing needs, whole, and nothing else"
keeps 3  "an open session"
keeps 4  "one an open record in another account names"
keeps 6  "a running session"
keeps 7  "one a record that does not parse names"
keeps 9  "one whose worktree is still there"
keeps 20 "one whose worktree the app could not remove"
keeps 21 "one that went into a worktree by itself"
keeps 22 "one with a worktree of its second folder"
keeps 23 "one whose worktree was made after it started"
keeps 24 "one that worked below .claude/worktrees"
keeps 11 "one with files in its scratch folder"
keeps 25 "one that left files in a scratch folder"
keeps 26 "one whose scratch folder cannot be read"
keeps 13 "one that ran on another machine"
keeps 14 "a pinned one"
keeps 16 "one that shares a pinned one's transcript"
keeps 19 "one that shares a transcript with that"
keeps 33 "another pinned one"
keeps 32 "one that shares its transcript"
keeps 31 "one that shares a transcript with that, read the other way round"

# Each session is a block that ends with its record: the clean relies on it.
assert_eq "6|0" "$(awk -F'\037' '
    $1 == "S" { if (n++ && last !~ /\/local_[^\/]*\.json$/) bad++; mid = 0; next }
    { if (mid) bad++; mid = ($2 ~ /\/local_[^\/]*\.json$/); last = $2 }
    END { if (last !~ /\/local_[^\/]*\.json$/) bad++; print n "|" bad + 0 }' "$HOME/list")" \
    "six sessions, the record last in each"
assert_eq "S|2026-05-29|Session 1|/Users/me/app" "$(TZ=UTC archived_sessions "$GLOBS" | tr '\037' '|' | grep 'Session 1|')" \
    "a session comes with its day, title and folder"
assert_ok "control characters in a title are blanks" grep -q "Esc  \[41m and newline" "$HOME/list"

# Where Claude Code keeps its history is CLAUDE_CONFIG_DIR's to say.
mkdir -p "$HOME/alt/projects/x"; echo t > "$HOME/alt/projects/x/$(sid 2).jsonl"
assert_ok "another config dir: its transcripts" grep -q "alt/projects/x/$(sid 2).jsonl" <<EOF
$( CLAUDE_DIR="$HOME/alt"; archived_sessions "$GLOBS" )
EOF
rm -rf "$HOME/alt"

# No Claude desktop: nothing, and no JavaScript started to find that out.
assert_eq "|0" "$( osascript() { echo started; }; archived_sessions "~/nowhere/*/*"; printf '|%s' "$?" )" \
    "no records: nothing is started"

# ---- register_archived -----------------------------------------------------------

reset_cats
register_archived "📦" "Archived" "D." "$GLOBS" "Claude"
assert_eq "1|sessions|0|6 sessions|Claude" \
    "$N|${CAT_METHOD[0]:-}|${CAT_DEFAULT[0]:-}|${CAT_SUMMARY[0]:-}|${CAT_PROCS[0]:-}" \
    "one unchecked row of the sessions method, counted by session, naming the app to quit"
assert_eq "$t_paths" "${CAT_PATHS[0]:-}" "...with every path"

# The rule's method and default are not the kind's to take.
RULES="$TEST_HOME/rules"; mkdir -p "$RULES"
cat > "$RULES/a.json" <<'JSON'
{ "categories": [
  { "kind": "claude-archived", "icon": "x", "name": "Archived", "method": "rm", "default": true, "desc": "d",
    "candidates": [ "~/Library/Application Support/Claude/claude-code-sessions/*/*" ] } ] }
JSON
reset_cats; parse_pattern_stream "$RULES/a.json"
assert_eq "sessions|0" "${CAT_METHOD[0]:-}|${CAT_DEFAULT[0]:-}" "a rule asking for rm, pre-selected, still gets the Trash, unchecked"

# A cdm too old to know the kind finds nothing under "paths".
sed 's/"kind": "claude-archived"/"kind": "some-future-kind"/' "$RULES/a.json" > "$RULES/old.json"
reset_cats; parse_pattern_stream "$RULES/old.json"
assert_eq 0 "$N" "unknown kind with only 'candidates' registers nothing"
rm -f "$RULES/old.json"

# ---- beside the old-transcripts row ------------------------------------------------

touch -t "$(date -v-45d +%Y%m%d%H%M.%S)" "$P/$(sid 1).jsonl" "$P/$(sid 3).jsonl" "$P/$(sid 4).jsonl"
reset_cats; parse_pattern_stream "$CDM_ROOT/rules/dev-caches.json"
t_arch=""; t_old=""
for i in $(cat_indices); do
    case "${CAT_NAME[$i]}" in
        "Archived Claude sessions") t_arch="${CAT_METHOD[$i]}|${CAT_DEFAULT[$i]}|${CAT_SUMMARY[$i]}|${CAT_PROCS[$i]}" ;;
        "Claude Code transcripts"*) t_old=$(printf '%s\n' "${CAT_PATHS[$i]}" | grep '\.jsonl$' | LC_ALL=C sort) ;;
    esac
done
assert_eq "sessions|0|6 sessions|Claude" "$t_arch" "shipped dev-caches.json: the six sessions, unchecked, to the Trash"
assert_eq "$P/$(sid 3).jsonl
$P/$(sid 4).jsonl" "$t_old" "the old-transcripts row leaves out what the archived row offers, and only that"

# A list left from an earlier scan hides nothing once the rule that made it is gone.
mkdir -p "$RULES/only"
cat > "$RULES/only/t.json" <<'JSON'
{ "categories": [ { "kind": "claude-transcripts", "name": "Old", "idleDays": 30, "candidates": [ "~/.claude/projects/*" ] } ] }
JSON
PATTERNS_DIR="$RULES/only"; ORPHAN_CONFIG_FILE=""
load_patterns
assert_eq "3 sessions" "${CAT_SUMMARY[0]:-}" "without an archived rule, the transcripts row offers its transcript too"

# ---- the details view ----------------------------------------------------------------

reset_cats; register_archived "📦" "Archived" "D." "$GLOBS" ""
CAT_KB[0]=1; CURSOR=0
t_details=$(show_details 2>&1)
assert_eq "Session 8" "$(session_rows | head -n 1 | awk -F'\037' '{ print $3 }')" "the biggest session first, by all its files"
assert_ok "the details name sessions by title" grep -q "Session 12 .*/Users/me/app" <<EOF
$t_details
EOF
assert_ok "...and say they go to the Trash" grep -q "Action: .*move to one folder in the Trash" <<EOF
$t_details
EOF

# ---- the clean -------------------------------------------------------------------------

# snapshot — every file under the two folders with its checksum, and the mode of
# every folder from the home down: putting files back must not open ~/Library up.
snapshot() {
    ( cd "$HOME" && find .claude Library -type f -exec cksum {} + | LC_ALL=C sort -k3
      find . -name .Trash -prune -o -type d -exec stat -f '%Lp %N' {} + | LC_ALL=C sort )
}
chmod 700 "$HOME" "$HOME/Library" "$APP" "$CLAUDE_DIR"

# Past the scan: 2 is unarchived and 10 resumed. 17's transcript sits in a project
# folder that is a link out of the home, where the gate refuses it.
mkdir -p "$TEST_HOME/outside"; ln -s "$TEST_HOME/outside" "$CLAUDE_DIR/projects/-linked"
mkrec 17 true; mktr 17 "$CLAUDE_DIR/projects/-linked"
reset_cats; register_archived "📦" "Archived" "D." "$GLOBS" ""
assert_eq "7 sessions" "${CAT_SUMMARY[0]:-}" "seven at scan time"
mkrec 2 false
printf '{"pid":88,"sessionId":"%s"}' "$(sid 10)" > "$CLAUDE_DIR/sessions/88.json"
t_before=$(snapshot)
CAT_KB[0]=1; CAT_SEL[0]=1; NON_INTERACTIVE=1; DRY_RUN=1
t_out=$(run_cleanup 2>&1)
assert_eq "$t_before" "$(snapshot)" "a dry run moves nothing"
assert_ok "the plan says Trash" grep -q '→ Trash .*Archived' <<EOF
$t_out
EOF
DRY_RUN=0
t_out=$(run_cleanup 2>&1)
t_bin=""; for d in "$HOME/.Trash"/*; do t_bin="${t_bin:+$t_bin$NL}$d"; done
case "$t_bin" in "$HOME/.Trash/Archived Claude sessions 20"[0-9][0-9]*) t_one=yes ;; *) t_one="$t_bin" ;; esac
assert_eq yes "$t_one" "one new folder in the Trash"
assert_eq "transcript 1|agent 28|1" \
    "$(cat "$t_bin/.claude/projects/-Users-me-app/$(sid 1).jsonl")|$(cat "$t_bin/.claude/projects/-Users-me-blog/$(sid 28)/subagents/agent-a.jsonl")|$(grep -c 'Session 1"' "$t_bin${ORG#"$HOME"}/local_$(sid 9001).json")" \
    "...with each file at the path it had"
for n in 1 8 12 15; do assert_fail "session $n's record is gone" test -e "$(rec "$n")"; done
assert_ok "unarchived since the scan: stays" test -e "$(rec 2)"
assert_ok "resumed since the scan: stays"    test -e "$P/$(sid 10).jsonl"
assert_ok "...and so does its record"        test -e "$(rec 10)"
assert_ok "a transcript the gate refuses stays" test -e "$TEST_HOME/outside/$(sid 17).jsonl"
assert_ok "...and so does its record"        test -e "$(rec 17)"
for n in 3 4 6 7 9 11 14 16 19 20 21 22 23 24 25 26 31 32 33; do assert_ok "session $n is untouched" test -e "$P/$(sid "$n").jsonl"; done
assert_ok "auto memory is untouched"         test -e "$P/memory/MEMORY.md"
assert_eq "1|1|1" "$(printf '%s\n' "$t_out" | grep -c 'trashed:.* 4 of 7 sessions, in ~/.Trash/Archived')|$(printf '%s\n' "$t_out" | grep -c 'kept:.* 1 with a file')|$(printf '%s\n' "$t_out" | grep -c 'left alone:.* 2 that changed')" \
    "the receipt: four gone, one stuck, two that changed"
assert_eq 1 "$(grep -c 'trashed:' "$LOG_FILE")" "one line in the log for the lot"
assert_ok "the run ends on where to find them" grep -q "Items moved to the Trash can be restored" <<EOF
$t_out
EOF

# The way back the receipt prints, run as printed.
t_undo=$(printf '%s\n' "$t_out" | sed -n 's/.*to undo, with Claude quit: //p' | sed $'s/\033.*//')
( eval "$t_undo" )
assert_eq "$t_before" "$(snapshot)" "the printed ditto puts back exactly what was there, and no folder changed its mode"

# The row that empties the Trash ticked as well, further down the menu: what was in
# there goes for good, what this run moves there must not.
rm -rf "$HOME/.Trash"; mkdir "$HOME/.Trash"; echo old > "$HOME/.Trash/old"
reset_cats; register_archived "📦" "Archived" "D." "$GLOBS" ""
add_category "🗑" "Trash" "D." "emptytrash" 0 "$HOME/.Trash"
CAT_KB[0]=2; CAT_KB[1]=1; toggle_all 1
run_cleanup > /dev/null 2>&1
assert_fail "with the Trash emptied in the same run: what was in it is gone" test -e "$HOME/.Trash/old"
assert_eq 1 "$(find "$HOME/.Trash" -name "$(sid 1).jsonl" | wc -l | tr -d ' ')" "...and the sessions are still there to restore"
NON_INTERACTIVE=0

# Nothing left to take: no folder in the Trash, and it says why.
rm -rf "$HOME/.Trash"
t_out=$(run_session_trash "$(rec 3)" 2>&1)
assert_eq "|1" "$(ls "$HOME/.Trash" 2>/dev/null)|$(printf '%s\n' "$t_out" | grep -c 'left alone:.* 1 that changed')" \
    "a session no longer offered: nothing moved, nothing made"

test_summary
