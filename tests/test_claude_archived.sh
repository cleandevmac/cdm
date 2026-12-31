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
#   * a session unarchived, resumed or gone on with after the scan, while the menu
#     was open;
#   * one that may have a transcript where cdm cannot see it;
#   * the whole of a session one file of which will not move, or that Ctrl-C comes in
#     the middle of: a transcript left without its record would come back to the app's
#     list as a session of its own.
#
# And about the way back: the folder in the Trash keeps every path, so each command
# the receipt prints has to restore exactly what was there, symlinks or not, and
# never over a file that is newer.

. "$(dirname "$0")/lib.sh"

# The details view waits for a key on the terminal; here nobody presses one.
wait_any_key() { :; }

reset_cats() { CAT_ICON=(); CAT_NAME=(); CAT_DESC=(); CAT_METHOD=(); CAT_DEFAULT=()
               CAT_PATHS=(); CAT_KB=(); CAT_SEL=(); CAT_PMETHOD=(); CAT_SUMMARY=()
               CAT_PROCS=(); N=0; PARSED_OK=0; }

# new_home <name> — a home of its own, inside the sandbox: that leaves something
# outside it, for the paths the gate must refuse.
new_home() {
    HOME="$TEST_HOME/$1"; mkdir -p "$HOME"; HOME_P=$(cd -P "$HOME" && pwd -P)
    CLAUDE_DIR="$HOME/.claude"
    APP="$HOME/Library/Application Support/Claude"
    ORG="$APP/claude-code-sessions/acct-a/org-a"
    ORG2="$APP/claude-code-sessions/acct-b/org-b"
    SCRATCH="$APP/scratch-workspaces/acct-a/org-a"
    P="$CLAUDE_DIR/projects/-Users-me-app"
    Q="$CLAUDE_DIR/projects/-Users-me-blog"
    mkdir -p "$ORG" "$ORG2" "$P/memory" "$Q" "$CLAUDE_DIR/sessions"
}
GLOBS="~/Library/Application Support/Claude/claude-code-sessions/*/*"
new_home home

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

# Each session is a block that ends with its record, and those that share a
# transcript, 1 and 15 here, stand together up to an "E": the clean relies on both.
assert_eq "6|5|0" "$(awk -F'\037' '
    $1 == "S" { if (n++ && !mid && !cut) bad++; mid = cut = 0; next }
    $1 == "E" { if (!mid) bad++; units++; mid = 0; cut = 1; next }
    { if (mid || cut) bad++; mid = ($2 ~ /\/local_[^\/]*\.json$/) }
    END { if (!cut) bad++; print n "|" units "|" bad + 0 }' "$HOME/list")" \
    "six sessions in five units, the record last in each"
assert_eq "$(sid 9001) $(sid 9015)" "$(awk -F'\037' -v a="$(sid 9001)" '
    $1 == "E" { if (index(u, a)) print u; u = ""; next }
    $1 == "P" && $2 ~ /\/local_[^\/]*\.json$/ { sub(/.*\/local_/, "", $2); sub(/\.json$/, "", $2); u = u " " $2 }' "$HOME/list" \
    | tr ' ' '\n' | grep . | LC_ALL=C sort | paste -sd ' ' -)" "...two that share a transcript in one of them"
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

# snapshot — all there is in the home but its Trash: every file with its checksum,
# mode and time, and the mode of every folder, since putting files back must not
# open ~/Library up; and where every symlink points.
snapshot() {
    ( cd "$HOME" && find . -name .Trash -prune -o -type f -exec cksum {} + | LC_ALL=C sort -k3
      find . -name .Trash -prune -o -type f -exec stat -f '%Lp %m %N' {} + | LC_ALL=C sort
      find . -name .Trash -prune -o ! -type f -exec stat -f '%Lp %N %Y' {} + | LC_ALL=C sort )
}
# scan — offer what is archived now, as the one row of the menu.
scan() { reset_cats; register_archived "📦" "Archived" "D." "$GLOBS" ""; }
# undo <n> <receipt> — the n-th way back the receipt prints, run as printed.
undo() { ( eval "$(printf '%s\n' "$2" | sed $'s/\033\\[[0-9;]*m//g' | sed -nE 's/^  (to undo|if that).*(quit|then): //p' | sed -n "$1p")" ) 2>&1; }
# says <text> <receipt> — how many lines of the receipt have it.
says() { printf '%s\n' "$2" | sed $'s/\033\\[[0-9;]*m//g' | grep -c "$1"; }
# binned — every file in the Trash, by its path in the one folder there.
binned() { ( cd "$HOME/.Trash" 2>/dev/null && find . -type f | sed 's|^\./[^/]*/||' | LC_ALL=C sort ); }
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

# The folders it made are this account's alone: the second way back has the user take
# them out of the Trash, into a home folder other accounts may look into.
assert_eq "700 700 700 " "$(stat -f %Lp "$t_bin" "$t_bin/Library" "$t_bin/.claude/projects/-Users-me-app" | tr '\n' ' ')" \
    "no other account can look into the folder"
assert_eq "" "$(undo 1 "$t_out")" "the printed command runs"
assert_eq "$t_before" "$(snapshot)" "...and puts back exactly what was there, and no folder changed its mode"

# macOS lets only the app that put something in the Trash read it there. From any
# other one, the folder has to be dragged to the home folder first.
rm -rf "$HOME/.Trash"
chmod 755 "$HOME"; scan; t_before=$(snapshot)
t_out=$(run_session_trash "${CAT_PATHS[0]}" 2>&1)
assert_eq 1 "$(says 'Operation not permitted.*drag that folder from the Trash to your home folder.*pax' "$t_out")" \
    "the receipt says what to do when macOS refuses"
mv "$HOME/.Trash"/Archived* "$HOME/"
assert_eq "" "$(undo 2 "$t_out")" "the second command runs, on the folder in the home folder"
rm -rf "$HOME"/Archived*
assert_eq "$t_before" "$(snapshot)" "...and puts back exactly what was there, too"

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
assert_eq "|1|0" "$(ls "$HOME/.Trash" 2>/dev/null)|$(says 'left alone: 1 that changed' "$t_out")|$(says 'to undo' "$t_out")" \
    "a session no longer offered: nothing moved, nothing made, nothing to undo"

# ---- the way back, with symlinks in the way ----------------------------------------------

# What lies behind a symlink is filed by its real place, so that it goes back there:
# ~/.claude kept in a dotfiles folder, a project's history kept elsewhere, a project
# folder that goes by two names, and one folder of records for two accounts.
new_home linked
rmdir "$ORG2"; ln -s "$ORG" "$ORG2"
mkdir -p "$HOME/dotfiles" "$HOME/work/history"
mv "$CLAUDE_DIR" "$HOME/dotfiles/claude"; ln -s dotfiles/claude "$CLAUDE_DIR"
ln -s "$HOME/work/history" "$CLAUDE_DIR/projects/-Users-me-work"
ln -s ./-Users-me-blog "$CLAUDE_DIR/projects/-Users-me-journal"
mkrec 1 true; mktr 1
mkrec 2 true; mktr 2 "$CLAUDE_DIR/projects/-Users-me-work"
mkrec 3 true; mktr 3 "$Q"
scan; t_before=$(snapshot)
assert_eq "3 sessions" "${CAT_SUMMARY[0]:-}" "records found by two names count once"
t_out=$(run_session_trash "${CAT_PATHS[0]}" 2>&1)
assert_eq "$(printf '%s\n' "${ORG#"$HOME/"}/local_$(sid 9001).json" "${ORG#"$HOME/"}/local_$(sid 9002).json" "${ORG#"$HOME/"}/local_$(sid 9003).json" \
    "dotfiles/claude/projects/-Users-me-app/$(sid 1).jsonl" "dotfiles/claude/projects/-Users-me-app/$(sid 1)/subagents/agent-a.jsonl" \
    "dotfiles/claude/projects/-Users-me-blog/$(sid 3).jsonl" "dotfiles/claude/projects/-Users-me-blog/$(sid 3)/subagents/agent-a.jsonl" \
    "work/history/$(sid 2).jsonl" "work/history/$(sid 2)/subagents/agent-a.jsonl" | LC_ALL=C sort)" \
    "$(binned)" "behind a symlink: filed by where each file really is"
assert_eq "" "$(undo 1 "$t_out")" "...so the printed command runs"
assert_eq "$t_before" "$(snapshot)" "...and puts back exactly what was there"

# ---- what cdm cannot see, or cannot move in one go ----------------------------------------

# A transcript that is not found has aged out, unless it is in a folder that cannot be
# listed: without its record it would come back as a session of its own once it can.
# Claude Code names each such folder after the one the session ran in: 1 ran in the
# blog, 4 on a disk, and 2 and 3 elsewhere. 3 has no transcript left.
offered() { awk -F'\037' '$1 == "S" { print $3 }' "$SCAN_DIR/archived" | LC_ALL=C sort | paste -sd ' ' -; }
new_home unseen
mkrec 1 true ',"originCwd":"/Users/me/blog"'; mktr 1 "$Q"; mkrec 2 true; mktr 2; mkrec 3 true
mkrec 4 true ',"originCwd":"/Volumes/ext.1/a b"'
scan; assert_eq "Session 1 Session 2 Session 3 Session 4" "$(offered)" "every folder can be read: all four are offered"
chmod 000 "$Q"; scan; t_offered=$(offered); chmod 700 "$Q"
assert_eq "Session 2 Session 3 Session 4" "$t_offered" "one that cannot be read: not the session that ran there"
ln -s "$TEST_HOME/ejected/history" "$CLAUDE_DIR/projects/-Volumes-ext-1-a-b"; scan
assert_eq "Session 1 Session 2 Session 3" "$(offered)" "one on a disk that is not there now: nor that one"
rm "$CLAUDE_DIR/projects/-Volumes-ext-1-a-b"
mv "$CLAUDE_DIR/projects" "$HOME/elsewhere"; scan
assert_eq "" "$(offered)" "no project folders where cdm looks: nothing is offered"
mv "$HOME/elsewhere" "$CLAUDE_DIR/projects"

# To another volume mv copies and deletes, and can stop half way. Here it is the Trash
# that is on another one, the system's, since a test has no second one to write to.
ln -s /System/Library "$HOME/.Trash"
disk() { df -P "$1" | awk 'NR == 2 { print $1 }'; }    # not stat: it gives the system's and the user's volume one number
assert_fail "premise: /System/Library is on another volume" test "$(disk "$HOME/.Trash")" = "$(disk "$HOME")"
scan; assert_eq "" "$(offered)" "a Trash on another volume than the sessions: nothing is offered"
rm "$HOME/.Trash"

# ---- a session goes whole, or stays whole ------------------------------------------------

# Changed since the scan. What a session gained was never offered, and moving the
# rest would leave it behind without a record: the app would list it as a session of
# its own. So 1 stays, and 2, which shares its transcript, and 3, which one archived
# a moment ago went on from. So do 4, whose transcript is gone, as with a disk that
# was ejected, and 8 and 9, which were gone on with. 5 and 7 have names in accents, one
# in each of the two ways to write them, which must come back from the list the same.
new_home grown
mkrec 1 true; mktr 1
mkrec 2 true ",\"priorCliSessionIds\":[\"$(sid 1)\"]"; mktr 2
mkrec 3 true; mktr 3
mkrec 4 true; mktr 4
mkrec 5 true; mktr 5 "$CLAUDE_DIR/projects/-ti"$'\xe1\xba\xbf'"ng"
mkrec 7 true; mktr 7 "$CLAUDE_DIR/projects/-cafe"$'\xcc\x81'
mkrec 8 true; mktr 8; mkrec 9 true; mktr 9
scan
assert_eq "8 sessions" "${CAT_SUMMARY[0]:-}" "eight at scan time"
mktr 1 "$Q"; mkrec 6 true ",\"priorCliSessionIds\":[\"$(sid 3)\"]"; rm "$P/$(sid 4).jsonl"
echo more >> "$P/$(sid 8).jsonl"; echo more > "$P/$(sid 9)/tool-result"
touch "$(rec 5)"                                        # the app only saved its record again
t_out=$(run_session_trash "${CAT_PATHS[0]}" 2>&1)
assert_ok "a session that gained a file: its record stays"  test -e "$(rec 1)"
assert_ok "...with the transcript it had"                   test -e "$P/$(sid 1).jsonl"
assert_ok "...and the one it gained"                        test -e "$Q/$(sid 1).jsonl"
assert_ok "one that shares a transcript with it stays"      test -e "$(rec 2)"
assert_ok "...whole"                                        test -e "$P/$(sid 2).jsonl"
assert_ok "one that a session archived since went on from stays" test -e "$(rec 3)"
assert_ok "...whole"                                        test -e "$P/$(sid 3).jsonl"
assert_ok "one that lost a file: its record stays"          test -e "$(rec 4)"
assert_ok "...with what is left of it"                      test -e "$P/$(sid 4)/subagents/agent-a.jsonl"
assert_ok "one whose transcript was written to stays"       test -e "$P/$(sid 8).jsonl"
assert_ok "one whose folder gained a file stays"            test -e "$P/$(sid 9)/tool-result"
for n in 5 7; do assert_fail "session $n is gone" test -e "$(rec "$n")"; done
assert_eq "" "$(find "$CLAUDE_DIR/projects/"-[ct]* -type f)" "...with the transcripts in folders with accents"
assert_eq "1|1" "$(says 'trashed: 2 of 8 sessions' "$t_out")|$(says 'left alone: 6 that changed' "$t_out")" "the receipt: two gone, six left alone"
scan; t_out=$(run_session_trash "${CAT_PATHS[0]}" 2>&1)
assert_eq "7 sessions|1" "${CAT_SUMMARY[0]:-}|$(says 'trashed: 7 of 7 sessions' "$t_out")" "the next scan takes them as they are now"

# A file that will not move. 2's second transcript is in a folder that cannot be
# written to, and so is 3's record: what went before it comes back. 1 goes before
# them and 4 after, since the folders of records are read in order.
new_home stuck
ORG3="$APP/claude-code-sessions/acct-c/org-c"; ORG4="$APP/claude-code-sessions/acct-d/org-d"; mkdir -p "$ORG3" "$ORG4"
mkrec 1 true; mktr 1
mkrec 2 true ",\"priorCliSessionIds\":[\"$(sid 12)\"]" "$ORG2"; mktr 2; mktr 12 "$Q"
mkrec 3 true "" "$ORG3"; mktr 3
mkrec 4 true "" "$ORG4"; mktr 4
# 7 went on from 5 and from 6, which have nothing else in common, and is stuck too.
mkrec 5 true; mktr 5; mkrec 6 true "" "$ORG2"; mktr 6; mktr 17 "$Q"
mkrec 7 true ",\"priorCliSessionIds\":[\"$(sid 5)\",\"$(sid 6)\",\"$(sid 17)\"]" "$ORG4"; mktr 7
chmod 500 "$Q" "$ORG3"
scan; t_before=$(snapshot)
assert_eq "Session 5 Session 6 Session 7 " "$(awk -F'\037' '$1 == "S" && $3 ~ /[567]$/ { printf "%s ", $3 }' "$SCAN_DIR/archived")" \
    "sessions that share transcripts stay in order: the details count one for the first that has it"
t_out=$(run_session_trash "${CAT_PATHS[0]}" 2>&1)
assert_eq "$(printf '%s\n' "${ORG#"$HOME/"}/local_$(sid 9001).json" "${ORG4#"$HOME/"}/local_$(sid 9004).json" \
    ".claude/projects/-Users-me-app/$(sid 1).jsonl" ".claude/projects/-Users-me-app/$(sid 1)/subagents/agent-a.jsonl" \
    ".claude/projects/-Users-me-app/$(sid 4).jsonl" ".claude/projects/-Users-me-app/$(sid 4)/subagents/agent-a.jsonl" | LC_ALL=C sort)" \
    "$(binned)" "only sessions that could go whole are in the Trash"
for n in 2 3 7; do assert_ok "session $n has its transcript back" test -e "$P/$(sid "$n")/subagents/agent-a.jsonl"; done
for n in 5 6; do assert_ok "session $n, which one of them went on from, is whole too" test -e "$P/$(sid "$n").jsonl"; done
assert_eq "1|1|3" "$(says 'trashed: 2 of 7 sessions' "$t_out")|$(says 'kept: 5 with a file that would not move' "$t_out")|$(says 'failed to trash: ~/' "$t_out")" \
    "the receipt: two gone, five kept, and which files it was"
undo 1 "$t_out"
assert_eq "$t_before" "$(snapshot)" "with those put back, everything is as it was"
rm -rf "$HOME/.Trash"; mkrec 1 false; mkrec 4 false "" "$ORG4"
scan; t_before=$(snapshot)
t_out=$(run_session_trash "${CAT_PATHS[0]}" 2>&1)
assert_eq "$t_before" "$(snapshot)" "when no session can go, none has changed"
assert_eq "|0|0" "$(ls -A "$HOME/.Trash")|$(says 'to undo' "$t_out")|$(says trashed: "$t_out")" "...the Trash has no empty folder, and there is nothing to undo"
assert_ok "...and is still there itself" test -d "$HOME/.Trash"

# When a file cannot come back either, the run says so, and how to get it.
t_out=$( mv() { case "$1" in ("$HOME/.Trash/"*) return 1 ;; esac; command mv "$@"; }
         run_session_trash "${CAT_PATHS[0]}" 2>&1 )
assert_eq "1|2|0" "$(says "could not put back: ~/.claude/projects/-Users-me-app/$(sid 2).jsonl" "$t_out")|$(says 'pax' "$t_out")|$(says trashed: "$t_out")" \
    "what stays in the Trash is named, with the ways back"
undo 1 "$t_out"
assert_eq "$t_before" "$(snapshot)" "...and they work"

# Nor does one come back over a file that took its place.
rm -rf "$HOME/.Trash"
t_out=$( mv() { command mv "$@" || return 1; case "$1" in ("$P/$(sid 2).jsonl") echo new > "$1" ;; esac; }
         run_session_trash "${CAT_PATHS[0]}" 2>&1 )
assert_eq "new|1" "$(cat "$P/$(sid 2).jsonl")|$(says "could not put back: ~/.claude/projects/-Users-me-app/$(sid 2).jsonl" "$t_out")" \
    "a new transcript is not overwritten by the old one"
assert_eq "transcript 2" "$(cat "$HOME/.Trash"/Archived*"/.claude/projects/-Users-me-app/$(sid 2).jsonl")" "...which is still in the Trash"
undo 1 "$t_out"
assert_eq new "$(cat "$P/$(sid 2).jsonl")" "...nor does the printed command do that"
chmod 700 "$Q" "$ORG3"

# Ctrl-C, or a closed window, in the middle: the session at hand is finished, the rest
# stay, and the receipt still comes, in the log too. The signal is sent from the first
# mv, which is as long as it takes to be in the middle of a session. TERM stands in for
# Ctrl-C's INT: they share a trap, and a suite run in the background starts with INT
# ignored, which bash cannot trap then.
new_home cut
for n in 1 2 3; do mkrec "$n" true ",\"priorCliSessionIds\":[\"$(sid $((10 + n)))\"]"; mktr "$n"; mktr $((10 + n)) "$Q"; done
scan; t_before=$(snapshot)
t_out=$( mv() { command mv "$@"; [ -e "$TEST_HOME/sent" ] || { : > "$TEST_HOME/sent"; sh -c 'kill -TERM $PPID'; }; }
         run_session_trash "${CAT_PATHS[0]}" 2>&1 ); t_status=$?
assert_eq "5|1|1|0" "$(binned | wc -l | tr -d ' ')|$(says 'trashed: 1 of 3 sessions' "$t_out")|$(says 'stopped: 2 still in place' "$t_out")|$(says 'left alone' "$t_out")" \
    "Ctrl-C: the session at hand goes whole, the others stay"
assert_eq 130 "$t_status" "...and the rows after this one are not cleaned"
undo 1 "$t_out"
assert_eq "$t_before" "$(snapshot)" "...and the printed command puts it back"

# The terminal sends it to every process of the run: cdm, this row's subshell and tee.
rm -rf "$HOME/.Trash"; set -m
( set +m; trap 'exit 129' HUP
  mv() { command mv "$@"; [ -e "$TEST_HOME/closed" ] || { : > "$TEST_HOME/closed"; kill -HUP 0; }; }
  LOG_FILE="$TEST_HOME/cut.log"; NON_INTERACTIVE=1; CAT_KB[0]=1; CAT_SEL[0]=1
  run_cleanup; echo "went on" ) > "$TEST_HOME/cut.out" 2>&1 &
wait $!; t_status=$?; set +m
t_out=$(cat "$TEST_HOME/cut.log")
assert_eq "129|0" "$t_status|$(says 'went on' "$(cat "$TEST_HOME/cut.out")")" "a closed window ends the run"
assert_eq "5|1|1" "$(binned | wc -l | tr -d ' ')|$(says 'trashed: 1 of 3 sessions' "$t_out")|$(says 'stopped: 2 still in place' "$t_out")" \
    "...after the session at hand, and the log has the receipt"
undo 1 "$t_out"
assert_eq "$t_before" "$(snapshot)" "...with the way back"

# It reaches mv as well. mv_cut is a mv that gets it, along with cdm, each time it runs
# that $CUT names, before it has moved anything: it dies of it, unless cdm sees to that.
# A session takes five here. When the third is killed, the two before it come back, the
# session is whole, and no file is blamed. On their way back, nothing may kill them.
mv_cut() {
    T_MV=$((T_MV + 1))
    case " $CUT " in
        *" $T_MV "*) sh -c 'kill -TERM $PPID $$; exec /bin/mv "$@"' sh "$@" ;;
        *) command mv "$@" ;;
    esac
}
rm -rf "$HOME/.Trash"
for CUT in 3 "3 4 5"; do
    t_out=$( T_MV=0; mv() { mv_cut "$@"; }; run_session_trash "${CAT_PATHS[0]}" 2>&1 )
    assert_eq "$t_before" "$(snapshot)" "Ctrl-C reaches mv ($CUT): its session is whole"
    assert_eq "1|0|0|0|0" "$(says 'stopped: 3 still in place' "$t_out")|$(says 'failed to trash' "$t_out")|$(says 'kept' "$t_out")|$(says 'to undo' "$t_out")|$(says 'could not' "$t_out")" \
        "...and the receipt blames no file"
done
# Once the files of one that would not move are back, Ctrl-C is heard again. The eighth
# mv is one of session 2's: 1 takes five or seven, there and back.
t_out=$( T_MV=0; CUT=8; mv() { case "$1" in ("$Q/$(sid 11).jsonl") T_MV=$((T_MV + 1)); return 1 ;; esac; mv_cut "$@"; }
         run_session_trash "${CAT_PATHS[0]}" 2>&1 )
assert_eq "1|1|$t_before" "$(says 'kept: 1 with a file that would not move' "$t_out")|$(says 'stopped: 2 still in place' "$t_out")|$(snapshot)" \
    "Ctrl-C after a session came back ends the run too"
# Ctrl-C while cdm takes its second look: nothing goes.
t_out=$( osascript() { command osascript "$@"; /bin/bash -c 'kill -TERM "$PPID"'; }; run_session_trash "${CAT_PATHS[0]}" 2>&1 )
assert_eq "1|0|$t_before" "$(says 'stopped: 3 still in place' "$t_out")|$(says 'to undo' "$t_out")|$(snapshot)" "Ctrl-C during the second look: all stay"
# The list that look makes, cut short: a full disk is what brings people to cdm.
t_out=$( osascript() { command osascript "$@" | sed '$d' | sed '$d'; }; run_session_trash "${CAT_PATHS[0]}" 2>&1 )
assert_eq "1|0|$t_before" "$(says 'left alone: 3' "$t_out")|$(says 'to undo' "$t_out")|$(snapshot)" "a list that ends in the middle of a session: all stay"
# One killed after it has moved its file: what it did counts, not what it returns.
t_out=$( mv() { command mv "$@"; return 130; }; run_session_trash "${CAT_PATHS[0]}" 2>&1 )
assert_eq "1|0" "$(says 'trashed: 3 of 3 sessions' "$t_out")|$(says 'failed to trash' "$t_out")" "a file that has moved has moved, whatever mv says"
undo 1 "$t_out"
assert_eq "$t_before" "$(snapshot)" "...and the way back has them all"

# Under sudo the receipt shows in another account's terminal, whose ~ is not this one.
# And after this row, Ctrl-C ends the clean of the next one at once, as it does elsewhere.
rm -rf "$HOME/.Trash"
t_out=$( CDM_ACCOUNT=bob; run_session_trash "${CAT_PATHS[0]}" 2>&1; trap )
assert_eq "1|0" "$(says 'to undo, as bob, with Claude quit: cd ' "$t_out")|$(says 'stop=1' "$t_out")" "the receipt says whose sessions they are, and leaves no trap behind"

# trash_into by itself: only what the gate accepts, never over what is there already,
# and only what has a place below the home folder, since that is where the way back
# puts it. The gate also accepts this user's temp folders (docs/DESIGN.md#user-folder).
mkdir -p "$HOME/Documents/claude"; echo x > "$HOME/Documents/claude/f"
assert_fail "trash_into: what the gate refuses is refused" trash_into "$HOME/.Trash/T" "$HOME/Documents/claude/f"
assert_ok   "...and stays"                                  test -e "$HOME/Documents/claude/f"
mkdir -p "$HOME/a"; echo one > "$HOME/a/f"; trash_into "$HOME/.Trash/T" "$HOME/a/f"; echo two > "$HOME/a/f"
assert_fail "trash_into: a name that is taken is refused" trash_into "$HOME/.Trash/T" "$HOME/a/f"
assert_eq "one|two" "$(cat "$HOME/.Trash/T/a/f")|$(cat "$HOME/a/f")" "...and both files are still there"
USER_FOLDER="$TEST_HOME/folder"; mkdir -p "$USER_FOLDER/T"; USER_FOLDER=$(cd -P "$USER_FOLDER" && pwd -P); echo x > "$USER_FOLDER/T/f"
assert_ok   "premise: the gate accepts a file in the temp folder" is_safe_target "$USER_FOLDER/T/f"
assert_fail "trash_into: one with no place below the home folder is refused" trash_into "$HOME/.Trash/T" "$USER_FOLDER/T/f"
assert_ok   "...and stays"                                  test -e "$USER_FOLDER/T/f"
USER_FOLDER=""

test_summary
