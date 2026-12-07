#!/bin/bash
# A rustup home outside ~/.rustup — RUSTUP_DIR (cdm's rustup_dir), the @rustup/ rule
# token, and the rustup kinds' rule off $HOME, in_rustup_home. RUSTUP_HOME may name a
# home inside $HOME (an XDG layout) or one several accounts share outside it, the way
# an installer that keeps one toolchain set for every account on the Mac does. Outside
# $HOME only rustup itself removes anything there. See docs/DESIGN.md#rustup-home.
#
# What the assertions below are shaped around:
#
#   * RUSTUP_DIR is resolved once, like HOME_P: an absolute RUSTUP_HOME with no "..",
#     a real folder that holds rustup's settings.toml. Inside the home it is spelled
#     under $HOME, so is_safe_target reads it like any ~ path.
#   * outside the home, in_rustup_home takes only a toolchain, or what is in one,
#     strictly inside RUSTUP_DIR/toolchains, lexically and once the parent is
#     resolved. Inside the home it declines and is_safe_target alone decides, so a
#     rustup home in ~/Documents stays out of reach.
#   * only what this user can remove is offered: a shared home may be read-only here.
#   * the rows say the home is outside yours, and the clean runs rustup with
#     RUSTUP_HOME set to it. rustup is a shell function that logs what it is asked
#     and deletes nothing.
#
# As in test_user_folder.sh, $HOME moves to $TEST_HOME/home and the shared home is
# $TEST_HOME/shared/rustup, outside it, so an acceptance there can only come from
# in_rustup_home. Every "must refuse" fixture exists first, so the refusal comes from
# the rule under test.

. "$(dirname "$0")/lib.sh"

reset_cats() { CAT_ICON=(); CAT_NAME=(); CAT_DESC=(); CAT_METHOD=(); CAT_DEFAULT=()
               CAT_PATHS=(); CAT_KB=(); CAT_SEL=(); CAT_PMETHOD=(); CAT_SUMMARY=()
               CAT_PROCS=(); N=0; PARSED_OK=0; }

T_LOG="$TEST_HOME/rustup-calls.log"; : > "$T_LOG"
rustup() { printf '%s|%s\n' "${RUSTUP_HOME:-}" "$*" >> "$T_LOG"; echo "info: done"; }

# mkhome <dir> — a rustup home whose default toolchain is stable.
mkhome() {
    mkdir -p "$1/toolchains"
    printf 'version = "12"\ndefault_toolchain = "stable-aarch64-apple-darwin"\nprofile = "default"\n' > "$1/settings.toml"
}
# mktc <toolchain dir> — a toolchain with its rust-docs component installed.
mktc() {
    mkdir -p "$1/bin" "$1/lib/rustlib" "$1/share/doc/rust/html/std"
    echo x > "$1/bin/rustc"
    echo x > "$1/share/doc/rust/html/std/index.html"
    printf 'rustc-aarch64-apple-darwin\nrust-docs-aarch64-apple-darwin\n' > "$1/lib/rustlib/components"
}
# rd <RUSTUP_HOME> — what rustup_dir makes of it, run from the sandbox's top.
rd() { ( cd "$TEST_HOME" && RUSTUP_HOME="$1" && rustup_dir ); }
# with_dir <RUSTUP_DIR> <path> — in_rustup_home against another rustup home.
with_dir() { ( RUSTUP_DIR="$1"; in_rustup_home "$2" ); }

# ---- the sandbox ----------------------------------------------------------------------

HOME="$TEST_HOME/home"; mkdir -p "$HOME"; HOME_P=$(cd -P "$HOME" && pwd -P)
mkhome "$TEST_HOME/shared/rustup"
SH=$(cd -P "$TEST_HOME/shared/rustup" && pwd -P)
NT="$SH/toolchains/nightly-2026-01-01-aarch64-apple-darwin"
ST="$SH/toolchains/stable-aarch64-apple-darwin"
mktc "$NT"; mktc "$ST"
# Another rustup home, one RUSTUP_HOME does not name: never reached.
OT="$TEST_HOME/other/rustup/toolchains/1.98-aarch64-apple-darwin"
mkhome "$TEST_HOME/other/rustup"; mktc "$OT"

# ---- rustup_dir -----------------------------------------------------------------------------

assert_eq "$SH" "$(rd "$TEST_HOME/shared/rustup")" "a home outside \$HOME, resolved"
ln -s "$TEST_HOME/shared/rustup" "$TEST_HOME/link-to-rustup"
assert_eq "$SH" "$(rd "$TEST_HOME/link-to-rustup")" "a link to a home resolves to the home"
assert_eq "" "$(rd "")" "no RUSTUP_HOME: no folder"
assert_eq "" "$(rd "shared/rustup")" "a relative RUSTUP_HOME is refused, though it names a home from here"
assert_eq "" "$(rd "$TEST_HOME/shared/../shared/rustup")" "a '..' in it is refused, though it names a home"
assert_eq "" "$(rd "$TEST_HOME/missing")" "a folder that is not there"
mkdir -p "$TEST_HOME/plain/toolchains"
assert_eq "" "$(rd "$TEST_HOME/plain")" "a folder without settings.toml is no rustup home"

# Inside the home it is spelled the way is_safe_target reads ~ paths: under $HOME,
# which in this sandbox is not the resolved spelling (/var is a link to /private/var).
assert_ok "premise: \$HOME is not spelled as it resolves" test "$HOME" != "$HOME_P"
mkhome "$HOME/.local/share/rustup"
mktc "$HOME/.local/share/rustup/toolchains/nightly-2026-01-01-aarch64-apple-darwin"
assert_eq "$HOME/.local/share/rustup" "$(rd "$HOME/.local/share/rustup")" "in the home it is spelled under \$HOME"
assert_eq "$HOME/.local/share/rustup" "$(rd "$HOME_P/.local/share/rustup")" \
    "...even when RUSTUP_HOME spells the resolved home"
# in_rustup_home does not count on that spelling: a home in $HOME is refused either way.
assert_fail "in_rustup_home refuses a home in \$HOME spelled as it resolves" \
    with_dir "$HOME_P/.local/share/rustup" "$HOME_P/.local/share/rustup/toolchains/nightly-2026-01-01-aarch64-apple-darwin"

# cdm resolves it itself when it starts, as it does HOME_P. The value comes back
# through a file: the sourced cdm's EXIT trap prints an escape on the way out.
( export RUSTUP_HOME="$TEST_HOME/link-to-rustup"; set --
  CDM_LIB=1 . "$CDM_BIN" && printf '%s' "$RUSTUP_DIR" > "$TEST_HOME/rustup-dir.out" ) >/dev/null 2>&1
assert_eq "$SH" "$(cat "$TEST_HOME/rustup-dir.out" 2>/dev/null)" "cdm reads RUSTUP_HOME into RUSTUP_DIR when it starts"

# From here on $HOME is spelled as it resolves, as it is on a real Mac.
HOME="$HOME_P"

# ---- the @rustup/ token -------------------------------------------------------------------------

RUSTUP_DIR="$SH"
assert_eq "$SH/toolchains/x" "$(expand_tilde "@rustup/toolchains/x")" "@rustup/ is RUSTUP_DIR"
assert_eq "@rustup/toolchains/x" "$( RUSTUP_DIR=""; expand_tilde "@rustup/toolchains/x" )" \
    "no rustup home: the token stays as written, a relative path"
assert_eq "@rustupx/y" "$(expand_tilde "@rustupx/y")" "a near-miss is no token"
assert_eq "$HOME/.rustup" "$(expand_tilde "~/.rustup")" "~ is still \$HOME"

# ---- in_rustup_home ---------------------------------------------------------------------------

assert_fail "premise: is_safe_target refuses the shared home, which is not in \$HOME" is_safe_target "$NT"
assert_ok "a toolchain in the shared home"     in_rustup_home "$NT"
assert_ok "a toolchain's docs"                 in_rustup_home "$NT/share/doc/rust/html"
assert_ok "rustup_target_ok takes it too"      rustup_target_ok "$NT"

assert_fail "the home itself"                  in_rustup_home "$SH"
assert_fail "its settings.toml"                in_rustup_home "$SH/settings.toml"
assert_fail "its toolchains folder"            in_rustup_home "$SH/toolchains"
assert_fail "toolchains/ with a slash"         in_rustup_home "$SH/toolchains/"
assert_fail "toolchains/. — the folder again"  in_rustup_home "$SH/toolchains/."
assert_fail "a ./ segment"                     in_rustup_home "$SH/toolchains/./nightly-2026-01-01-aarch64-apple-darwin"
assert_fail "a .. segment, even one that stays inside" in_rustup_home "$NT/../stable-aarch64-apple-darwin"
assert_fail "a toolchain that is not there"    in_rustup_home "$SH/toolchains/1.98-aarch64-apple-darwin"
assert_fail "a toolchain in another rustup home" in_rustup_home "$OT"
assert_fail "...which rustup_target_ok refuses too" rustup_target_ok "$OT"
ln -s "$SH/toolchains" "$TEST_HOME/into-toolchains"
assert_fail "a path that only resolves into it" in_rustup_home "$TEST_HOME/into-toolchains/nightly-2026-01-01-aarch64-apple-darwin"
assert_fail "no rustup home: nothing"          with_dir "" "$NT"

# A home whose toolchains folder is a link to somewhere else.
mkdir -p "$TEST_HOME/shared2/rustup" "$TEST_HOME/elsewhere/nightly-2026-01-01-aarch64-apple-darwin"
printf 'version = "12"\n' > "$TEST_HOME/shared2/rustup/settings.toml"
ln -s "$TEST_HOME/elsewhere" "$TEST_HOME/shared2/rustup/toolchains"
SH2=$(cd -P "$TEST_HOME/shared2/rustup" && pwd -P)
assert_fail "a toolchains folder that links elsewhere" \
    with_dir "$SH2" "$SH2/toolchains/nightly-2026-01-01-aarch64-apple-darwin"

# ---- a home inside $HOME: is_safe_target decides ------------------------------------------------

XT="$HOME/.local/share/rustup/toolchains/nightly-2026-01-01-aarch64-apple-darwin"
RUSTUP_DIR=$(rd "$HOME/.local/share/rustup")
assert_fail "in the home, in_rustup_home declines" in_rustup_home "$XT"
assert_ok "...and is_safe_target takes it, like any ~ path" rustup_target_ok "$XT"
mkhome "$HOME/Documents/rustup"
DT="$HOME/Documents/rustup/toolchains/nightly-2026-01-01-aarch64-apple-darwin"
mktc "$DT"
RUSTUP_DIR=$(rd "$HOME/Documents/rustup")
assert_eq "$HOME/Documents/rustup" "$RUSTUP_DIR" "premise: RUSTUP_HOME names a home in ~/Documents"
assert_fail "a home in ~/Documents stays out of reach" rustup_target_ok "$DT"

# ---- scan_toolchains --------------------------------------------------------------------------------

RUSTUP_DIR="$SH"
mkdir -p "$HOME/code/app"
printf '[toolchain]\nchannel = "nightly-2026-01-01"\n' > "$HOME/code/app/rust-toolchain.toml"
SCAN_ROOTS=("~/code"); SCAN_PRUNE=(".git"); SCAN_DEPTH=6; PROJ_N=0; PROJ_DIRS=()
TC_ON=1; TC_ICON="🦀"; TC_NAME="Rust toolchain"; TC_DEFAULT=0; TC_DESC="D."
TC_GLOBS="~/.rustup/toolchains/*
@rustup/toolchains/*
$TEST_HOME/other/rustup/toolchains/*"

reset_cats; scan_toolchains
assert_eq "1" "$N" "one row: the shared nightly; stable, the default and another home's toolchain are left"
assert_eq "Rust toolchain: nightly-2026-01-01-aarch64-apple-darwin|$NT|rustup" \
    "${CAT_NAME[0]:-}|${CAT_PATHS[0]:-}|${CAT_METHOD[0]:-}" "the row: the toolchain's folder, removed by rustup"
assert_eq "outside your home · pinned by ~/code/app" "${CAT_SUMMARY[0]:-}" \
    "the summary says it is outside your home, then who pins it"
assert_eq "D. Pinned by ~/code/app, whose next build downloads it again. It is in $SH, outside your home folder: every account that uses that rustup home loses it." \
    "${CAT_DESC[0]:-}" "the description says every account that uses the home loses it"

# The clean: rustup runs against the shared home, and cdm itself removes nothing.
: > "$T_LOG"
CAT_SEL[0]=1; CAT_KB[0]=1024; NON_INTERACTIVE=1; DRY_RUN=0
t_out=$(run_cleanup 2>&1)
assert_eq "$SH|toolchain uninstall nightly-2026-01-01-aarch64-apple-darwin" "$(cat "$T_LOG")" \
    "the clean runs rustup with RUSTUP_HOME set to the shared home"
assert_ok "...and deletes nothing itself" test -d "$NT"
CAT_SEL[0]=0; NON_INTERACTIVE=0

chmod a-w "$SH/toolchains"
assert_fail "premise: a folder without write permission is read-only here (not run as root)" test -w "$SH/toolchains"
reset_cats; scan_toolchains
assert_eq "0" "$N" "a toolchains folder this user cannot write to: nothing offered"
chmod u+w "$SH/toolchains"
chmod a-w "$NT"
reset_cats; scan_toolchains
assert_eq "0" "$N" "a toolchain this user cannot write to: not offered"
chmod u+w "$NT"

RUSTUP_DIR=""
reset_cats; scan_toolchains
assert_eq "0" "$N" "no rustup home: the token matches nothing"
RUSTUP_DIR="$SH"

# ---- run_rustup_uninstall -----------------------------------------------------------------------------

: > "$T_LOG"
run_rustup_uninstall "$NT
$OT" >/dev/null 2>&1
assert_eq "$SH|toolchain uninstall nightly-2026-01-01-aarch64-apple-darwin" "$(cat "$T_LOG")" \
    "uninstall: the shared toolchain, through rustup; one in another rustup home is skipped"

# ---- register_rust_docs ---------------------------------------------------------------------------------

t_docs() { reset_cats; register_rust_docs "📖" "Rust offline docs" 0 "D." "$1"; }
t_docs "~/.rustup/toolchains/*
@rustup/toolchains/*
$TEST_HOME/other/rustup/toolchains/*"
assert_eq "$NT/share/doc/rust/html
$ST/share/doc/rust/html" "${CAT_PATHS[0]:-}" "the shared home's docs are offered; another home's are not"
assert_eq "nightly-2026-01-01-aarch64-apple-darwin, stable-aarch64-apple-darwin · outside your home" \
    "${CAT_SUMMARY[0]:-}" "the summary says they are outside your home"
assert_eq "D. Those in $SH, outside your home folder, go for every account that uses that rustup home." \
    "${CAT_DESC[0]:-}" "the description says every account that uses the home loses them"

mkhome "$HOME/.rustup"; mktc "$HOME/.rustup/toolchains/1.98-aarch64-apple-darwin"
t_docs "~/.rustup/toolchains/*
@rustup/toolchains/*"
assert_eq "1.98-aarch64-apple-darwin, nightly-2026-01-01-aarch64-apple-darwin, stable-aarch64-apple-darwin · some outside your home" \
    "${CAT_SUMMARY[0]:-}" "docs in both homes: some are outside yours"
rm -rf "$HOME/.rustup"

chmod a-w "$NT/share/doc/rust"
t_docs "@rustup/toolchains/*"
assert_eq "$ST/share/doc/rust/html" "${CAT_PATHS[0]:-}" "docs whose folder this user cannot write to are not offered"
chmod u+w "$NT/share/doc/rust"
chmod a-w "$NT/lib/rustlib"
t_docs "@rustup/toolchains/*"
assert_eq "$ST/share/doc/rust/html" "${CAT_PATHS[0]:-}" "...nor docs whose component list this user cannot rewrite"
chmod u+w "$NT/lib/rustlib"

: > "$T_LOG"
run_rustup_docs_remove "$NT/share/doc/rust/html
$OT/share/doc/rust/html" >/dev/null 2>&1
assert_eq "$SH|component remove rust-docs --toolchain nightly-2026-01-01-aarch64-apple-darwin" "$(cat "$T_LOG")" \
    "docs: removed by rustup in the shared home; another rustup home's are skipped"

# ---- RUSTUP_HOME naming ~/.rustup itself --------------------------------------------------------------
#
# Many shells export RUSTUP_HOME="$HOME/.rustup". Both globs then match the same
# toolchains, and each is offered once, as one in your home.

mkhome "$HOME/.rustup"; mktc "$HOME/.rustup/toolchains/nightly-2026-01-01-aarch64-apple-darwin"
RUSTUP_DIR=$(rd "$HOME/.rustup")
assert_eq "$HOME/.rustup" "$RUSTUP_DIR" "premise: RUSTUP_HOME names ~/.rustup"
reset_cats; scan_toolchains
assert_eq "1|$HOME/.rustup/toolchains/nightly-2026-01-01-aarch64-apple-darwin|pinned by ~/code/app" \
    "$N|${CAT_PATHS[0]:-}|${CAT_SUMMARY[0]:-}" "~/.rustup matched by both globs: one row, in your home"
t_docs "~/.rustup/toolchains/*
@rustup/toolchains/*"
assert_eq "$HOME/.rustup/toolchains/nightly-2026-01-01-aarch64-apple-darwin/share/doc/rust/html|nightly-2026-01-01-aarch64-apple-darwin" \
    "${CAT_PATHS[0]:-}|${CAT_SUMMARY[0]:-}" "...and its docs listed once"
rm -rf "$HOME/.rustup"
RUSTUP_DIR="$SH"

# ---- the shipped rules ---------------------------------------------------------------------------------------

reset_cats; TC_ON=0; TC_GLOBS=""
parse_pattern_stream "$CDM_ROOT/rules/dev-caches.json"
t_row=""
for i in $(cat_indices); do
    [ "${CAT_METHOD[$i]}" = "rustdocs" ] && t_row="${CAT_PATHS[$i]}"
done
assert_eq "$NT/share/doc/rust/html
$ST/share/doc/rust/html" "$t_row" "shipped dev-caches.json: the docs row reaches the home RUSTUP_HOME names"
scan_toolchains
t_row=""
for i in $(cat_indices); do
    [ "${CAT_METHOD[$i]}" = "rustup" ] && t_row="${t_row}${CAT_PATHS[$i]};"
done
assert_eq "$NT;" "$t_row" "shipped dev-caches.json: so does the toolchain row"

test_summary
