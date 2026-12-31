# cdm — design notes

Why `cdm` is written the way it is. `cdm` itself holds the code and a one-line
summary per function; the reasoning lives here, so the script that gets piped
into a user's shell stays readable as a program.

Each section is linked from the corresponding site in `cdm` as
`see docs/DESIGN.md#<anchor>`. Ordered as the code is, top to bottom.

This file is not a tutorial and not an API reference — it is the record of the
non-obvious constraints, and of the bugs that established them. If you are about
to "simplify" something in `cdm` that looks convoluted, look for it here first.

<a id="what-cdm-is"></a>
## What cdm is

CleanDevMac (cdm) — https://cleandevmac.github.io
Interactive macOS cleanup for developer caches, build artifacts, temp data,
leftover data from uninstalled apps, and regenerable folders in your code repos.

What it does:
  1. Reclaims space from regenerable caches / build output (Xcode, Go, Node,
     Gradle, Maven, Cargo, Python, Homebrew, Electron & browser caches, ...),
     including what sits in your own temp folders: clang's module cache and the
     app copies a killed Chrome leaves behind.
  2. Offers, unchecked, installed SDK pieces that download again (PlatformIO
     toolchains, Android NDK and older build-tools, idle AVDs' system images,
     extra Rust toolchains, Rust's offline docs), old Claude Code transcripts and
     the sessions archived in Claude desktop.
  3. Clears project junk in your repos (node_modules, dist, build, target,
     __pycache__, or anything your .gitignore ignores).
  4. Surfaces leftover data from apps that are no longer installed.

Everything it can clean is described by JSON "rule" files (see the rules/
directory of the cleandevmac/cdm repo). The tool reads them from a local
folder, or downloads them, so it also runs standalone:

  curl -sSL https://github.com/cleandevmac/cdm/releases/latest/download/cdm | bash

Nothing is deleted without an itemized confirmation. Caches / build output are
removed permanently (they regenerate); orphaned app data, git-ignored files, old
Claude Code transcripts and archived Claude sessions are moved to the Trash so
they can be restored; a Rust toolchain, or a toolchain's offline docs, is removed
by rustup itself.
--dry-run only looks.

<a id="sudo-accounts"></a>
## Every account, under sudo

`curl … | sudo bash` cleans every user account on the Mac, one after another.
A Mac with several accounts logged in at once (fast user switching) keeps most
of the disk the owner cannot reach in the other homes.

**Root deletes nothing.** Run as root, cdm never scans or deletes anything
itself. It becomes a dispatcher: it lists the accounts (`account_rows`), stages
one root-owned copy of itself and the rules, and runs that copy once per
account, **as that account's own user** (`run_accounts`). Each of those runs is
an ordinary cdm run: the same scan, menu, confirm and `is_safe_target`, its own
`~/.cleandevmac/clean.log`, its own `~/.Trash`. Nothing below the dispatcher
changes. The alternative, root walking every home and deleting, would be wrong
four ways:

- root bypasses every permission, so `is_safe_target`'s containment checks
  would be the only thing between a rule and another user's files;
- every file root writes into a home (the log, `~/.cleandevmac`, a staged
  rules copy) would be root-owned and lock that user out of it;
- `git`, `rustup`, `docker` and friends would run as root, against that
  account's repos and toolchains, leaving root-owned files behind;
- "move to the Trash" would go to root's Trash, not the account's, so nothing
  would be recoverable where the user looks for it.

**The stdin copy.** Under `curl … | sudo bash` the script is stdin and nothing
is on disk, but each account's run needs a file to read. The block right after
`set -u` handles that case (root, and `BASH_SOURCE[0]` empty): it makes a
`/private/tmp/cdm.XXXXXX` and writes the rest of the script there. bash reading
a script from a pipe reads only up to the end of the current command, so a
`cat` inside the `if … fi` gets exactly the rest of the script; the copy starts
with `#!/bin/bash` and `set -u` in place of the block. Under
`sudo bash -c "$(curl …)"` the whole script is `BASH_EXECUTION_STRING`. Then it
runs the copy with stdin from `/dev/null`, removes the copy's folder once that
run ends, and exits with its status. Not `exec`: the copy can exit before its
own cleanup trap is set (`--help`, a bad option, a `--user` error), and the
folder would be left in `/private/tmp`. The `[ ! -t 0 ]` guard is for
`sudo bash` typed at a prompt with no script at all: `cat` would wait on the
keyboard forever. With neither source it says how to run it from a file.

**Where root stages, and with what modes.** Root runs system tools only
(`PATH=/usr/bin:/bin:/usr/sbin:/sbin`) and stages in `/private/tmp`, never in
its own `$TMPDIR`: root's `/var/folders/…/T` is mode 700, so no account could
read the copy. When root runs from the bootstrap's copy it reuses that folder
as its `SCAN_DIR` only when the path is exactly `/private/tmp/cdm.??????/cdm`
and the folder is a real directory (not a symlink) owned by root; an inherited
`SCAN_DIR` is never used, since `cleanup_on_exit` `rm -rf`s it. The folder is
`711` (each account can open the two known paths in it, but not list it), the
rules folder `755`, the copy and every rule file `644`; everything else root
writes there (the index scratch file, each account's login-shell probe) is written
under umask 077. The copy does **not** look for rules in `../rules` next to it:
that is `/private/tmp/rules`, which any local user can create, and a planted
rules file there would drive every account's clean. `script_dir_for` returns no
folder for a script inside `$SCAN_DIR`, and each account's run is handed the
staged rules with `--patterns`. For the same reason `resolve_patterns` refuses a
file name in `index.json` that holds a `/` or starts with `.`: root does that
copy, and `../x` would write outside the staging folder.

**One rule set for every account.** Root resolves the rules once, the usual way
(`--patterns`, the folder next to the script, `~/.cleandevmac/rules` of root's
`$HOME`, then the network), and every account's run gets that same set through
`--patterns`. An account's own `~/.cleandevmac/rules` is therefore not used
under sudo.

**The clean environment.** Each run is
`as_account <uid> <name> /usr/bin/env -i <ENV> /bin/bash <copy> <ARGS>`, from a
subshell that first `cd`s to the account's home (root's cwd is often a folder
the account cannot enter). ENV is exactly `HOME`, `USER`, `LOGNAME`, `SHELL`
and `PATH` for that account, its `RUSTUP_HOME` when its login shell sets one,
`TERM`, the `LANG`/`LC_*` variables that are set,
`NO_COLOR` if set, and `CDM_ACCOUNT`, `CDM_ACCOUNT_POS` (`i/n`) and
`CDM_SUDO_BY`. Nothing else crosses over: no `TMPDIR` (the run picks the
account's own with `getconf DARWIN_USER_TEMP_DIR`), no other `CDM_*`. ARGS are
the flags the user typed (`-n`, `-y`, `-p`, `--no-color`) and `--patterns`.
`CDM_ACCOUNT` puts the account in the menu title; `CDM_SUDO_BY` adds
`Run with sudo by <who>` to the log receipt.

**Stdin is the terminal.** Each run's stdin is root's fd 3: the terminal, or
`/dev/null` when there is none. sudo 1.9 runs the command in a pty of its own,
and when sudo's stdin is not a terminal and sudo does not lead its process
group (it was started from a script), sudo takes itself for a background job
and starts the command in the background of that pty. The command's first
`stty` is then stopped by SIGTTOU. sudo hands it the pty and continues it, and
on macOS that `stty` returns EINTR with nothing set. With stdin from
`/dev/null` that `stty` was `mute_keys`'s: the mute never took, and
`unmute_keys`'s `cat` before the menu met a terminal still in line mode and
waited for a whole line, so the first account's run hung after its "Max
reclaimable" line. With the terminal on stdin, sudo runs the command in the
foreground of its pty, as it does when typed at a prompt. The login-shell probe keeps
`/dev/null`: it must not read keys. `mute_keys` and `unmute_keys` guard against
the same failure on their own (see #typeahead).

**The login-shell probe.** cdm's PATH decides whether `docker`, `rustup` and
every `keptByCommand` command exist for that account, and `RUSTUP_HOME` where its
toolchains are, so `account_env` asks the account's own login shell (only `zsh`,
`bash`, `sh`, `ksh`, `dash`): it runs `ACCOUNT_PROBE` —
`"$shell" -l -c 'printf "\nCDM_PATH=%s\nCDM_RUSTUP_HOME=%s\n" "$PATH" "${RUSTUP_HOME-}"'`
— as the account, with a clean environment, stdin from `/dev/null` and fd 3
closed, and takes the last `CDM_PATH=` and `CDM_RUSTUP_HOME=` lines, so a
dotfile's banner cannot pass for either. The
5 s limit lives inside `ACCOUNT_PROBE`, which kills the login shell itself:
sudo gives the probe a pty of its own and relays this terminal's keys to it, so
`bounded` — which can only kill sudo's parent — would leave sudo running and
feeding a hung shell the keys typed at the next prompt. `bounded` (10 s) stays
as the backstop; `tests/test_account_probe.sh` pins the limit with a fake shell
that hangs. The output goes to a file, never through `$(…)`: a hung dotfile's
orphaned child would hold that pipe open. The login PATH's entries come first, then the
usual places (`~/.local/bin`, `~/.cargo/bin`, `~/.docker/bin`, `~/bin`,
Homebrew, `/usr/local/bin` and the system folders); relative entries and
repeats are dropped. `RUSTUP_HOME` crosses over only when that shell sets an
absolute one. Root's own never does, and an account whose shell sets none looks
in `~/.rustup`, as rustup would ([rustup-home](#rustup-home)). Its limit: a PATH
or `RUSTUP_HOME` set only in `.zshrc` (an interactive shell's file) is not seen.
A command missed that way can only make cdm offer an extra orphan row, and
orphan rows are never pre-selected and only go to the Trash; a `RUSTUP_HOME`
missed that way only leaves that home's toolchains unoffered.

**`launchctl asuser`.** Plain `sudo -u` keeps the caller's launchd bootstrap
(the invoking user's login session), so per-user services may answer for the
wrong account: LaunchServices (`lsregister -dump`, which feeds the installed-app
list that decides what counts as orphaned) and Spotlight (`mdfind`).
`launchctl asuser <uid>` (root only) runs the command in that account's own
bootstrap first, then `sudo -u` switches the user; that pairing is the usual way
admin tooling runs a command as a logged-in user. An account with no session
makes `launchctl asuser <uid> /usr/bin/true` fail, and plain `sudo -u` is used.
`as_account` holds this choice and nothing else does, so it can change in one
place. Either way a wrong installed-app list can only add orphan rows, which are
never pre-selected and only go to the Trash (`register_orphans`: method
`trash`, default 0).

**Between accounts, and stopping.** With more than one account and a terminal,
root asks before each one (`account_ask`): Enter scans, `s` skips, `q` or Esc
stops; any other key asks again, so one stray key does not end the run. Root's
branch in the main flow comes before `sweep_stale_scan_dirs` and before
`mute_keys`, so root never sweeps `/private/tmp` and its terminal is never left
muted for that prompt. sudo 1.9 gives every command its own pty, so Ctrl-C
reaches only the account's run, and root sees it only as that run's exit
status: 129, 130 or 143 stops the loop and ends root with that status. Any
other status (1 is normal: nothing selected, a dry run) moves on to the next
account.

**What root writes and deletes.** Only its own `/private/tmp/cdm.XXXXXX`: the
copy, the staged rules, scratch files, all removed by `cleanup_on_exit` on the
way out. Root makes no `~/.cleandevmac` (under sudo `$HOME` is usually still
the invoker's), and runs no cleanup of its own.

`--user NAME` (repeatable) limits the run to those accounts, in the dispatcher's
order. Without sudo a name other than your own is an error that prints the sudo
command; your own name changes nothing.

`tests/test_accounts.sh` shadows `dscl`, `id`, `launchctl` and `sudo` with shell
functions and asserts the argv root would run; no test needs root.

<a id="frame-literals"></a>
## The frame is built from literals, not escape text

Control sequences the menu's own layout is built from. Unlike the colours they sit
beside in `cdm`, these are structural, not decoration — `--no-color` must never
blank them — so they live outside that branch.

They are LITERAL characters, not the escape *text* "\033[K". The menu frame is
assembled out of category names and repo paths, and `printf "$frame"` would read
that data as a format string: a directory legitimately named `ha\nck` would emit
a real newline (pushing the frame past the bottom of the screen, so it scrolls on
every repaint) and one named `esc\033[41m` would inject raw escape sequences into
the terminal. Building the frame from literals lets render_menu print it with
`printf '%s'`, where a name is only ever data.

<a id="locale-pin"></a>
## The LC_CTYPE pin

Pin a UTF-8 ctype for this script's own string math. bash 3.2 makes ${#s} and
${s:0:n} count BYTES rather than characters unless LC_CTYPE says UTF-8 — and
piped from curl the locale is whatever the user's shell happened to export,
which is nothing at all over plain ssh, from launchd/cron, or with Terminal's
"Set locale environment variables on startup" unchecked. The whole TUI measures
and slices text with those two operators, so under a C ctype every rule's
description gets cut mid-em-dash into a replacement glyph and the keys line
mis-measures itself. Only LC_CTYPE is set: collation stays the user's business,
and the commands that need a locale of their own — the `LC_ALL=C sort` calls that
want byte order, including every `sort -u`, and the `LC_ALL=C awk` calls that
format sizes — still say so per-command. See [`sort -u`](#sort-u-collation) and
[#numeric-format](#numeric-format) for why each of those stayed per-command.

<a id="sort-u-collation"></a>
## `sort -u` compares by collation, not by bytes

`sort -u` drops a line that compares equal to the line before it, and "equal"
means strcoll, not memcmp. The ctype pin above deliberately leaves LC_COLLATE to
the user, so an unpinned `sort -u` lets the user's environment decide which of
cdm's own lines to discard. Four sites did. Measured on macOS (BSD sort):

    printf 'cafe\xcc\x81\ncafe\xcc\x80\ncafe\xcc\x88\n' | sort -u   # en_US.UTF-8 -> 1 line
    printf 'cafe\xcc\x81\ncafe\xcc\x80\ncafe\xcc\x88\n' | LC_ALL=C sort -u        # -> 3 lines

Those are café, cafè and cafë spelled NFD — an ASCII base plus a combining mark.
Three different names; two silently stop existing. NFD is not a curiosity: it is
what git returns with `core.precomposeunicode=false`, and what arrives from
Linux-authored repos, rsync and zip archives. Nothing has to normalise anything.

The mechanism is worth stating precisely, because the two obvious readings are
both false and each mis-states the blast radius in a different direction. It is
**not** truncation at the first uncollatable character — `ab<SHY>c` and
`ab<SHY>d` stay distinct. It is **not** "an identical ASCII skeleton collapses"
— `abc` and `ab<SHY>c` stay distinct too. What actually happens: every character
missing from the locale's collation table collates as one shared weight, so two
uncollatable characters are indistinguishable **from each other**, and never
from a plain ASCII line. Hence `ab<SHY>c` == `ab<ZWSP>c`, while `abc` matches
neither. The uncollatable set is not exotic — the combining marks, NBSP, U+2010
and the zero-width family are all in it.

All four sites take `LC_ALL=C` rather than only the ones where loss is provably
reachable, because -u's contract is de-duplication and byte-distinct lines are
not duplicates:

* `flush_project_category`'s summary — real filenames, so non-ASCII is routine.
  A collapse drops a name from the "what's inside" blurb, whose entire job is to
  say what is in there. This is the one site with a user-visible **ordering**,
  the only argument for keeping the user's collation; it loses, because the
  blurb is a junk-name list nobody navigates and byte order is what the rest of
  cdm already sorts by. It is also the only site reachable as a unit test, and
  so the only one whose pin is proven by behaviour rather than by inspection.
* `scan_projects`' uniq_names — feeds `find -name`, so a dropped name is a
  directory never scanned. Every shipped rule is ASCII today, but rules are data
  and adding a target is meant to be a JSON edit.
* `build_installed_set`'s INSTALLED list — `defaults read` returns arbitrary text, so
  non-ASCII reaches it and lines really can be dropped. See below.
* `register_orphans`' bid list — a dropped bid loses its whole orphan group.

INSTALLED earns its own note, because a line lost there is the only one that
could delete a **live app's** data: `bid_is_kept`'s `grep -qxF "$bid"` is what
answers "this app is installed, leave it alone", and a false answer trashes it.
That was already safe, but not for either reason previously offered. "Its
consumers are order-independent" is a non-sequitur — order-independence defends
against reordering, not loss. "A collapse preserves the ASCII skeleton" is
simply false, per the mechanism above. The real protection is that a pure-ASCII
line cannot collapse with anything: any line that could collide with it carries
the shared uncollatable weight, which no ASCII line's key has. Exhaustively, all
2800 byte-distinct strings of length 1–4 over `{a,A,b,0,.,-,_}` survive `sort -u`
under both C and en_US.UTF-8, and the two sets are identical.

That argument had one seam, which is why the pin beats the proof — and the seam is
worth keeping on record, because it is the reason the pin stays even now that the
seam is closed. The proof needs every looked-up id to be ASCII, and enforcing that
was once `looks_like_bundle_id`'s `*[!A-Za-z0-9._-]*` — a bracket range, hence
`LC_COLLATE`-dependent in exactly the way [the display-columns
note](#display-columns) describes. It *accepted* `com.café.app` under en_US.UTF-8
while rejecting it under C, so a non-ASCII id could reach `bid_is_kept`, and two
installed apps whose ids differed only by a combining mark would collapse and
orphan a live one. That needed two such apps to exist, so it was never a
real-world loss — but the safety of a deletion should not rest on a coincidence
about which strings Apple ships.

That guard is now `is_ascii` composed with a character class
([#bundle-id-shape](#bundle-id-shape)), so the seam is shut at the source and the
ASCII premise holds under every locale. The pin still stays, for the reason the
whole section rests on rather than this one: `-u`'s contract is de-duplication,
and byte-distinct lines are not duplicates. A proof that depends on some *other*
function continuing to reject non-ASCII is a proof with a live dependency; the
pin is what makes this site correct on its own terms, and it is the layer that
would still hold if that guard ever loosened.

The general lesson matches the display-columns bug: this failed **quietly**. No
error, no wrong-looking output — just fewer lines than went in, on inputs nobody
tests with. `sort -u` is the only sort in cdm whose output depends on the
comparison being byte-exact; plain `sort` merely reorders, and `awk '!seen[$0]++'`
(used for the same job in `scan_projects`) de-duplicates on bytes and is immune.

<a id="numeric-format"></a>
## Sizes are formatted under LC_ALL=C, per command

human_kb formats with awk's `printf "%.2f GB"`, and `%f` writes whichever decimal
separator LC_NUMERIC names. Under a European locale that is a comma, so the menu
rendered `1,00 GB` — in a UI that is otherwise English throughout. That is the
argument for pinning rather than localizing: cdm is not translated. The label
beside that number says "Reclaimable", the receipt it lands in is English, and
every other number the tool prints is an integer with no separator at all. A
comma there is not a translation, it is the single localized glyph in an English
sentence — and it would make the format of `~/.cleandevmac/clean.log` depend on
which shell happened to launch the run. Localizing the UI is a real project; it
does not start with the decimal point.

Two things about *how* it is pinned, both load-bearing:

- **LC_ALL, not LC_NUMERIC**, because LC_NUMERIC loses to it. LC_ALL outranks
  every other LC_* in the process that reads it, so `LC_NUMERIC=C awk` still
  prints `1,50` for anyone who exports `LC_ALL=de_DE.UTF-8` outright. That same
  precedence is what sinks the top-level version of this fix: the LC_CTYPE pin
  above deliberately leaves an exported LC_ALL alone when it already names a
  UTF-8 locale, so an exported `LC_NUMERIC=C` sitting beside it would be dead on
  arrival. Making a top-level LC_NUMERIC pin actually bite would mean
  neutralizing LC_ALL — re-expanding it into the individual categories, to
  preserve the collation the pin promises to leave the user — which is a lot of
  machinery to buy a decimal point.
- **Per-command**, because that is already the convention (`LC_ALL=C sort`), and
  it leaves the pin's stance where it was: cdm sets one category for its own
  string math, and anything needing a fixed locale asks at the call site.

Only human_kb needs it. human_to_kb's awk is deliberately left bare: its `%d`
emits no separator, and the number it parses (`1.8`) is interpolated into the awk
*source*, where the decimal point is a period regardless of locale. Guarding it
would add a line that no test could ever fail.

bash's own printf is not an escape hatch either — it reads `%f` through the same
LC_NUMERIC, and worse, under de_DE it cannot even parse `1.5` as *input*
(`printf: 1.5: invalid number`); it wants `1,5`.

<a id="disk-status"></a>
## Disk status

`disk_stats` reads the volume holding `$HOME` into `DISK_TOTAL_KB`,
`DISK_USED_KB` and `DISK_FREE_KB`; `disk_line` renders the three. It runs
*before* the scan and again after a clean, which is the whole point: "freed
3.4 GB" means very little on its own, and a tool that reclaims disk should say
what the disk actually looks like on both sides of the operation. Every number
cdm reports is otherwise a measurement of things it might delete — this is the
one that belongs to the machine.

Four decisions in a ten-line function:

- **`df "$HOME"`, not `df /`.** Since Catalina the root is its own read-only
  system volume, so `/`'s *Used* is the ~12 GB of macOS itself; a data volume
  with 143 GB on it reports as 15% used. `$HOME` is also simply the right
  question — it is where every path cdm touches lives, and a home on an external
  or secondary volume is answered correctly for free. (On a stock single-
  container APFS Mac the two volumes share a capacity and a free figure, so this
  choice is *unobservable* there and no test can pin it. It is still wrong on
  the machines where it differs, which is why it is written this way.)
- **`used` is derived as `total - avail`, never df's `Used` column.** On APFS
  those two do not reconcile: snapshots, purgeable space and the sibling system
  volume all sit in the difference. Three numbers printed side by side on one
  line have to add up, and the two a user can act on are capacity and free.
- **`-P`.** POSIX output puts each filesystem on exactly one record. Without it
  a long device name wraps onto its own line and the numbers land on record 3,
  where `NR==2` finds a device name to parse as a size. `-k` for KiB, the unit
  every other size in the tool is already in.
- **Both fields are validated as bare decimal digits**, and a refusal zeroes all
  three globals rather than leaving a half-parse. `disk_line` and the menu row
  both key off `DISK_TOTAL_KB > 0` to decide whether there is anything to show,
  so a partial answer would print a row claiming a 0 KB disk. Note that
  `$(( ))` would happily read `0x10` as 16 — "numeric enough for arithmetic" is
  not the same question as "a size df measured".

`disk_stats` sets globals, so it must be called from the parent shell; inside
`$(...)` the assignments die with the subshell, the same trap
`compute_sizes_write` documents. `disk_line` therefore *formats only* and never
refreshes — it is called from inside command substitutions all over the script,
and a refresh there would be silently lost.

The line printed under the disk line, when there is one, is the
[restart estimate](#restart-estimate).

<a id="restart-estimate"></a>
## What a restart would free

A Mac can sit at 0.4 GB free with nothing left for any cleaner to find, and come
back from a restart with 36 GB free. What a restart releases is not files cdm
can delete, so the disk line is followed — only when it matters — by one more:

    ↳ A restart would free about 36.20 GB: 14.00 GB of swap, 20.10 GB of temp files, …

Three parts, each measured, none deleted:

- **Swap** is the VM volume's own `Used` column, from `df -Pk "$HOME"
  /System/Volumes/VM`. It counts only when that volume shares `$HOME`'s APFS
  container — only then is it inside the "used" the line above prints. The
  container is the device name minus its `s<N>…` suffix: `/dev/disk3s5` and
  `/dev/disk3s6` are both `disk3`'s, and `disk12` must not read as `disk1`,
  which is why the strip is `%%s[[:digit:]]*` (the longest suffix starting at an
  `s` followed by a digit) and not "everything from the first digit". The VM
  row must also be mounted at `/System/Volumes/VM`: for a path that is not its
  own mount, df answers for whichever volume contains it. Not `sysctl
  vm.swapusage`, which writes its decimal separator in the locale (`4096,00M`
  under `de_DE`) — the bug [numeric-format](#numeric-format) records shipping.
- **Temp files** are the two folders macOS empties at boot: the per-user
  `DARWIN_USER_TEMP_DIR` and `/private/tmp`. Checked on a Mac fifteen minutes
  after a restart, neither held anything older than the boot, while
  `/private/var/tmp` still held files from before it — so that one is left out.
  A folder counts only if it is on `$HOME`'s volume, and its `du` is `bounded`:
  a temp folder a runaway process filled can hold millions of files.
- **Deleted files still held open.** A file deleted while an app has it open
  keeps its blocks until the app closes it. `lsof -a +L1 <mount>` lists them —
  `-a` because lsof ORs its selections by default, and without it this is every
  open file on the volume. lsof prints one record per *handle*, and a single
  deleted plist cache was seen open in dozens of processes at once, so each
  file counts once, by device and inode. The three biggest holders are named,
  but only once the part reaches 1 GiB (`RESTART_HOLDERS_MIN_KB`): below that
  they are daemons nobody can quit (`linkd`, `sharingd`). lsof sees only the
  user's own processes, so the figure is a floor.

The line prints only when the total is at least 100 MiB (`RESTART_NOTE_MIN_KB`)
**and** at least the free space — the point past which a restart gives back
more than any clean can. Since the second condition already confines it to a
nearly full disk, the floor only keeps it from reporting crumbs: on a Mac with
121 MB free, 300 MB that a restart releases is worth a line. (It was 1 GiB, and
the holders shared it; they keep 1 GiB as a constant of their own, because a
lower floor would start naming daemons as apps to quit.) A healthy disk (5 GB
of swap, 54 GB free) gets no line. cdm restarts nothing and quits nothing; the
held-open part is the one a user can free without a restart, by quitting the
apps it names.

The menu repeats the line in a dim row under its status row. Printed only
above the scan, it vanished behind the menu's alternate screen for exactly the
stretch in which the user decides what to clean — the moment it is for. It is
kept in `RESTART_NOTE`, so a frame formats it without measuring anything, and
`refresh_restart_note` measures again on a rescan after a clean, which moved
the free space the line is compared against. It is one more row of chrome (see
[the chrome note](#menu-chrome)), and the first a short window sheds.

The three cost about half a second together (lsof itself 0.1 s), and a part
that cannot be measured stays at 0 rather than failing the line. Like
`disk_stats`, `restart_stats` and `refresh_restart_note` set globals and are
called from the parent shell; `restart_line` formats only.

<a id="claude-history"></a>
## Claude Code's history: a note, not a clean

Claude Code keeps each session's transcript under `~/.claude/projects/` and
deletes it itself once it is older than `cleanupPeriodDays` (30 by default) —
except the transcripts of sessions started or last continued in Claude Desktop
or Cowork, which it keeps at any age unless `desktopSessionCleanupPeriodDays`
is set (user or managed settings only, Claude Code 2.1.248 or later). A Mac
that lives in Claude Desktop grows that folder without bound: 10.6 GB here,
where every transcript older than 30 days came from Claude Desktop.

The fix is Claude Code's own setting, so cdm prints it instead of applying it.
Under the disk line, `claude_history_stats` and `claude_history_line` say how
big the history is, how many sessions outlived the limit, and the exact key:

    💬 Claude Code: 10.60 GB of session history in ~/.claude/projects, 1218 transcripts older than 30 days.
        ↳ Claude Code keeps Claude Desktop and Cowork sessions at any age; to have it delete them after 30 days too, add "desktopSessionCleanupPeriodDays": 30 to ~/.claude/settings.json

cdm never edits that file. The line needs all three of these, checked cheapest
first:

- the key is not in `settings.json`. Once it is, Claude Code ages the
  transcripts out itself at its next start, and the line has nothing to add.
- some session transcript (`<uuid>.jsonl`, counted the way
  [register_transcripts](#claude-transcripts) counts them) is older than the
  limit — the file's own `cleanupPeriodDays` when it sets one, else 30. That is
  the evidence: whatever outlived Claude Code's own limit is something Claude
  Code is keeping. It also keeps the line honest where the limit is enforced
  some other way (managed settings, HIPAA): nothing outlives it there, so the
  line never shows.
- the folder holds at least 1 GiB (`CLAUDE_NOTE_MIN_KB`). Its `du` — 0.8 s over
  16,000 files here — runs only once the first two have passed.

`CLAUDE_CONFIG_DIR` moves both the history and the settings file, for cdm as for
Claude Code. The settings are read with grep rather than parsed: the question is
only whether a key is there, and a false match can only silence advice.

<a id="fd-3"></a>
## Keypresses come from fd 3, never fd 0

Keypresses are read from fd 3, never fd 0. Under `curl … | bash` fd 0 is the
script itself and bash is still reading the remaining lines from it, so
redirecting fd 0 would both steal the rest of the script and break the pipe
(curl: "Failure writing output to destination"). Probe in a subshell so a
missing/unusable /dev/tty produces no error and no permanent redirection.

<a id="log-cap"></a>
## Why clean.log is capped

The receipt of every clean ever run is appended to one file, so it only grows.
A disk-cleanup tool has no business being the thing quietly eating the disk —
cap it, keeping the most recent entries, which are the ones anyone ever reads
("what did it delete just now?"). Rotation happens at the single point of
write, in run_cleanup; a scan or a --dry-run never touches the log at all.

<a id="alternate-screen"></a>
## enter_tui / leave_tui and the alternate screen

enter_tui / leave_tui — move the menu on and off the alternate screen.

The split matters for more than tidiness. The alternate screen has no
scrollback, so anything written there is gone the moment we leave it: only the
menu — which repaints itself from scratch anyway — belongs on it. The two
scrolling *reports* (the cleanup receipt and the details view) are written on
the normal screen, where they land in the user's terminal history and survive
the run. That is also why every parting message comes after a leave_tui.

Both are idempotent, so the EXIT trap can't double-restore a run that already
left, and the CLEAN path can leave once and rely on the N==0 exits leaving again.

<a id="sweep-stale-scan-dirs"></a>
## sweep_stale_scan_dirs

sweep_stale_scan_dirs — remove the SCAN_DIRs that earlier runs stranded.

cleanup_on_exit removes this run's, but no EXIT trap can run if the process is
killed outright, so a killed run leaves an empty cdm.XXXXXX behind forever and
they accumulate. A disk-cleanup tool quietly littering /var/folders is not a
joke that stays funny, so each run tidies up after the ones before it.

This is the one rm in the script that does NOT go through is_safe_target, and
it cannot: that gate demands containment under $HOME or inside the resolved
[user folder](#user-folder), while these live in $TMPDIR as the environment
spells it — `/var/folders/…/T/`, or `/tmp`. What replaces it is that the target is neither user
data nor pattern-derived — the glob is this script's own mktemp template,
literal and fixed-width, so it matches only directories cdm itself created.
Nothing read from a rules file reaches this.

<a id="user-folder"></a>
## This user's own temp folders

Everything else cdm deletes itself lives under `$HOME`. The one other place is
the folder macOS gives each user at `/private/var/folders/<xx>/<hash>`: its `C` is
`getconf DARWIN_USER_CACHE_DIR`, its `T` is `DARWIN_USER_TEMP_DIR` (the
`$TMPDIR` every process inherits), and its `X` is the folder macOS empties at
every boot (Chromium asks for it as `DIRHELPER_USER_LOCAL_TRANSLOCATION`). They
belong to the user, and some of a developer Mac's biggest leftovers sit there:
2.1 GB of clang modules in one account, Node's compile cache, and, under test
scripts that kill Chrome, a thousand clones of the browser
([code-sign-clones](#code-sign-clones)).

A rule names them with a token where it would write `~`: `@cache/`, `@temp/`
and `@boot-temp/`, which `expand_tilde` turns into `USER_FOLDER/C`, `T` and
`X`.

`USER_FOLDER` is resolved once, at source time like `HOME_P`: the parent of
`DARWIN_USER_CACHE_DIR`, through `cd -P`. `user_folder_ok` then demands exactly
`/private/var/folders/<two characters>/<one component>`, a real directory, not
a symlink, owned by this user (`-O`). Anything else leaves it empty, and an
empty one leaves a token as written: a relative path, which matches nothing
and which `is_safe_target` refuses outright. That is also all a cdm too old to
know the tokens does with them, so these rows can sit in `paths` instead of a
field older scripts ignore.

`is_safe_target` keeps its `$HOME` rules as they were and gains one branch: a
path not lexically under `$HOME` goes to `in_user_folder`, the same pair of
checks against the user folder. The path must be lexically strictly inside
`C`, `T` or `X`, and still inside one of them once its parent is resolved with
`cd -P`. A `.` segment is refused, since `C/.` would otherwise be `C` itself.
Never the folder itself, `C`, `T` or `X` themselves, or its `0`, which holds
system state rather than caches. Rules reach these paths in the resolved form
`expand_tilde` writes; the `/var/folders` spelling `getconf` prints is refused
lexically, like any path that only resolves into the folder.

The test sandbox lives inside the real `T` (`$TMPDIR`), so `tests/lib.sh`
empties `USER_FOLDER` after sourcing. A test of this branch moves `$HOME` and
points `USER_FOLDER` at a sandboxed folder outside it, so any acceptance can
only come from the new branch.

The rust kinds have one more way off `$HOME`, which only rustup goes through:
a rustup home outside it ([rustup-home](#rustup-home)).

<a id="code-sign-clones"></a>
## Chromium's code-sign clones

At every launch, Chrome (any Chromium build) clones its whole app bundle with
`clonefile()` into `X/<bundle id>.code_sign_clone/code_sign_clone.XXXXXX`
(`chrome/browser/mac/code_sign_clone_manager.mm`), so the running browser keeps
a valid code signature while an update replaces the app on disk. A helper
process deletes the clone after a clean exit. A crash or a SIGKILL — Puppeteer
killing the browser it launched, a test runner's timeout — runs no helper, and
nothing in Chrome looks for the copies earlier runs left; only a reboot empties
`X`. On one Mac, test scripts in three accounts left 1,493 in fourteen hours.

`du` counts each one as the full app, 730 MB: about 1 TB for those 1,493, on a
228 GB disk. APFS clones share their blocks, so that figure is fiction.
Measured on a scratch APFS image: a real copy of Chrome.app (740 entries) took
730 MB, and each of 50 clones of it took 248 KB — its own metadata, nothing
more. So `register_clones` sizes the row itself, and `compute_sizes_write`
keeps that figure, as it does a container's:

- each copy of a version the installed app still carries: its entries divided
  by `CLONE_ENTRIES_PER_KB` (3, from 740 entries in 248 KB);
- a version no longer installed is held by its copies alone, so its blocks
  count too: `du` of one copy, once per version.

The installed app is `/Applications/<name>.app` or `~/Applications/<name>.app`.
The name comes from the bundle inside the clone (`Google Chrome.app.bundle`),
the version from its framework's `Versions/<v>`.

Kept:

- **a copy a running browser may use**: born (APFS birth time, `stat -f %B`,
  one stat for the lot) within five minutes after a running process of the same
  app started. Start times come from `ps -x -o etime=,command=`, elapsed time
  rather than a date to parse, and the app is the bundle name before
  `.app/Contents/MacOS/`, so Chrome's helpers (`Google Chrome Helper`) are apps
  of their own and never match. A copy that existed at scan time cannot become
  one in use later, since a launch makes a new one.
- **a copy younger than five minutes**: a launch still in progress.
- **a copy of unknown age**.
- **everything, when ps lists nothing**: cdm itself is in that list, so an empty
  one means ps failed, and then no copy can be told apart from the one a browser
  runs on.

The clean deletes each copy through `is_safe_target` and writes one receipt
line for the lot: a thousand "deleted:" lines would push everything else out of
clean.log. The details view lists the copies without a `du` for each.

The matches and the offered paths are printed and captured once, never
appended to a string one at a time — the trap [old transcripts](#claude-transcripts)
fell into first. Over 1,000 clones the appending version took 16 s, this one
1.2 s.

<a id="json-line-protocol"></a>
## The JSON line protocol

---------------------------------------------------------------------------
JSON parsing (JXA — the JavaScriptCore parser shipped with every macOS; no
jq / python required). Emits a flat line protocol whose fields are separated
by US (\x1f, "\037"), NOT tab: US is not an IFS-whitespace character, so bash
`read` preserves EMPTY fields (an omitted icon must not shift the columns).
Records are newline-separated. Field layout per record type:
  SR<US>root | SPRUNE<US>name | SDEPTH<US>n | SREPOS<US>n           (scan config)
  C<US>kind<US>icon<US>name<US>method<US>default<US>desc            (category)
  P<US>path | D<US>dirname | E<US>engine                           (paths / dirs / engines)
  PROC<US>process-name                                             (running-app check)
  IMG<US>glob                                                      (android-images candidates)
  CAND<US>glob | DAYS<US>n                                         (a computed kind's candidates / idleDays)
  L<US>path<US>strip | SKIP<US>prefix | SHARED<US>id                (orphan config)
  APP<US>id<US>name<US>note | APATH<US>path | AOPT<US>path       (an orphan "apps" entry, its paths, its optional paths)
  KCMD<US>path<US>command                                         (keptByCommand: one record per command)
  FILE<US>name | ORPHAN<US>name | ERR<US>message
---------------------------------------------------------------------------

<a id="running-app-check"></a>
## The running-app check reads rules, not a table in the script

Deleting a cache under the app that owns it accomplishes nothing: Chrome
rewrites its Code Cache within seconds of the `rm`, so the space comes back
and the user concludes cdm did not work. `running_selected_apps` names the
offenders before the confirm so the user can quit them first.

The knowledge of *which* app owns *which* cache lives in the rules, as a
`procs` list on the category, and reaches the script as a `CAT_PROCS` entry
aligned with `CAT_PATHS`. It is deliberately not a `case` over category names
in `cdm`, which is what the first draft of this feature did. That version was
wrong twice over:

- It reintroduced the thing the rules exist to prevent. Adding a browser meant
  editing the script, against the promise that cleanup targets are a JSON edit.
- It coupled code to data through the category's display `name`. Renaming a
  category in JSON — a rules-only, apparently cosmetic edit — silently disabled
  the warning. No error, no failing test, no output: the safety check simply
  stopped existing. Nothing in the tool could notice, because a `case` that
  matches nothing is indistinguishable from a category with no browsers.

The drift was not hypothetical; it shipped in the draft. `Browser caches`
already listed cache paths for Chromium, Dia and Orion, and the hardcoded
table in the script knew about none of them.

`pgrep -x` matches the process name (`p_comm`) exactly, which is what makes
this safe to drive from data. "Google Chrome" does not match the several
"Google Chrome Helper" processes that are always alive alongside it, and an
entry naming an app that does not exist simply never matches. So a bad `procs`
entry costs a *missing* warning, never a false one — the failure is always
toward silence, never toward nagging.

The probe is `pgrep -axq -U "$UID"`: this account's own processes only. With
several accounts logged in at once, another account's Chrome does not rewrite
this account's caches and must not trigger "quit Chrome first".

The `-a` is for the app cdm was started from. macOS's pgrep leaves its own
ancestors out of the answer unless asked for them, so in VS Code's integrated
terminal, or Claude desktop's, the one app sure to be running was the one never
named.

<a id="android-images"></a>
## Unused Android system images

An emulator system image is 3–8 GB, and it leaks in the most ordinary way:
create an AVD, delete it months later, and the image it booted from stays in
the SDK forever. Nothing in Android Studio points that out. But an image an
AVD *still* boots from is not junk — delete it and that emulator no longer
starts until the image is reinstalled. A plain glob over `system-images/*/*/*`
cannot tell the two apart, and the menu selects whole categories, not paths,
so lumping them into one row would force the user to take both or neither.

So the `android-images` kind splits the job. The rule supplies the candidate
globs; `avd_image_refs` reads every AVD's `config.ini` and collects each
`image.sysdir.N` (SDK-relative, written with a trailing slash — stripped, or
no ref ever matches); and `register_paths` drops every candidate that
`ends_with_any` of those refs. The match is on a `/` boundary so a ref never
matches mid-component. AVDs are found both as `<avd-home>/*.avd/config.ini`
and through each `<avd-home>/<name>.ini`'s `path=`, because an AVD can live
outside its home; `$ANDROID_AVD_HOME` and `$ANDROID_USER_HOME` are honoured
on top of `~/.android/avd`. Reading more places only ever *keeps* more
images — the failure is toward offering less, never toward offering an image
in use.

The candidates travel in `images`, deliberately **not** `paths`. Rules are
fetched from raw `main`, so an older saved copy of `cdm` will meet this rule.
It does not know the kind, falls through to plain `register_paths` on
`paths` — and, were the globs there, would offer every image including the
ones in use. With them in a field it has never heard of, it registers
nothing. `tests/test_android_images.sh` pins that fallback too. Every kind
added since — [android-idle-images](#android-idle-images),
[older-versions](#older-versions), [rust-toolchains](#rust-toolchains),
[claude-transcripts](#claude-transcripts) and [claude-archived](#claude-archived)
— keeps the same rule, with its globs in `images` or `candidates`.

<a id="android-idle-images"></a>
## System images of idle AVDs

`android-images` never offers an image an AVD boots from. But an AVD nobody has
started in months pins its image all the same: here, the 8.1 GB Android TV
image, booted only by an AVD last run 81 days ago. `android-idle-images` offers
exactly those — an image some AVD boots, when none of the AVDs that boot it has
started in `idleDays` (60). Without it those AVDs keep their apps and data but
will not boot until the image is reinstalled, so each row names them and when
they last ran, and its description gives the sdkmanager package id
(`system-images;android-34;android-tv;arm64-v8a`) to reinstall it with.

One row per image, not one for all: each is GBs, each is tied to different
AVDs, and the menu selects rows, not paths. An image no AVD boots stays the
`android-images` row's; one that a recently started AVD boots is never offered,
however idle the others on it are.

"When an AVD last ran" is `avd_last_started`: the newest mtime among the files
in its folder — the emulator rewrites hardware-qemu.ini, its userdata image and
emulator-user.ini on every run — except `config.ini`, which Android Studio
rewrites without booting anything (here, seven weeks after the last boot). An
AVD holding nothing but config.ini has never run and is as old as that file; an
AVD whose age cannot be read counts as in use. A typical AVD is found twice (as
`<home>/<name>.avd` and through `<name>.ini`'s `path=`), which only ever keeps
more images, but its name is given once.

A missing or non-numeric `idleDays` offers nothing. The guard is not
decoration: the age goes through `$(( ))`, where "6O" aborts the whole script.

<a id="buildx-builders"></a>
## buildx builders' caches

A buildx builder on the `docker-container` driver runs its own BuildKit in a
container named `buildx_buildkit_<node>`, and keeps all of its cache in the
named volume `buildx_buildkit_<node>_state`. `system df` files that volume under
Local Volumes, *in use* — so its Build Cache line (the daemon's own BuildKit)
never includes it, `system prune -af` never frees it, and cdm, which never
prunes a volume, reported a real 10.58 GB builder as 1.9 MB of build cache.

`buildx_cache_rows` lists those builders from `docker buildx ls --format` and
sizes each from its volume in `docker system df -v --format`. Not from `buildx
du`: it refuses a stopped builder ("driver not running") rather than start it,
and a scan starts nothing. Two details of those formats were found by running
them, against docker 29.8.2 and buildx 0.37.2:

- `.Driver` is not a field of buildx ls's template. `.DriverEndpoint` is, and it
  prints the driver on a builder row and the endpoint on a node row; builder
  rows are the ones with no status.
- `{{println}}`, never `{{"\n"}}`: docker rewrites a `\n` in a `--format` string
  into a real newline *before* Go parses the template, which splits the quoted
  string. The fake docker in `tests/test_buildx.sh` answers only the exact
  strings, so either drift fails a test.

The clean is buildx's own `docker buildx prune --builder <name> -af`, so cdm
still deletes no volume: BuildKit drops its cache, and the builder, its settings
and its volume all stay. `prune` refuses a stopped builder too, so a stopped one
is started (`buildx inspect --bootstrap`), pruned, and stopped again — left as it
was found. All of it runs **before** `system prune -af`, which removes a stopped
builder's container and then the BuildKit image; after that, starting the
builder means pulling the image, and cdm makes no network calls. For the same
reason an *inactive* node — one with no container at all — is left out of both
the size and the clean, however large its volume. A volume under 1 MiB is left
out too: that is BuildKit's own bookkeeping, what a prune leaves behind (487 KiB
on the real engine), and offering it would put the row back after every clean.

A builder counts as stopped if any node with a cache is stopped; a node without
one says nothing about it. Builder and node names come from docker, not JSON,
but they reach docker as arguments and the plan as text, so `buildx_name_ok`
holds them to the shape buildx itself allows — ASCII letters, digits, `.`, `_`
and `-`, led by a letter or digit, so never a flag. As in
[bundle-id-shape](#bundle-id-shape), that is `is_ascii` plus `[[:alnum:]]`,
never a bracket range. An older buildx without `--format` fails the command, and
the builders are simply not offered.

<a id="rust-toolchains"></a>
## Rust toolchains

rustup keeps every toolchain it installed under `~/.rustup/toolchains` (or the
home `RUSTUP_HOME` names, see [rustup-home](#rustup-home)), 1.5 to 2.1 GB each,
and a version pinned for one project outlives the project. The
`rust-toolchains` kind offers, one unchecked row each, every toolchain that is
neither the default (settings.toml's `default_toolchain`, or the toolchain a
default given as a bare channel installs) nor `stable-*`. Also never offered: a
linked toolchain (a symlink, from `rustup toolchain link` — someone's own build,
with nothing to download it from) and a name rustup would not write.

The clean is `rustup toolchain uninstall <name>`, never `rm`, so rustup's own
records stay true; the kind forces the method whatever the rule says. rustup
runs with `RUSTUP_HOME` set to the home the folder was found in, so what was
sized is what is removed. The name comes from a directory, so
`toolchain_name_ok` holds it to rustup's shape the way
[buildx_name_ok](#buildx-builders) does, and the folder still has to pass
`is_safe_target` first, or `in_rustup_home` for a rustup home outside `$HOME`
([rustup-home](#rustup-home)). With no rustup on PATH or in Cargo's `bin`, nothing is
offered — taking one out by hand is exactly what the method exists to avoid.

A toolchain a repo pins comes back on that repo's next build, so the row names
every repo that pins it. A pin is a `rust-toolchain.toml` channel (or a legacy
`rust-toolchain` file's bare first line), found under the project scan's roots,
to its depth, with its prune list and its junk dir names pruned — a crate
vendored under `node_modules` pins nothing of yours — and every
`rustup override` in settings.toml. A channel matches the way rustup resolves
it: `1.98` is `1.98-aarch64-apple-darwin`, `nightly` is not
`nightly-2026-01-01-aarch64-apple-darwin`. That search walks the home tree (one
to two seconds here), so it runs only once some toolchain is offered, and from
`scan_toolchains`, after every rule file has loaded: the scan config lives in
project-junk.json, which loads after dev-caches.json.

<a id="rust-docs"></a>
## Rust offline docs

rustup's default profile installs `rust-docs` with every toolchain: the HTML
`rustup doc` opens offline, 0.9 GB per toolchain, in
`<toolchain>/share/doc/rust/html`. The `rust-docs` kind offers it in one
unchecked row naming each toolchain that has it, sized from those folders.

It is removed with `rustup component remove rust-docs --toolchain <name>`,
`RUSTUP_HOME` set to the home it was found in, never with `rm`. rustup lists
each installed component in `lib/rustlib/components` and its files in
`lib/rustlib/manifest-rust-docs-<target>`, and its next update of that
toolchain removes the old files by that list — files deleted behind its back
leave the list naming paths that are gone. For the same reason a toolchain is
offered only when `components` lists `rust-docs-*` (an `html` folder alone is
not the component), and only under the rules `rust-toolchains` follows: no
linked toolchain, no name rustup would not have written
(`toolchain_name_ok`), nothing without a rustup to run, and in a rustup home
outside `$HOME` only what [rustup-home](#rustup-home) allows. A removed component
stays removed across `rustup update`; `rustup component add rust-docs` brings
it back.

<a id="rustup-home"></a>
## A rustup home outside ~/.rustup

rustup keeps its toolchains wherever `RUSTUP_HOME` points, and not every Mac
leaves that at `~/.rustup`. An XDG layout puts it in `~/.local/share/rustup`. A
setup that installs one toolchain set for every account on the Mac puts it in a
shared folder such as `/Users/Shared/<tool>/rust/rustup`, often writable by
admins only. The rust kinds looked only in `~/.rustup/toolchains`, so neither
was offered, and `is_safe_target` refuses the shared one in any case: it is not
under `$HOME`.

**The token.** A rule path may start with `@rustup/`, which `expand_tilde` turns
into `RUSTUP_DIR`. Both rust kinds list `~/.rustup/toolchains/*` and
`@rustup/toolchains/*`, and a toolchain both match (`RUSTUP_HOME` set to
`~/.rustup`) is offered once. With no `RUSTUP_DIR` the token stays as written: a
relative path, which matches nothing and which every gate refuses. That is also
all a cdm too old to know the token does with it.

**RUSTUP_DIR** is resolved once, at source time, like `HOME_P` and
`USER_FOLDER`: `RUSTUP_HOME` must be absolute, hold no `..`, and resolve through
`cd -P` to a folder other than `/` that holds rustup's `settings.toml`. Anything
else leaves it empty. A home inside `$HOME` is spelled under `$HOME`, the way
`is_safe_target` reads every path there.

**Inside `$HOME` nothing changes.** `is_safe_target` decides, as for
`~/.rustup`, protected set included: a rustup home in `~/Documents` stays out of
reach.

**Outside `$HOME` only rustup removes anything.** `is_safe_target` still refuses
such a path, so no `rm` or `trash` rule reaches it, and rustup's own `downloads`
and `tmp` there are left alone. The two rust kinds alone also ask
`in_rustup_home` (`rustup_target_ok` is the pair). The path must be lexically
strictly inside `RUSTUP_DIR/toolchains`, with no `..` or `.` segment, exist, and
still be inside it once its parent is resolved with `cd -P`. That refuses the
home, `toolchains` itself, `settings.toml`, and a path that only resolves into
the home through a link. A home inside `$HOME` never passes here, since it would
otherwise get around the protected set. What passes is handed to
`rustup toolchain uninstall` or `rustup component remove` with `RUSTUP_HOME` set
to the home it was found in, as for `~/.rustup`.

**Only what this user can remove.** A shared home is often read-only for a
standard account. A toolchain is offered only when this user can write to
`toolchains` and to the toolchain's folder; its docs only when this user can
write to `lib/rustlib` (rustup rewrites `components` there) and to
`share/doc/rust`. Otherwise the row would promise space that rustup then fails
to free.

**The row says it.** Removing a toolchain from a shared home removes it for
every account that uses that home. A toolchain row from outside `$HOME` says so
in its summary ("outside your home") and in its description, and the docs row
says it of the toolchains it lists ("· outside your home", or "· some outside
your home" when it lists both kinds). The pin search covers this account's repos
and every `rustup override` in the shared `settings.toml`, not another account's
`rust-toolchain.toml`, which is one more reason these rows, like every toolchain
row, start unchecked.

**Under sudo** each account's run gets the `RUSTUP_HOME` its own login shell
sets, never root's ([sudo-accounts](#sudo-accounts)), so each account looks in
the home it uses. The runs go one after another and each scans when it starts,
so a toolchain one account removed is not offered to the next.

`tests/lib.sh` empties `RUSTUP_DIR` and unsets `RUSTUP_HOME` after sourcing,
since the developer's own may be set. `tests/test_rustup_home.sh` moves `$HOME`
and builds the shared home outside it, so an acceptance there can only come from
`in_rustup_home`.

<a id="glob-expansion"></a>
## Glob expansion in register_paths

Expand the pattern with bash's own pathname expansion instead of
`< <(compgen -G "$pat")`. The process substitution cost a fork per
pattern, and a full rules set is ~250 of them: past roughly 250
bash 3.2 stops making progress entirely and the scan hangs for
minutes instead of finishing in seconds.

IFS is emptied so the unquoted $pat still globs but does NOT
word-split — patterns like "~/Library/Application Support/*/Code
Cache" contain spaces, and splitting them matches nothing at all.
An unmatched glob expands to itself, which the -e test discards.
`_glob_matches` is the same expansion for the computed kinds, returning
through `_GM` rather than `$(...)` so it forks nothing either.

<a id="older-versions"></a>
## All but the newest version

Android's `build-tools/` and `platforms/` keep every version ever installed —
five build-tools here, 190 MB each — and Gradle (or Android Studio) downloads a
missing one when a project asks for it. So the newest of each is worth keeping,
since a new project uses it, and the rest are re-downloads. The `older-versions`
kind takes globs in `candidates`; each glob's matches are one family, and every
member but the newest is offered. A family of one offers nothing.

`newest_version` compares versions, not strings. Numeric fields compare as
numbers — eight fields, each zero-padded to 20 digits, a missing one counting
as 0 — so 10 is above 9, android-36.1 above android-36 and android-37.0 above
android-36.1 (Android 16 added minor API levels). A release outranks its own
pre-release: a name with anything after its version (36.0.0-rc1) gets a lower
marker than one without (36.0.0). A name with no digits, a codename preview, is
oldest. Not `sort -V`, which the sort on older macOS releases does not have.

The NDK, CMake and SDK sources are a plain paths row instead, offering every
version: only a native build needs the NDK or CMake (the Android Gradle plugin,
4.2 and later, installs the version a build asks for once the licenses are
accepted), and nothing builds from sources. `cmdline-tools` (sdkmanager, the way
back for everything else), `platform-tools` (adb) and `emulator` are offered by
no rule.

Claude desktop's bundled Claude Code builds are a family too
(`Claude/claude-code/<version>`, ~250 MB each, a copy per macOS account): new
sessions start on the newest build, and the previous one stays on disk after an
update. That row arrives unchecked and names `Claude` in `procs`, since a session
opened before the update can still be running the older build.

<a id="claude-transcripts"></a>
## Old Claude Code transcripts

The opt-in half of [the history note](#claude-history): `claude-transcripts`
offers, in one unchecked row, the sessions whose transcript has not changed in
`idleDays` (30), for the Trash. A transcript is the one record of a
conversation. It does not regenerate, a trashed session no longer resumes or
reopens (in Claude Desktop too), and people quote from them — so this kind is
fenced harder than any other:

- **Always the Trash, never pre-selected**, whatever the rule's `method` and
  `default` say. Rules are fetched from raw `main` at run time; no rules edit
  may make `-y` delete a transcript.
- **Sessions only.** A candidate is `<project>/<id>.jsonl` whose `<id>` is a
  UUID — 36 characters of ASCII hex and dashes, checked in awk under
  `LC_ALL=C` — offered with its `<id>/` folder of subagent transcripts and tool
  results, and nothing else. Auto memory's `memory/` cannot match, nor can a
  set-aside copy (`<id>.orphaned-….jsonl`), which Claude Code sweeps itself.
- **Never a running session.** `sessions/<pid>.json`, beside `projects/`,
  names each running session's id; a listed id is skipped whether or not its
  process is still alive, since a crash leaves the file until the next launch.
- **Never what the archived row offers.** A transcript can be old and archived
  at once; [claude-archived](#claude-archived) lists it with the app's record.
- **Age is the transcript's mtime.** Claude Code appends to it on every
  message, so it is when the session last ran.

It is one find and one awk, not a loop: the first version appended each match
to a bash string, and on 1,218 sessions that took six seconds (bash 3.2 copies
the whole string on every append). The row's size had the same problem, see
[#sizing](#sizing). The candidates are the project folders,
`~/.claude/projects/*`, in `candidates` — so a cdm too old to know the kind
offers nothing.

Until this row, the READMEs and the landing page promised that cdm never
touches `~/.claude`. That still holds for everything in it but old transcripts
and those of [archived sessions](#claude-archived), and for both only when the
user ticks the row.

<a id="claude-archived"></a>
## Sessions archived in Claude desktop

Archiving a session in Claude desktop, by hand or by its auto-archive, hides it
and deletes nothing, so the archive only grows: 1,701 of 2,136 sessions on the
Mac this was written for.
`claude-archived` offers them all in one unchecked row, for the Trash, whatever
the rule's `method` and `default` say.

A session there is kept in two places. The app has a record of each,
`claude-code-sessions/<account>/<org>/local_<uuid>.json`, with its title, its
folder, `isArchived`, and the ids of the transcripts it wrote. Claude Code has
the transcripts, in `~/.claude/projects`. The ids are in four fields —
`cliSessionId`, `unarchivedCliSessionId`, `priorCliSessionIds` and
`overflowCliSessionIds` — the same four the app reads to tell which transcripts
a record owns.

- **The record goes with its transcripts, and after them.** The app lists a
  transcript that no record names as a session started in a terminal. Moving the
  record alone would bring an archived session back, without its title. So the
  record moves last. A save cut short leaves a `local_<uuid>.json.tmp` beside it,
  which the app turns into a record again at launch when the record is missing;
  that moves along too.
- **A session goes whole, or stays whole.** When one of its files will not move (a
  folder that cannot be written to, a locked file, a path the gate refuses),
  `put_back` returns the ones that went before it. Sessions that share a transcript
  are one unit for this: with the second of two stuck, the first would otherwise
  have taken their transcript along. Nothing comes back over a file that has taken
  its place since. What cannot come back is named, and the way back is printed as
  soon as anything at all stays in the Trash.
- **Ctrl-C waits for the session at hand**, and so does closing the window. Then
  the run ends, with its receipt: before, it could leave a session in two halves,
  and never a word on how to get back what had gone. The terminal sends the signal
  to every process of the run. So `tee` ignores it, or the log would miss the
  receipt. A `mv` it killed is judged by where the file is. And while files come
  back nothing hears it, or a second Ctrl-C would leave one in the Trash.
- **Most have only the record left.** Claude Code ages transcripts out and the
  app keeps the record: 61 of those 1,701 still had a transcript. The row is
  about the list as much as the space.

What it leaves alone:

- **A session something else names.** Every id in a record that is not archived,
  in one that does not parse, and in a `sessions/<pid>.json` (a running process)
  is held, and an archived session that uses a held id stays whole. What stays
  holds its own ids too, so two archived sessions that share a transcript go
  together or not at all. Those files are searched as text, not by field: a field
  a later version adds can then only keep a session, never lose one. The records
  of every account are read before any session is offered, because they all share
  one `~/.claude/projects`.
- **A session with files of its own**: a worktree or a scratch workspace with
  something in it. The app reaches both only through the record. It deletes a
  scratch folder for good a week after its last change once no record names it,
  and it offers to discard a worktree it kept for uncommitted work from the
  archived session. Five fields name a worktree: `worktreePath`, `worktreeLazy`,
  `keptWorktreeLeftover` (a folder still there after the app let its worktree
  go), `enteredWorktree` and `folderWorktrees`.
  Beside them, any path in the record that runs through
  `scratch-workspaces/<account>/<org>/<name>` or `.claude/worktrees/<name>`
  counts, whatever its field: `scratchFilesLeftIn`, `scratchLeft` and
  `scratchCarried` each name such a folder, and the app keeps adding fields.
  `.git/worktrees/<name>`, which `gitAnchors` names, does not count: git keeps it
  after the worktree is gone. An empty folder keeps nothing, and one that cannot
  be read keeps its session.
- **A pinned session** (`isStarred`). The app's own delete skips one too: a pin
  says keep.
- **A session that ran on another machine** (`sshConfig`): its transcript is
  there, not here.
- **A session whose transcripts may be out of sight.** One that is not found has
  aged out, as a rule, and the record goes alone. But with no `projects` folder to
  list (`~/.claude` a link to a disk that is not there now, a `CLAUDE_CONFIG_DIR`
  that says something else to Claude than to cdm), nothing is offered. A single
  folder in it that cannot be listed keeps the sessions that ran in the folder it
  is named after: Claude Code takes the path and writes a `-` for all but letters
  and digits, and the record has the path. Of 254 records here with a transcript
  left, 253 had it under that name.
- **A session on another volume than the Trash.** `mv` copies and deletes there, and
  can stop in between: with a locked file in the session's folder, or no room for the
  copy, each place was left with a part. `statfs` tells the volumes apart; `stat`
  gives the system's and the user's one number.
- **Cowork sessions** (`local-agent-mode-sessions`). Their folders also hold what
  the session made, and there was none here to check a rule against.
- **The copy on claude.ai** of a session used with Remote Control. The app's own
  delete asks the server to remove it; cdm sends nothing anywhere.
- **`archived-sessions.idx`**, beside the records: which of them the app can load
  late. It takes its list from the records and writes this again after each load.

**One folder in the Trash.** `move_to_trash` would leave 1,701 files loose in the
Trash, named by id, with nothing to say where they came from. `run_session_trash`
makes one folder, `Archived Claude sessions <date>-<time>`, and keeps each file's
place below `$HOME` inside it, so one command puts everything back:
`cd <folder> && pax -rwk -pe . ~`. With `-k` it never writes over a file, so running
it late, or twice, does no harm to newer work; `-pe` keeps the modes and times of
files; and folders that are there already keep theirs. Nothing else on macOS does all
three. `ditto` overwrites, and stops at a symlink ("Not a directory"). `cp -Rpn`
gives the home folder itself the mode of the folder in the Trash, and shows
`~/Library` in Finder again. `rsync --ignore-existing` without `-K` replaces a
`~/.claude` that is a symlink with a folder. What `pax` leaves out is the flags of a
file: a locked one comes back unlocked.

The place is the real one, not the path the file was found by. With `~/.claude` a
symlink into a dotfiles folder, or a project folder a symlink to another, a file goes
back to where it was, whatever has become of the link. A file with no place below
`$HOME` (`CLAUDE_CONFIG_DIR` in the temp folder, which the gate accepts) stays, and
its session with it.

**Two ways back.** macOS lets an app read in the Trash only what that app put
there, unless it has Full Disk Access. From another one, the command above gets
"Operation not permitted" (measured on 27.2). That is where anyone ends up who ran
cdm in Claude's own terminal and then quit Claude, as the line tells them to. So
the run prints a second command, for the folder once Finder has moved it to the
home folder, where every app can read it. The folders cdm makes are mode 700 for
that: other accounts can often look into a home folder. Under sudo, the receipt shows
in the terminal of an account whose `~` is another folder, so it says whose sessions
they are.

**A second look.** A session can be unarchived, resumed or gone on with while the
menu is open. The clean reads the records again, this time with the paths it is
about to move and the time of the scan. A transcript that is new since then, that was
written to, or that is gone (a disk was ejected) keeps its session whole, along with
any that share it. Leaving out only a new path was not enough: the record went, and
the app listed the transcript the session had gained as a session of its own. A record
that was only saved again keeps nothing: the app may do that as it quits. When the
list this look makes is cut short, by a full disk or by Ctrl-C, nothing goes: the
last session on it could be there without its record. What changes while the files
are being moved is not seen. That takes seconds, and the plan has just said to quit
the app.

**Quit the app first.** It reads its list when it starts, so a clean while it runs
does not show until the next launch. The rule names `Claude` in `procs`
(see [the running-app check](#running-app-check)).

**Beside the old-transcripts row.** `register_transcripts` leaves out what this
row offers, listed in `$SCAN_DIR/archived`, so a transcript is offered and counted
once. That makes the order of the two rules matter: this one comes first.
`load_patterns` empties the list, or one left by an earlier scan would go on
hiding transcripts after the rule that made it is gone.

One `osascript` reads every record, about two seconds for 1,500 of them; bash
would need a process for each. It starts only when a record folder exists. The
clean goes path by path instead, so that each passes `is_safe_target`: 17 seconds
for 1,700 sessions on a busy Mac.

<a id="project-scanning"></a>
## Project-junk scanning

---------------------------------------------------------------------------
Project-junk scanning (node_modules, dist, build, target, git-ignored, ...)

Interactive runs always scan code repos; there is no prompt for it. Under `-y`
repos are scanned only with `-p`, and then only for the report: `-y` never
cleans a project row (flush_project_category gives each one default 0, and
`-y` cleans only pre-selected rows), so scanning $HOME there would cost time
and free nothing. The old "Also scan your code repos? [Y/n]" prompt after the
cache scan was a second keypress for the same answer nearly every time, and a
stray key typed during the scan answered it (see #typeahead).

Junk is grouped BY PROJECT — one category per git repository, except under a
configured group root, where every repo beneath it collapses into a single
aggregate row (see #group-roots) — so you can pick exactly which projects to
clean and see what each holds. Junk that isn't inside
a repo is skipped (it's almost always a tool/language cache the cache rules
already cover, not one of your projects). Everything offered is git-ignored,
without exception (see #ignored-proof). Within a project every item keeps its
own method: known regenerable build/dependency dirs are deleted (they rebuild),
while any other git-ignored entry (local config, logs) is moved to the
Trash so it can be recovered. Two are never offered at all — `.env*` files
and `.claude/settings.local.json` (see #env-file-exception).

The helpers in this part of the script (classify_method / project_key /
shorten_left / flush_project_category) are only ever called from scan_projects and
read its locals through bash dynamic scope — the same pattern parse_pattern_stream and
flush_pattern_category use.
---------------------------------------------------------------------------

<a id="env-file-exception"></a>
## The .env* and .claude/settings.local.json exception

The git-ignored pass (`git ls-files --others --ignored`) surfaces exactly the
files a project deliberately keeps out of version control — and that set almost
always includes `.env`, `.env.local`, `.env.production` and friends: the secrets
and machine-local config a checkout can't reproduce. Being git-ignored is what
makes them cleanup candidates *and* what makes them irreplaceable, and unlike a
build dir there is nothing to regenerate them from. The gitignore method is
`trash` precisely because these might be caught, but "recoverable from the Trash"
is a weak promise for the one file whose loss can break a working tree or leak
nothing-left-to-recover — so `cdm` doesn't offer `.env*` for deletion at all.

`.claude/settings.local.json` is the same kind of file: the permissions and
settings Claude Code keeps for one person in one repo. It is git-ignored in
nearly every repo Claude Code was used in, often by a `**/.claude/settings.local.json`
line in the user's global ignore file, and its few KB are never worth cleaning.

The guard is one awk filter in scan_projects, between git's listing
(`proj_listed`) and everything that reads it (`proj_ignored`). It drops each such
file **and every folder above it**. The folders are the part that is easy to miss:

  * `git ls-files --directory` lists a folder whose whole content is ignored
    *beside* what is in it: `.claude/` and `.claude/settings.local.json`, or
    `pkg/`, `pkg/.env` and `pkg/debug.log`. A check on the file's name alone
    skips the file and still offers the folder that holds it. Until this filter,
    that was so for `.env*` too. Dropping the folder costs no cleanup, because
    git has listed the rest of what it holds one by one.
  * Both offers read the filtered list. A `build/` that is listed only because of
    the settings file inside it would otherwise count as proven ignored (see
    #ignored-proof), and the name-matched pass deletes with `rm`.
  * A `.claude/` ignored by name is listed alone, with nothing in it. For that one
    folder the scan lists the content itself when a `settings.local.json` is there,
    so worktrees and the like are still offered. It does not do so through a
    symlink, which leads to files that belong to no repo; the link is left alone.
  * `.env*` is deliberately broader than `.env`/`.env.*`: it also spares
    `.envrc` (direnv) and anything else a user prefixed `.env`. The failure mode
    of over-matching is a missed cleanup, never a wrongful delete — the same
    fail-safe direction as the `procs` running-app check — so erring wide is the
    conservative choice. `settings.local.json` is matched only inside a `.claude`.

Boundary worth naming: any other folder ignored *by name* is one `dir/` entry, so
a `.env` or a `.claude/settings.local.json` inside it is not seen. That covers
`secrets/` with a `.env` in it, and a git worktree under an ignored `.claude/`.
The folder goes to the Trash, recoverable, or is deleted if it is a build folder
by name — because looking inside would mean descending every ignored folder
(dropping `--directory` explodes the item count; see #dedup-nesting).

<a id="project-key"></a>
## project_key

project_key <path> — echo the nearest enclosing git repo root (longest match
wins; REPO_ROOTS is sorted longest first), or EMPTY when the path is not inside
any repo. A "project" is a git repo: junk that isn't in one is almost always a
tool/language cache (Go stdlib, global npm, cargo/npx cache, editor
extensions), which the cache categories already handle and which must not be
swept up here — so callers skip a path with no key.

<a id="shorten-left-fast-path"></a>
## shorten_left's fast path and the ${s: -0} trap

Fast path: no wide characters possible, so columns == characters. The tail
is taken by counting an offset from the LEFT, and not with the obvious
${s: -$((max - 1))}: at max 1 that reads ${s: -0}, and -0 is not negative,
so bash takes it as offset 0 — the whole string — and hands back '…abcdef'
for a one-column budget. The branch needs ${#s} > max to be reached, so the
offset is always >= 2 and never runs off either end.

<a id="find-pass"></a>
## The single find pass

One find pass per root captures BOTH repo roots (a .git DIRECTORY — needed
to group junk by project even when git-ignored scanning is off) AND
regenerable target dirs, while pruning heavy/irrelevant trees. Only a real
.git folder counts as a project root: a bare ".git" file (git worktrees /
submodules) is intentionally ignored, so a folder is a "project" only when
it directly contains a .git directory. .git is captured in its own branch
(not the prune list) so we learn the repo but never descend it.

<a id="ignored-proof"></a>
## A matching name is not evidence — the git-ignored proof

`find` knows basenames and nothing else, and for a long time that was the whole
test: a directory called `dist` was offered for permanent `rm` because the rules
list `dist`. But every name in those rules is also a name a project may
legitimately **track** — `build/` holding release scripts, `out/` holding
generated-but-committed assets, `Pods/` vendored on purpose (CocoaPods documents
that as a supported workflow), a `dist/` committed for consumers, `target/` as an
ordinary source folder in a project that isn't Rust or Maven. For those, `rm` is
not a re-buildable inconvenience; it is deleting the user's source.

The evidence cdm needs already exists, and the project itself wrote it: a
`.gitignore` entry is a maintainer stating in the repo that this path is
reproducible. So a name match now only nominates a candidate, and
`scan_projects` proves each one git-ignored before it can be offered.

The proof is one `git ls-files --others --ignored --exclude-standard
--directory` per repo — the same command the git-ignored category already ran,
now hoisted so a repo is walked at most once and both passes read the one
listing. That exact option set is what makes it a proof rather than a guess:

  * `--others --ignored` reports only paths that are BOTH ignored and untracked.
    `git check-ignore` would have been cheaper and is the obvious reach, but it
    answers a different question — whether a rule matches the path — and returns
    true for the `dist/` that a library lists in `.gitignore` and then commits
    with `git add -f`. Ignore rules do not apply to tracked files, so
    "ignore-listed" and "disposable" are not the same claim.
  * `--directory` collapses a wholly ignored tree to one entry, so an ignored
    `tmpstuff/dist` is reported as `tmpstuff/` and never by its own name. The
    proof therefore accepts the candidate **or any ancestor below its repo
    root**. A directory holding tracked content is never collapsed, which is
    what keeps the committed-`dist/` case out.
  * The ancestor walk stops **at** the candidate's own repo root, never above
    it. A repo whose `.gitignore` hides a nested checkout reports that checkout
    as ignored; read one level too far and the outer repo's opinion would
    authorize deleting everything the inner repo tracks.

Three states, then, and only the first is offered: ignored-and-untracked (junk),
tracked (never), and untracked-but-not-ignored (unproven — also never). That
third case is a deliberate, visible cost: a repo with no `.gitignore` at all
keeps its `node_modules`. It is the same fail-safe direction as the `.env*`
exception and the `procs` check — over-refusing costs a missed cleanup, and the
alternative is guessing about a permanent `rm`. It also falls out of the rule
rather than being bolted on: with no `.gitignore` there is no statement from the
project, and cdm's whole claim here is that it only deletes what the project
already called disposable.

Two consequences worth stating plainly. The project scan now needs a working
`git`; without one nothing is provable and nothing is offered, which is the
correct failure direction but is a hard stop rather than a degraded mode. And
`scan.maxRepos` now bounds the git work for both passes, so a repo past the cap
contributes nothing at all — candidate-holding repos are therefore walked first,
so the cap sheds repos that had nothing name-matched to lose.

<a id="dedup-nesting"></a>
## De-duplicating nested items

De-duplicate and drop any item nested under another kept item (a git-ignored
file inside a dir we already delete) — sorting by path puts an ancestor
immediately before its descendants, so a single prefix test suffices; this
also keeps the per-project size total from double-counting. Then group by
project key for stable, contiguous per-project categories.

<a id="group-roots"></a>
## Group roots

"One git repo = one row" is the right unit until a single directory holds a
crowd of them. Machine-generated stores do exactly this: an AI agent that keeps
each session as its own git repo leaves `~/.gemini/antigravity/brain/<uuid>/`
dozens deep, and the scan — faithfully — emits one row per repo, burying every
real project under near-identical noise.

The fix is **named, not inferred**: `scan.groups` in the project-junk rules lists
directories that are known to hold such a crowd. Every repo at or under a group
root collapses into a single aggregate row keyed by the root. This is data, like
every other cleanup target — folding another agent's store together is a one-line
JSON edit, and no directory groups unless a human named it, so a plain `~/code`
with two checkouts still shows two rows. An earlier version inferred groups from
a sibling count (any parent with >= 2 repo roots); it was withdrawn because it
merged real, hand-managed projects a developer wants to pick apart — the whole
value here is telling generated noise from projects, which a count cannot do.

`gpfile` is the tilde-expanded group-root list. The same awk that de-duplicates
nested items rewrites each surviving item's key from its repo root to the
enclosing group root (a prefix test, `$1 == G || $1` under `G/`), so every repo
beneath a root arrives contiguous for the final `-k1,1` grouping sort and flush
emits one category for the lot.

Grouping is a **display/bucketing** decision and nothing more. The item paths
and their per-path methods (rm vs trash) ride through untouched, so
`is_safe_target` still gates every individual path exactly as before — the
aggregate row is just a category that happens to span more than one repo. Its
summary leads with the repo count (`7 repos · .tempmediaStorage, tasks, …`),
which counts the repos that actually **contributed an item**, not every repo
under the root. That distinction matters: an agent's store may hold dozens of
repos while only a handful carry reclaimable junk, so counting all of them would
have a 1 MB row claim "18 repos" when seven contributed it. `flush_project_category`
maps each item back to its owning repo with `project_key` and dedups (with awk,
not a fifth `sort -u`) to get the honest figure.

<a id="bundle-id-shape"></a>
## looks_like_bundle_id and the ASCII set

looks_like_bundle_id decides which directory names are even CONSIDERED for the
orphan scan, and so which are eligible to be offered for deletion. It is a shape
heuristic, not a validator: reverse-DNS (two dots), drawn from the characters
Apple permits. The spec is explicit — "The bundle ID string must contain only
alphanumeric characters (A–Z, a–z, 0–9), hyphens (-), and periods (.)" — so the
set is ASCII. cdm additionally allows the underscore, which Apple's spec does
not: real directories under Application Support use it, and this filter's job is
to recognise candidates, not to disqualify an app for being off-spec.

The guard was `*[!A-Za-z0-9._-]*` for the life of the tool. That is a bracket
RANGE, resolved by LC_COLLATE, which cdm deliberately does not pin (see
#locale-pin) — so the ORPHAN LIST depended on the user's LANG. Under en_US.UTF-8
an accented letter collates inside [A-Za-z], so `com.füü.bar` was accepted;
under C it was rejected. Same machine, same disk, a different set of files
offered for deletion. It was never a safety hole — the accepted ASCII set is
byte-identical under both collations, so `/`, `..`, spaces and glob
metacharacters were refused either way, and every deletion still passes
is_safe_target — but "which of my files are you offering to delete" should not
have a locale-dependent answer.

The fix is NOT the obvious `*[![:alnum:]._-]*`. A class is LC_CTYPE-based, which
cdm does pin, so that much is right — but the pin forces a *UTF-8* ctype, and
under UTF-8 [[:alnum:]] means "any alphanumeric in Unicode". It is consistent
across locales and consistently WIDER than today: `com.日本.app` is rejected
under every collation now and would start being accepted, and a folder named
`私の.大切な.データ` — two dots, every character alnum — would newly look like a
bundle id, match no installed app, and be offered for deletion. Trading a
locale-dependent candidate set for a uniformly larger one is not a fix.

So compose the two: is_ascii first, then [[:alnum:]._-] over what survives. Both
are LC_CTYPE-based, and once a string is known ASCII, [[:alnum:]] can only mean
A-Za-z0-9. The result is exactly the set Apple documents, identical under every
locale, and equal to what C-collation users already had.

One consequence for anyone mutating this: with is_ascii in front, swapping the
class back to the old range is an EQUIVALENT mutant. Only ASCII ever reaches the
second case, and over ASCII the range and the class accept the same characters
under every collation. is_ascii is the guard doing the locale-proofing, so
removing IT is the mutation tests/mutate.sh asserts on.

<a id="dead-launchservices-records"></a>
## Dead LaunchServices records

`build_installed_set` used to take every reverse-DNS string anywhere in
`lsregister -dump` as installed. The dump keeps records of apps that are gone,
so an uninstalled app's data was never offered. Found by deleting VS Code: the
app sat in `~/.Trash`, and LaunchServices followed it there, so
`com.microsoft.VSCode` stayed "installed" and none of its 1.3 GB showed up.
Emptying the Trash does not fix it either. The record stays, now marked
`Bundle node not found on disk`, and a `handlerpref` record (VS Code was the
default app for `.json`) names the id as well.

The awk in front of the grep drops a whole record when:

* its `path:` is inside a Trash (`/.Trash/` or a volume's `/.Trashes/`);
* it says `Bundle node not found on disk` **and** `mount state: mounted`. The
  volume is there and the bundle is not. An app on an unplugged disk says
  `not mounted`, and it stays installed;
* it is a `handlerpref` record. Default-app choices outlive the app, and an
  installed handler has its own bundle record anyway.

Dropping a record can only remove ids, so it is the one change here that can
make a live app's data look orphaned. Two things bound that. The `mdfind` and
`/Applications` half of the set does not read LaunchServices at all, so an app
that is on disk is still found there. And bundle helpers of an old version
(Chrome keeps dozens of dead `Helper` records) lose nothing: the live version
has its own records, and `bid_is_kept` keeps a child id of any installed id.
Measured on the machine that found this: 24 of 9,766 ids dropped, every one a
deleted app, a staging copy from an update, or an old helper of an installed app.

The same awk also writes each live record's `identifier:` to `inst_ids`. The
grep needs two dots, so a real one-dot id such as `md.obsidian` or `notion.id`
was only ever known from `defaults read` on an app found on disk. Adding exact
identifiers can only keep more.

<a id="orphan-app-paths"></a>
## App data under a name that is not a bundle id

The orphan scan finds folders named after a bundle id. Most Electron apps keep
their real data under their product name instead: VS Code's 1.2 GB is in
`Application Support/Code` and `~/.vscode`, never in `com.microsoft.VSCode`.
No rule can guess that a folder named `Code` belongs to VS Code, so the
mapping is data, `apps` in `orphans.json`: an id, a display name and `~/`
paths. When `bid_is_kept` says no installed app owns the id, its paths that
exist join the orphan row for that id, next to the bundle-id folders the scan
found. The row is named after the app ("Orphaned: Visual Studio Code"), goes to
the Trash and is never pre-selected, like every orphan row.

Rules for an entry, each enforced in `register_orphans` rather than trusted:

* Paths start with `~/`. A path is literal, or ends in `<Product>[[:digit:]]*`
  for an app that keeps a folder per version: JetBrains IDEs and Android
  Studio. The digit is what keeps a sibling product out: `PyCharm*` would match
  `PyCharmCE2025.1` and `AndroidStudio*` would match `AndroidStudioPreview…`.
  A class, not a `[0-9]` range, for the reason in
  [#bundle-id-shape](#bundle-id-shape). The test suite holds every shipped
  path to those two shapes.
* A path listed by several entries stays while **any** of them is installed,
  and joins only the first gone app's row. Zed and Zed Preview share
  `~/.config/zed`; VS Code and its Insiders build share `~/.vscode-shared`; an
  EAP build of a JetBrains IDE has its own id (`com.jetbrains.pycharm-EAP`) and
  the release's folders, so it gets an entry of its own with the same paths.
  Paths are compared as written, glob included, so a shared path must be
  spelled the same in each entry.
* The id must look like a bundle id (`looks_like_app_id`, which accepts one dot)
  or the entry's paths are only ever kept. That id reaches a `grep -E` in
  `bid_is_kept`.
* Each path passes `is_safe_target` at scan time too, so a row never lists
  something the clean would refuse.

What the data must get right is the id. A wrong id reads as "not installed"
while the app is open, and offers its live data. So every id comes from the
app's Homebrew cask (its `uninstall quit:` or the `Preferences/<id>.plist` in
its zap list) or from the app's own `Info.plist`. When the id carries a
version (Sublime Text's `com.sublimetext.4`), the entry names the vendor
namespace instead, `com.sublimetext`, which `bid_is_kept`'s parent match keeps
while any version is installed.

Some leftovers are worth offering but cannot be called the app's alone: a dot
folder a command-line tool also uses (`~/.docker` for OrbStack's or Colima's
docker, `~/.ollama` for Homebrew's ollama, `~/.codex` for the Codex CLI,
`~/.android` and the SDK for Flutter and Gradle builds, `~/.cursor` for
cursor-agent), and Docker Desktop's sandbox container, which holds its VM disk
and is often the largest leftover of all. These go in the entry's `optional`
list. They pass every check above, `kept` and `claimed` included, but land in a
row of their own, "Orphaned: Docker Desktop (optional)", whose description is
the entry's `note`: what the folder holds and when to leave it. Unchecked, like
every orphan row, so taking one is always a decision the user makes after
reading why. The same `key#optional` trick keeps them apart in the raw list:
`#` cannot occur in an id, so the key never collides with a real bundle id.

A note alone was not enough. The first scan with these rows, on the machine that
found the VS Code bug, offered `~/.docker`: Docker Desktop was gone, but OrbStack
was installed and its `docker` reads that folder. So `keptByCommand` names the
commands that keep each shared folder (`~/.docker` by `docker`, `~/.android` and
the SDK by `adb`, `flutter`, `emulator`), and while any of them is on PATH the
folder joins `kept`, whichever app lists it. It is per folder, not per app, on
purpose. Someone who moves from Docker Desktop to OrbStack still has `docker`,
and a per-app rule would then hide Docker Desktop's VM disk, the one leftover
most worth offering. `type -P` finds only executable files, so a command left
behind as a dangling link into the deleted app keeps nothing.

That container is the one exception to "app sandboxes are never touched". The
orphan scan never walks `~/Library/Containers`; only a path a rule names
there, for an app that is gone, is ever offered, and only as optional.

What stays out entirely: a parent folder a vendor's other products share
(`JetBrains`, `Google`, `JetBrains/consentOptions`), and `~/.claude`, which
Claude Code keeps whether or not Claude desktop is installed.

<a id="sizing"></a>
## One du per category

compute_sizes_write used to `du` each path of a category on its own. A row of a
thousand paths — old transcripts — cost a thousand forks: 10.8 s here, against
0.1 s for one `du -sk` over the whole list. `paths_kb` hands the list to du
through `xargs -0`, which also splits one too long for a single command line.
The total differs in one way, on purpose: du counts a hard-linked file once per
run, so a file linked into two paths of one row is no longer counted twice. An
empty list must never reach du, whose bare `du -sk` sizes the current
directory; macOS's xargs runs nothing on empty input anyway, so that guard is
for an xargs that does.

<a id="sort-by-size"></a>
## sort_by_size

sort_by_size — order the menu biggest-first, so the rows worth the most disk
are the ones you land on. Sorts an index list through `sort` rather than in
the shell: bash 3.2 (what macOS ships) has no associative arrays, and the
ties matter — `sort -s` keeps equal-sized rows in their rules-file order, so
the grouping the JSON authors chose survives.
Must run after compute_sizes; re-run after anything that changes CAT_KB.

<a id="terminal-size"></a>
## Terminal size comes from fd 3 too

Terminal size. Ask fd 3 — the one handle on the terminal this script is
guaranteed to hold — and never fd 0: under `curl … | bash` fd 0 is the *script*,
so `stty size` there fails outright. The tput fallback cannot cover for that,
because tput sizes its *output* fd and both callers run inside $(...),
where fd 1 is a pipe — so tput answers from static terminfo (24x80) rather than
from the window. $LINES/$COLUMNS are empty too (bash only maintains them when
interactive). All three together silently pinned every piped run — which is
very nearly every run — to a 24x80 layout, ignoring the rest of the window.
The tput/$LINES/constant tail stays on for the no-tty case, where fd 3 is
/dev/null and `stty size <&3` correctly reports nothing.

<a id="display-columns"></a>
## Display columns, _cw and is_ascii

Display columns, which are not the same thing as characters: an East Asian Wide
character (CJK, Kana, Hangul, fullwidth forms) and an emoji each take TWO. The
layout budgets rows in columns, so measuring in characters would let a
repo path under ~/プロジェクト render wider than its row was sized for — it
wraps, the frame grows past `rows`, and the screen scrolls on every repaint.

Classify by UTF-8 lead byte, which printf hands back as a signed char: 0xE3 (227)
is where U+3000 and up begins — CJK/Kana/Hangul, and 0xF0 for emoji — so >= 227
is two columns and anything below is one. That deliberately leaves Latin,
Vietnamese, Greek and Cyrillic on the one-column side, which is correct for them.
Known gap: a handful of U+2xxx symbols (⚡ ☕ ⛅) measure 1 but render 2. They only
ever appear as rule icons, which sit in an unpadded column of their own, so every
row shifts alike and nothing misaligns.

is_ascii <text> — true when every character is ASCII, so no character can be
wide and columns == characters. shorten_left, dwidth and clip_plain hang their
fast paths on it.

It must be a character CLASS and never a bracket range, which is the shape this
was first written in and the bug that shipped: a range is resolved by
LC_COLLATE, and cdm pins only LC_CTYPE (see the top of the file). Under any
locale but C/POSIX — 284 of the 288 installed on a stock macOS — the letters
and digits collate *above* `~`, so ' ' through '~' is a punctuation-only
interval and `*[!\ -~]*` answered "not ASCII" for `abc`. All three fast paths
were unreachable for very nearly every user. It hid because it failed *open*,
into a slower path that is correct: no wrong output, just many times the work
on the very strings the fast path exists to make cheap, and no assertion about
output can see that. [[:ascii:]] is LC_CTYPE-based and cannot regress that way.
[[:print:]] is not a substitute — it takes the fast path for CJK.

<a id="k-add"></a>
## _k_add

_k_add <cap> <label> — append one "KEY label" pair to the line being built by
build_keys_line. Writes both forms in lockstep: _S is styled, _P is a plain
shadow of the same display width, since _S is unmeasurable (its escapes carry
no columns). A cap is ${#cap}+2 wide in BOTH modes — reverse video pads with a
space either side, --no-color brackets it — so _P's " cap " matches each.

<a id="keys-line"></a>
## build_keys_line

build_keys_line <cols> — build the shortcut hint line to fit <cols> on ONE
physical line. Sets _S (styled, ready to print) and _P (plain, for measuring).

This line cannot be clip_plain'd like the item rows and the description: its
right edge holds `q quit`, the one key a user must never lose. So it degrades
by tier instead of by truncation, shedding first the labels whose key already
implies them (↑↓ move, Enter details), then the rest. Widths are mode-
independent, so --no-color picks the same tier.
  1: everything spelled out          95 cols (81 under --dry-run)
  2: self-evident labels dropped     76 cols (64)
  3: caps only                       44 cols (38)

<a id="status-line"></a>
## build_status_line

build_status_line <cols> — the menu's second row: what is selected, what the
scan found in total, and what the volume looks like. Sets `_SS`/`_SP` exactly as
build_keys_line sets `_S`/`_P`, and for the same reason — a styled string cannot
be measured, so a plain shadow is built alongside it and the two must stay in
lockstep.

It degrades by tier rather than by clipping, in the order the numbers stop being
about this run:
  1: selection, max reclaimable, disk    ~79 cols (grows with the figures)
  2: selection, max reclaimable          ~45
  3: selection only                      ~34

The disk goes first because it is context; the max reclaimable goes second
because it does not move as the user toggles rows. What survives to the floor is
the pair that answers "what happens if I press c right now".

This row used to be a fixed string short enough that fitting was never a
question. It is not any more, and the failure mode is not cosmetic: the frame is
a fixed height (see the chrome note below), so a status row that wraps to two
physical lines pushes the frame past the bottom of the window and scrolls the
terminal on *every* repaint.

<a id="menu-chrome"></a>
## The menu's fixed chrome

Chrome is title, status, the [restart note](#restart-estimate) when there is
one, keys, ↑-scroll, ↓-scroll, description; every other terminal row goes to the
item list. Item rows and the description are clipped
to the terminal width and the keys line is tier-fitted to it, so each
is one physical line and this count is exact — the list fills the screen, and
the frame is exactly `rows` lines tall (the last one unterminated; see the
newline strip at the end).
keys_h is measured rather than assumed to be 1: below ~44 columns even the
narrowest tier wraps, and the list must still not overrun the screen.

<a id="short-windows"></a>
## Short windows shed chrome

A window too short to seat the full chrome *and* a usable list sheds the
optional chrome — the restart note first, then the description, then the two
scroll indicators —
rather than emit a frame taller than the screen. Overrunning would scroll
the terminal on every repaint, which is far worse than a missing hint line:
it stacks a copy of the menu into the scrollback each time. Reachable now
that the real window size is honoured; a tmux split can be a few rows tall.

<a id="scroll-clamp"></a>
## Clamping SCROLL to the last page

Clamp to the last page. Every correction before it only pulls SCROLL toward the
cursor; none bounds it by the list's end. When the window *grows*, viewport
grows with it, and a SCROLL left over from the smaller window would strand
the list partway down — a few rows under a bogus "↑ N more above", with the
rest of the window blank.

<a id="name-column"></a>
## The name column's width

Name column width. The fixed furniture around it — cursor, box, icon, size
and the gaps — is 20 display cols, so a row measures 20 + name_w and the
summary that follows takes what's left. Size the column to the longest name
rather than to a constant, so a wide window spends its columns showing whole
project paths instead of padding. Clamped so the summary keeps a usable
share and a narrow window still fits. Forks nothing; this runs every frame.
Measured in display columns, not characters — the clippers honour the
same unit, so the row is exactly as wide as it was budgeted no matter what
script the names are written in.

<a id="padding"></a>
## Why padding is done by hand

One run of blanks, sliced per row to pad the name column. printf's own
`%-Ns` pads to N *bytes*, not characters, so it short-changes every name
carrying a non-ASCII byte — a repo path with diacritics ("Tiếng-Việt" is 10
characters but 14 bytes) gets no padding at all and drags the size column
left. Built once per frame rather than per row; no forks either way.

<a id="name-clipping"></a>
## Which end a name clips from

Clip the name to the name column so a long name can't push the line wide.
Project rows are named by path, where the tail — the repo itself — is
what identifies the row and the leading directories are the expendable
part, so those clip from the left. Every other name is a label, and
clips from the right.

<a id="last-newline"></a>
## The frame's last newline

Drop the frame's final newline. That line sits on the terminal's bottom row,
and a newline *there* scrolls the whole screen up one — dragging the title
off the top on every single frame. (Invisible until the size was honoured,
since a 24-line frame never reached the bottom of a real window.) Stripped
here rather than special-cased at each emission, because which line lands
last depends on how much chrome the window was tall enough to keep.

<a id="repaint"></a>
## Repainting in place

Repaint in place: home, overwrite every line (each already ends in $K, which
clears its tail), then erase-below to wipe whatever a shorter frame left
behind. Deliberately not \033[2J: erasing the *display* scrolls the outgoing
frame into the scrollback on Terminal.app and iTerm2, so every redraw stacked
another copy of the menu up there — and resizing the window reflowed the
whole pile back into view.

'%s', never printf "$buf": the frame contains repo paths, and as a format
string a directory named `ha\nck` or `esc\033[41m` would inject newlines and
escape sequences of its own. These two are constant formats with no data.

<a id="frame-cost"></a>
## A keypress must not fork

Every ↑/↓ repaints the whole frame, so render_menu's cost *is* the cursor's
latency. It used to fork per visible row: a `$(human_kb …)` (itself an awk),
a `$(clip_plain …)` or `$(shorten_left …)`, a `$(printf …)`, plus `$(seq …)`
for the loop, two `stty`+`awk` pairs for the window size, and a `$(cat_indices)`
under each of selected_count/selected_kb/total_kb for the status row. On a
45-row list that measured ~380ms a frame — a visibly sticky cursor, and held
arrow keys queued up and kept scrolling after release.

Now a frame forks nothing once warm (~19ms on the same list):

- `_clip_plain` / `_shorten_left` return through `_CLIP`, the way dwidth returns
  through `_DW`. `clip_plain` / `shorten_left` remain as printing wrappers for
  callers outside the hot path, and for the tests.
- `_hk` memoizes human_kb in a variable named for the value (`_HKM_<kb>`) —
  bash 3.2 has no associative arrays, but indirect expansion does the same job.
  human_kb stays the one formatter, so there is no second rounding rule to
  drift from awk's `%.2f` (which rounds a binary value, not a decimal one).
- `term_size` only re-asks stty when SIZE_STALE is set: at start, and by the
  WINCH trap alongside NEED_REDRAW.
- build_status_line sums the selection in-line, and rows print with `printf -v`.

Keep it that way: any `$(...)` added to render_menu or the functions it calls
costs one fork per row per keypress.

<a id="wait-any-key"></a>
## wait_any_key

wait_any_key — block until a real keypress. On shells whose read returns when
a trapped SIGWINCH (terminal resize) fires, that wake carries no key; absorb it
so a resize never dismisses a "press any key" prompt. (On bash 3.2 read simply
restarts, so this just blocks until a key — same intended effect.) Stops on a
real key or on stdin EOF.

<a id="trash-first"></a>
## Emptying the Trash comes first

Rows are cleaned in menu order, biggest first, except the one that empties the
Trash. After a row that moves things there it would erase them for good, in the
same run that calls them recoverable, and `a` ticks both. So `clean_order` puts it
first: it erases what was in the Trash before the run, as its row says, and what
the run moves there stays.

<a id="rotate-log"></a>
## rotate_log

rotate_log — cap clean.log, keeping the newest LOG_KEEP_BYTES.

Deliberately truncate-in-place rather than clean.log.1 + clean.log.2: a
rotation scheme that keeps N generations still grows without bound in the
only dimension that matters here (total bytes on disk), which is the thing
this exists to stop. One file, one ceiling.

<a id="after-clean-menu"></a>
## The post-clean prompt

after_clean_menu — the one question asked after a clean has run: rescan (`r`),
open the donate link (`b`), or quit (`q`). Returns 0 to rescan and 1 to quit; the main loop does
the work, so the prompt only decides.

**Quit is the default**, and everything that is not an explicit `r` or `b`
reaches it — Enter, `q`, Esc, an unrecognized key, a closed stdin. The clean has
already happened by this point, so there is nothing to lose by leaving and no
reason to nag someone into answering precisely. It replaced an unconditional
"press any key to return to the menu" followed by an automatic rescan: that
rescan cost a full second scan every time, and the common case — clean, read the
receipt, leave — had to walk back through a menu to get out.

`b` is the exception that re-asks, because opening a browser is not an answer to
"what next". Press it three times and the link opens three times; the prompt is
still waiting afterwards.

It is `b` — for the "buy me a coffee" label it sits beside — and not the obvious
`d` for donate, because the menu one screen earlier already spends `d` on
details. The two prompts never share a screen, so nothing would have broken; one
letter carrying two meanings is simply a debt a keymap never pays off. `d` is
therefore not a key here at all, and takes the default like anything else.

The prompt reads fd 3 like every other keypress in the tool
([why](#fd-3)), and absorbs a SIGWINCH-interrupted read the way the confirm and
wait_any_key do, so a resize is never mistaken for an answer.

<a id="typeahead"></a>
## Keys typed while cdm is busy

mute_keys / unmute_keys / drain_keys — keys typed while cdm is busy are not
echoed and never answer the next prompt.

**The bug.** The terminal queues every keypress, and the scan takes seconds. The
menu's first `read` then took whatever was waiting: an Enter pressed mid-scan
opened the details view the moment the menu appeared, and keys typed while a
clean was deleting answered "What next?". They were also echoed over the
spinner.

**The fix.** From the start of the busy phase (after `sweep_stale_scan_dirs`,
before rule resolution) to the menu, through `run_cleanup`'s deletions, and
through the rescan after a clean, `mute_keys` saves `stty -g` and sets
`-echo -icanon min 0 time 0` on fd 3. Typed keys stay off the screen and wait in
the queue. `unmute_keys` then reads that queue with `cat` and restores the saved
state. `drain_keys` is the two back to back, called right before
`Proceed? (y/N)` so a confirm that deletes things only takes a key typed after
it is shown.

- **Why `cat` under MIN 0 TIME 0.** It is the one portable "read what is there
  and stop" on a tty: with both at 0 a read returns at once with whatever is
  queued, or 0 bytes, and `cat` stops at the 0. bash 3.2 has no way to ask: its
  `read -t` takes whole seconds only (no `-t 0` poll), and `read -n` sets VMIN=1
  for itself, so a read loop blocks on an empty queue. Switching off ICANON also
  makes a partial line typed before the mute (no Enter yet) readable, so it is
  dropped too.
- **Only interactive runs on a terminal.** `NON_INTERACTIVE` must be 0 and fd 3
  a tty. A `-y` run has no prompt to protect, and `cdm -y &` calling `stty` on
  its controlling terminal from the background would be stopped by SIGTTOU.
  With no terminal fd 3 is /dev/null and there is nothing to mute.
- **The menu loop does not drain before every read.** Holding ↓ sends a stream
  of repeats that must all land; dropping the queue each time would make key
  repeat stutter. It drains once, on entry after a busy phase.
- **Always given back.** `cleanup_on_exit` calls `unmute_keys`, so a normal
  exit, Ctrl-C, TERM and HUP during a busy phase all restore echo and line
  mode, and the keys typed mid-scan are dropped rather than spilling into the
  user's shell. Ctrl-C still works while muted: ISIG stays on. The exit itself
  hears no signal: a second Ctrl-C used to kill the `stty` that gives the terminal
  back, or the `rm` of the scan folder. Four or five quick ones left the shell
  without echo in 15 of 38 runs.
- **The drain never meets line mode.** `cat` returns on its own only under
  MIN 0 TIME 0; in line mode it waits for a whole line, and the run hangs
  before the menu. That happened under sudo twice over (see #sudo-accounts).
  So `mute_keys` sets `KEYS_SAVED` only once its `stty` succeeded, and tries
  that `stty` twice: a run started in the background of its terminal is stopped
  by the first, which on macOS then fails with EINTR, and the second runs in
  the foreground. A mute that did not take saves nothing, and `unmute_keys`
  then does nothing. And `unmute_keys` sets `-icanon min 0 time 0` again right
  before its `cat`, skipping the `cat` if that fails: sudo copies its own
  terminal's modes onto the run's pty whenever it is continued after a stop
  (Ctrl-Z, then `fg`, while a run under sudo is busy).
- **PENDIN.** Switching ICANON back on makes the macOS kernel set PENDIN
  ("retype pending input on the next read") in the local flags itself. It is
  the kernel's, cleared at the next read, and with the queue drained there is
  nothing to retype; `tests/test_typeahead.sh` masks it when comparing
  `stty -g`. bash's own `read -s -n 1` sets it the same way.

`tests/test_typeahead.sh` drives the three functions in a real pty
(`script -q /dev/null`). The call sites in the main flow (the mute before rule
resolution, the unmute before the menu, the rescan pair) are top-level code
below the `CDM_LIB` hook, which no test reaches; they were checked by hand in a
pty with an Enter typed mid-scan. The sudo hang was reproduced, and its fix
checked, by running cdm under a small pty monitor that starts it in the
background and brings it forward on SIGTTOU, as sudo does; that monitor is not
part of the suite, which fakes the failing `stty` with a shell function
instead.

<a id="timed-keys"></a>
## The menu's timed read runs in a subshell

timed_keys — up to n keys typed within a second. The menu polls with it (see
#resize-redraw), and Esc is told from an arrow key by what follows within that
second. It is the only `read -t` in cdm, and it only ever runs in a `$( )`.

- **What a timed read can leave behind.** bash 3.2 keeps a counter,
  `interrupt_immediately`, that says whether a signal may be acted on at once.
  `read` adds one while it waits for a key and takes it off afterwards, also when
  its time runs out. But the time starts before `read` puts the terminal in its
  own mode, and that waits until the terminal has taken all the output. When it
  takes none for a whole second (a frozen window, a stalled connection), the time
  runs out before the one was added, and the counter ends up at -1. Not zero is
  all bash asks, so from then on, in that shell and in every subshell it starts,
  a signal no longer waits for the running command.
- **What that did.** Ctrl-C during a clean normally reaches the part that moves
  or deletes and cdm itself, and cdm waits for that part. With the mark, cdm
  exited at once, and the part that was moving archived sessions ended with its
  `mv`: two sessions in the Trash, no receipt, no undo command. Three of eight
  runs did that under a test driver that does not read the terminal while it
  sleeps; every run did with the terminal paused at the menu.
- **The subshell.** It takes the mark with it when it ends. That is one fork a
  second while the menu waits, and one per key.
- **It exits by itself on a signal.** A subshell starts without cdm's traps. Left
  at that, Ctrl-C at the menu killed it outright, and `read` never gave the
  terminal its echo and line mode back.

`tests/test_timed_keys.sh` shows both in a real pty; `tests/test_portability.sh`
checks that nothing else in cdm reads with a timeout, since the menu loop is
top-level code no test reaches.

<a id="donate-link"></a>
## The donate link is opened, not fetched

`open_donate` hands DONATE_URL to `open(1)` — the only thing in cdm that can
reach the network on a user's behalf, and it does so on a single explicit
keypress, after a clean, in the one place the URL was already being printed.
cdm still makes no request of its own: rule JSON remains the only thing it
*fetches*, there is no telemetry, and nothing is sent anywhere. Handing a URL to
the user's browser is what clicking the printed link would have done anyway.

When `open` is unavailable or refuses — piped into a container, over ssh, a Mac
with no handler for https — the URL is printed instead. That fallback is not
politeness: the keypress means "show me this", and a silent failure would look
like the tool ignoring it.

<a id="resize-redraw"></a>
## Redraw on resize

---- Interactive menu ------------------------------------------------------
Redraw on terminal resize. A SIGWINCH sets NEED_REDRAW; the read polls
with a 1s timeout because bash 3.2's read does NOT return early when a signal
fires (it restarts) — so we can't rely on the trap interrupting the read and
instead wake at least once a second to act on the flag (see #timed-keys). To avoid flicker the
menu is re-rendered only when something changed ($dirty): a keypress or resize.
