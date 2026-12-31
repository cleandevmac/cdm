#!/bin/bash
# .claude/settings.local.json is NEVER offered for deletion by the project scan.
#
# It is the file Claude Code keeps a repo's local permissions and settings in,
# and Claude Code has git ignore it — so the git-ignored pass finds it in nearly
# every repo it was used in, and nothing regenerates it.
#
# Its own path is the easy half. git also lists a FOLDER whose whole content is
# ignored, beside what is in it (`.claude/` and `.claude/settings.local.json`),
# and for a folder ignored by name it lists the folder alone. Trashing that
# folder takes the file with it, so each case below asserts on every offered
# path that is the file or holds it, not on the file's path only.
# see docs/DESIGN.md#env-file-exception

. "$(dirname "$0")/lib.sh"

if ! command -v git >/dev/null 2>&1; then
    printf '%-28s  skipped (no git)\n' "$T_FILE"
    exit 0
fi

LOCAL=.claude/settings.local.json

# mkrepo <name> <gitignore line>... — an empty repo in $HOME
mkrepo() {
    repo="$HOME/$1"; shift
    mkdir -p "$repo"
    ( cd "$repo" && git init -q ) || { printf '%s: git init failed\n' "$T_FILE" >&2; exit 1; }
    printf '%s\n' "$@" > "$repo/.gitignore"
}
# put <path>... — files in the current repo, with something in them
put() { local f; for f in "$@"; do mkdir -p "$repo/${f%/*}"; echo x > "$repo/$f"; done; }

# Only the local settings in .claude: git lists the folder as well as the file.
mkrepo alone "**/$LOCAL" '*.log'
put "$LOCAL" ./debug.log

# Beside a settings file the repo shares: git lists the file alone.
mkrepo shared "**/$LOCAL" '*.log'
put "$LOCAL" .claude/settings.json ./debug.log

# In a subfolder that holds nothing else of the repo's: git lists all three levels.
mkrepo sub "**/$LOCAL" '*.log'
put "pkg/$LOCAL" pkg/debug.log

# .claude ignored whole: git lists the folder and nothing in it.
mkrepo whole '.claude/'
put "$LOCAL" .claude/worktrees/w/f .claude/.hidden/f

# ...and in a subfolder with nothing else in it.
mkrepo wholesub '.claude/' '*.log'
put "pkg/$LOCAL" pkg/.claude/plans/p.md pkg/debug.log

# .claude ignored whole, with no local settings in it: an ordinary ignored folder.
mkrepo without '.claude/'
put .claude/worktrees/w/f

# .claude a link to a folder kept elsewhere, itself in no repo.
mkdir -p "$HOME/dotfiles/claude"
echo x > "$HOME/dotfiles/claude/settings.local.json"
echo x > "$HOME/dotfiles/claude/agent.md"
mkrepo linked '.claude' '*.log'
ln -s "$HOME/dotfiles/claude" "$repo/.claude"
put ./debug.log

# A folder with a build name that git lists only for the settings in it. The
# name-matched pass would delete it for good.
mkrepo named "**/$LOCAL" node_modules/
put "build/$LOCAL" node_modules/m.js

# The same name somewhere else is not Claude Code's file.
mkrepo other 'settings.local.json'
put conf/settings.local.json conf/kept.txt

# .env has the same hole: a folder with only a .env in it is listed too.
mkrepo envsub .env '*.log'
put pkg/.env pkg/debug.log

PROJECTS_ENABLED=1
GI_ON=1
GI_METHOD="trash"
PROJ_N=1
PROJ_DIRS=($'node_modules\nbuild')
PROJ_METHOD=(rm)
SCAN_ROOTS=("$HOME")
SCAN_DEPTH=6
SCAN_MAXREPOS=400
SCAN_PRUNE=(.claude)
SCAN_GROUPS=()

CAT_ICON=(); CAT_NAME=(); CAT_DESC=(); CAT_METHOD=(); CAT_DEFAULT=()
CAT_PATHS=(); CAT_KB=(); CAT_SEL=(); CAT_PMETHOD=(); CAT_SUMMARY=(); CAT_PROCS=()
N=0
scan_projects

paths=$(printf '%s\n' "${CAT_PATHS[@]+"${CAT_PATHS[@]}"}" | grep -v '^$')

# offers <repo> — what the scan would delete there, repo-relative, on one line
offers() { printf '%s\n' "$paths" | sed -n "s@^$HOME/$1/@@p" | LC_ALL=C sort | tr '\n' ' '; }

# The guarantee, over every repo at once: nothing offered is, or holds, the file.
taken=$(printf '%s\n' "$paths" | while IFS= read -r p; do
    case "$p" in (*/"$LOCAL") printf '%s ' "$p"; continue ;; esac
    [ -d "$p" ] && find -L "$p" -path "*/$LOCAL" -print
done)
assert_eq '' "$taken" 'nothing offered is, or holds, a .claude/settings.local.json'

# Each repo's exact offer. The rest of what git ignores is still there, which is
# also what proves the scan ran.
assert_eq 'debug.log ' "$(offers alone)" 'alone in .claude: the folder is not offered either'
assert_eq 'debug.log ' "$(offers shared)" 'beside a shared settings.json: not offered'
assert_eq 'pkg/debug.log ' "$(offers sub)" 'in a subfolder: no folder above it is offered'
assert_eq '.claude/.hidden .claude/worktrees ' "$(offers whole)" \
    '.claude ignored whole: the rest of it is offered, not the folder'
assert_eq 'pkg/.claude/plans pkg/debug.log ' "$(offers wholesub)" \
    '...and no folder above it'
assert_eq '.claude ' "$(offers without)" '.claude without local settings is offered as before'
assert_eq 'debug.log ' "$(offers linked)" 'a linked .claude: neither the link nor what it leads to'
assert_eq 'node_modules ' "$(offers named)" 'a build/ listed only for the settings in it is not deleted'
assert_eq 'conf/settings.local.json ' "$(offers other)" 'a settings.local.json outside .claude is offered'
assert_eq 'pkg/debug.log ' "$(offers envsub)" 'a folder listed only because of its .env is not offered'

test_summary
