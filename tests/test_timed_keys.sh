#!/bin/bash
# timed_keys (cdm) — the menu's read, which gives up after a second.
#
# What the assertions below are shaped around:
#
#   * bash 3.2's `read -t` can leave a mark in the shell that ran it: its second
#     runs out while the terminal takes no output, and from then on a trapped
#     signal is no longer kept until the running command is done. In cdm's own
#     shell that made Ctrl-C end a clean before its receipt, with the way back.
#     see docs/DESIGN.md#timed-keys
#   * the mark itself cannot be read, so the harness looks at what it does: a
#     signal comes while a child runs, and the child sees whether the trap has
#     run already. A premise row shows that a bare read does leave the mark
#     here; without it the row about timed_keys would prove nothing.
#   * Ctrl-S typed into the pty stops its output and Ctrl-Q lets it go on. That
#     is the terminal that takes no output for a while: a busy or frozen window.
#   * TERM stands in for Ctrl-C: a suite started in the background has INT
#     ignored, and so has everything it starts.
#   * the pty, the feeder and the files that keep them in step are those of
#     tests/test_typeahead.sh.

. "$(dirname "$0")/lib.sh"

T_DIR="$HOME/timed"
mkdir -p "$T_DIR/home" || exit 1
T_RES="$T_DIR/results"
T_HARNESS="$T_DIR/harness.sh"

cat > "$T_HARNESS" <<'HARNESS'
# Runs inside the pty. $1 = cdm, $2 = sandbox HOME, $3 = sync/results dir.
CDM_BIN="$1"; export HOME="$2"; export S="$3"
set --
CDM_LIB=1 . "$CDM_BIN"
R="$S/results"
# st — the terminal's settings, minus PENDIN (kernel-owned, see test_typeahead.sh).
st() {
    local g lf
    g=$(stty -g <&3 2>/dev/null)
    lf=${g#*:lflag=}; lf=${lf%%:*}
    printf '%s' "${g/:lflag=$lf:/:lflag=$(printf '%x' $(( 0x$lf & ~0x20000000 ))):}"
}
# ask <n> — have the feeder type <n>, and give the pty time to deliver it.
ask() { touch "$S/ready$1"; while [ ! -e "$S/typed$1" ]; do sleep 0.05; done; sleep 0.3; }
# when_trapped — a signal comes while a child runs: does the trap wait for the child?
when_trapped() {
    rm -f "$S/trapped"
    trap ': > "$S/trapped"' TERM
    /bin/bash -c 'kill -TERM "$PPID"; i=0
        while [ ! -e "$S/trapped" ] && [ "$i" -lt 15 ]; do sleep 0.05; i=$((i + 1)); done
        [ -e "$S/trapped" ] && echo at once || echo after the child'
}

# In a subshell, which takes the mark with it when it ends.
( ask 1; printf .; IFS= read -r -s -n 1 -t 1 k <&3; ask 2; echo "bare=$(when_trapped)" >> "$R" )
ask 3; printf .; k=$(timed_keys 1); ask 4; echo "timed=$(when_trapped)" >> "$R"

got() { local k s; k=$(timed_keys "$1"); s=$?; echo "[$k] $s"; }
ask 5; echo "key=$(got 1)" >> "$R"
ask 6; echo "enter=$(got 1)" >> "$R"
ask 7; k=$(timed_keys 1); [ "$k" = "$ESC" ] && echo "arrow=Esc $(got 2)" >> "$R"
SECONDS=0; k=$(timed_keys 1); echo "none=[$k] $? $([ "$SECONDS" -ge 1 ] && echo waited || echo at once)" >> "$R"

# Last: a broken timed_keys leaves the terminal unfit for more.
before=$(st)
trap : TERM
( sleep 0.4; kill -TERM 0 ) &      # everyone at the terminal, as with Ctrl-C
k=$(timed_keys 1); s=$?
wait
echo "signal=[$k] $([ "$s" -ne 0 ] && echo no key || echo a key)" >> "$R"
[ "$(st)" = "$before" ] && echo "signal_terminal=as it was" >> "$R" || echo "signal_terminal=changed" >> "$R"
echo done >> "$R"
touch "$S/ready_end"
HARNESS

: > "$T_RES"
# feed <n> <keys> [tries] — type <keys> once the harness asks for <n>, or after so many tries.
feed() {
    local i=0
    while [ ! -e "$T_DIR/ready$1" ] && [ "$i" -lt "${3:-400}" ]; do sleep 0.05; i=$((i + 1)); done
    printf "$2"; touch "$T_DIR/typed$1"
}
# Ctrl-Q comes after ten seconds in any case: a read that waits for the terminal
# would otherwise hang the test instead of failing it.
{ feed 1 '\023'; feed 2 '\021' 200; feed 3 '\023'; feed 4 '\021' 200
  feed 5 Q; feed 6 '\r'; feed 7 '\033[B'; feed _end ''; } \
    | script -q /dev/null /bin/bash "$T_HARNESS" "$CDM_BIN" "$T_DIR/home" "$T_DIR" > "$T_DIR/screen" 2>&1

res() { sed -n "s/^$1=//p" "$T_RES"; }

assert_eq done "$(tail -n 1 "$T_RES")" 'the pty harness ran to the end'

# ---- the mark -----------------------------------------------------------------
assert_eq 'at once' "$(res bare)" 'premise: a read -t that ran out while the terminal took no output leaves its mark'
assert_eq 'after the child' "$(res timed)" 'timed_keys leaves none: a signal still waits for the running command'

# ---- the keys -----------------------------------------------------------------
assert_eq '[Q] 0' "$(res key)" 'a key comes through'
assert_eq '[] 0' "$(res enter)" 'Enter is an empty key, and not a timeout'
assert_eq 'Esc [[B] 0' "$(res arrow)" "an arrow key's sequence comes through in two reads"
assert_eq '[] 1 waited' "$(res none)" 'no key within a second fails'

# ---- a signal while it waits -----------------------------------------------------
assert_eq '[] no key' "$(res signal)" 'a signal is not a key'
assert_eq 'as it was' "$(res signal_terminal)" '...and the terminal keeps its echo and line mode'

test_summary
