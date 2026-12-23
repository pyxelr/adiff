#!/bin/bash
# adiff end to end in a running Rex: opens a session "adiff-e2e" (or adiff-e2e-2, ... when taken)
# with three stand-in agents and adiff showing a demo repo in tuicr, then checks agents, send (and
# its refusals), the scan, a review reaching an agent whole, and the review flow itself: a comment
# in tuicr, export (y), pick the agent, and the review lands in its input (or stays in a file on
# esc). tuicr runs with its own home folder here, so your tuicr settings and saved reviews are left
# alone.
# Run from a Rex terminal: tests/e2e-rex.sh
#
# It never touches your clipboard. The session stays open for you to look at; close it when you
# are done. Needs tuicr and fzf.
set -u
here=$(cd "$(dirname "$0")/.." && pwd -P)
adiff=$here/bin/adiff
rex=${ADIFF_REX-$(command -v rex)}
[ -n "$rex" ] && [ -n "${REX_SERVER:-}${REX_BLOCK:-}" ] || { echo "e2e: run this inside a Rex terminal" >&2; exit 2; }
taken=$("$rex" ls --json | jq -r '.sessions[].label')
label=adiff-e2e n=1
while grep -qxF "$label" <<<"$taken"; do n=$((n + 1)); label=adiff-e2e-$n; done

tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
export ADIFF_DIR=$tmp/data ADIFF_SCAN_TTL=0 GIT_CONFIG_GLOBAL=/dev/null
# tuicr's settings and saved reviews (macOS keeps those under $HOME/Library) for the adiff panes
th=$tmp/home
mkdir -p "$th/.config/tuicr"
printf 'show_file_list = true\nsingle_file_view = true\n' >"$th/.config/tuicr/config.toml"
tuicr_here() { HOME=$th XDG_CONFIG_HOME=$th/.config tuicr "$@"; }
# the bash -c script of an adiff pane: adiff on the demo repo, then the shell stays to show what it printed
adiff_pane() { printf 'HOME=%q XDG_CONFIG_HOME=%q ADIFF_DIR=%q %q %q; sleep 3600' "$th" "$th/.config" "$ADIFF_DIR" "$adiff" "$demo"; }
pass=0 fail=0
ok() { pass=$((pass + 1)); printf '  ok    %s\n' "$1"; }
no() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/        /'; }
has() { if grep -qF -- "$2" <<<"$3"; then ok "$1"; else no "$1" "expected to find: $2"$'\n'"in:"$'\n'"$3"; fi; }
lacks() { if grep -qF -- "$2" <<<"$3"; then no "$1" "did not expect: $2"$'\n'"in:"$'\n'"$3"; else ok "$1"; fi; }
id_of() { jq -r '.initial_windows[0].block_ids[0] // .block_ids[0]'; }

demo=$tmp/demo
mkdir -p "$demo" && git -C "$demo" init -q &&
  printf 'def greet(name):\n    print("Hello, " + name)\n\ngreet("world")\n' >"$demo/hello.py" &&
  printf 'todo: tests\n' >"$demo/notes.txt" &&
  git -C "$demo" add hello.py notes.txt && git -C "$demo" -c user.name=t -c user.email=t@t commit -qm init &&
  printf 'def greet(name, excited=False):\n    print("Hello, " + name + ("!" if excited else ""))\n\ngreet("world", excited=True)\n' >"$demo/hello.py" &&
  printf 'todo: tests and docs\n' >"$demo/notes.txt"

# a stand-in agent: reports itself to Rex as <name>, optionally turns on bracketed paste and reports
# a state, then records every byte it receives (raw mode, so no line discipline gets in between;
# appending, so the test can empty the log while it runs)
agent() {  # agent <argv0> <log> <paste on|off> [state]: the bash -c script of one stand-in
  local pre=""
  # shellcheck disable=SC2016  # these printf lines run in the stand-in's shell
  [ "$3" = on ] && pre+='printf "\033[?2004h"; '
  # OSC 7501 ; state=... ST, the Program Status Protocol, with ST written as ESC backslash
  [ -n "${4:-}" ] && pre+='printf "\033]7501;state='"$4"':kind=permission:app=claude-code\033\\\\"; '
  printf '%sstty raw -echo; exec -a %q cat >>%q' "$pre" "$1" "$2"
}

echo "setup"
S=$("$rex" new "$label" -c "$demo" --window e2e --shell=none --json -- bash -c "$(agent claude "$tmp/a.log" on)")
sid=$(jq -r .session_id <<<"$S")
A=$(id_of <<<"$S")
B=$("$rex" -s "$sid" split -b "$A" --split=right --label e2e-nopaste -c "$demo" --shell=none --focus=false --json -- bash -c "$(agent codex "$tmp/b.log" off)" | id_of)
C=$("$rex" -s "$sid" split -b "$B" --split=below --label e2e-blocked -c "$demo" --shell=none --focus=false --json -- bash -c "$(agent claude "$tmp/c.log" on blocked)" | id_of)
# adiff on the demo repo, as you would open it (the shell stays to show what adiff printed)
V=$("$rex" -s "$sid" split -b "$A" --split=below --label adiff -c "$demo" --shell=none --focus=false \
  --json -- bash -c "$(adiff_pane)" | id_of)
"$rex" -s "$sid" block rename "$A" e2e-paste >/dev/null 2>&1
sleep 2
if [ -n "$A" ] && [ -n "$B" ] && [ -n "$C" ] && [ -n "$V" ]; then ok "session $label with three stand-in agents and adiff"; else no "setup" "$S"; fi

echo "agents"
out=$("$adiff" agents --json)
has "a claude stand-in is an agent" "\"block_id\":\"$A\"" "$out"
has "a codex stand-in is an agent" "\"block_id\":\"$B\"" "$out"
has "an agent reporting blocked shows it" "blocked" "$(jq -r --arg b "$C" 'select(.block_id == $b) | .state' <<<"$out")"
lacks "the adiff pane is not an agent" "\"block_id\":\"$V\"" "$out"
first=$(jq -nc --arg lib "$here/lib" --arg self "${REX_BLOCK:-}" --arg wt "$demo" '{lib: $lib, self: $self, worktree: $wt}' |
  "$rex" "do" "$here/lib/rex/agents.lua" --args - | head -3 | jq -r .cwd | sort -u)
has "agents in the reviewed worktree come first" "$demo" "$first"
out=$(ADIFF_SESSIONS="nope:$label" "$adiff" agents --json)
has "ADIFF_SESSIONS keeps the agents of a named session" "\"block_id\":\"$A\"" "$out"
others=$(jq -r .session <<<"$out" | grep -vxF "$label")
if [ -z "$others" ]; then ok "and no agent from another session"; else no "and no agent from another session" "$others"; fi
out=$(ADIFF_SESSIONS=nope "$adiff" agents --json)
if [ -z "$out" ]; then ok "a session that does not exist offers no agents"; else no "a session that does not exist offers no agents" "$out"; fi

echo "send"
review=$'Worktree: '"$demo"$'\n\nhello.py:2\nKeep the old greeting for callers that pass no flag.'
out=$(printf '%s' "$review" | "$adiff" send --to "$A" 2>&1)
has "send reports where it went" "sent to" "$out"
sleep 0.5
log=$(cat "$tmp/a.log" 2>/dev/null)
has "the agent got the review as one bracketed paste" $'\e[200~Worktree: '"$demo" "$log"
has "with every line" "Keep the old greeting" "$log"
if [[ $log == *$'\e[201~' ]]; then ok "and no Enter after it (not submitted)"; else no "and no Enter after it (not submitted)" "$(printf %q "$log")"; fi
out=$(printf '%s' "$review" | "$adiff" send --to "$B" 2>&1)
has "multi-line text to a program without bracketed paste is refused" "bracketed paste off" "$out"
if [ ! -s "$tmp/b.log" ]; then ok "and nothing reached it"; else no "and nothing reached it" "$(cat "$tmp/b.log")"; fi
out=$(printf 'one line' | "$adiff" send --to "$B" 2>&1)
has "a single line still goes" "sent to" "$out"
out=$(printf '%s' "$review" | "$adiff" send --to "$C" 2>&1)
has "an agent waiting at a prompt is refused" "waiting at a prompt" "$out"
out=$(printf '%s' "$review" | "$adiff" send --to "$C" --force 2>&1)
has "--force sends anyway" "sent to" "$out"

echo "scan"
out=$("$adiff" --list)
has "the demo repo is listed: an agent pane sits in it and it has uncommitted changes" "$demo" "$out"
lacks "the repo the adiff pane opened is not marked new" "* repo" "$(grep "$demo" <<<"$out")"
out=$("$adiff" doctor 2>&1)
has "doctor sees Rex" "ok    Rex: running in it" "$out"
has "and the scan of the agent panes" "repos" "$(grep "scan:" <<<"$out")"

echo "a review in the shape tuicr exports"
# the worktree adiff puts on top, then tuicr's export with each comment at its file:line
export_text=$'Worktree: '"$demo"$'\n\nI reviewed your code and have the following comments. Please address them.\n\n## Local tuicr Comments\n\n1. `hello.py:2` - Rename excited to loud'
: >"$tmp/a.log"
out=$(printf '%s' "$export_text" | "$adiff" send --to "$A" 2>&1)
sleep 0.5
# shellcheck disable=SC2016  # backticks are part of tuicr's export
has "it reaches the agent whole" '1. `hello.py:2` - ' "$(cat "$tmp/a.log")"
has "comment included" "Rename excited to loud" "$(cat "$tmp/a.log")"
screen=$("$rex" -s "$sid" capture -b "$V" --trim)
has "tuicr shows the demo diff beside the agents" "excited=False" "$screen"
# (the file list is left out: tuicr hides it in panes under 100 columns, and these are narrow)
lacks "one file at a time (single-file view)" "tests and docs" "$screen"

echo "the review flow"
key() { "$rex" -s "$sid" send-key -b "$V" "$@"; sleep 0.4; }
keys() { "$rex" -s "$sid" send -b "$V" "$1"; sleep 0.4; }
screen_of() { "$rex" -s "$sid" capture -b "$V" --trim; }
comment() {  # comment <text>: on the diff's first line in tuicr, saved
  keys j
  keys c
  keys "$1"
  key enter
}
comment "Rename excited to loud"
has "a comment is added in tuicr" "Rename excited to loud" "$(screen_of)"
keys y
sleep 2
picker=$(screen_of)
has "exporting (y) opens adiff's agent picker" "your review: paste it into an agent" "$picker"
has "listing the stand-ins" "e2e-nopaste" "$picker"
: >"$tmp/a.log"
# the session too: an earlier run's session may still be open with its own e2e-paste
keys "e2e-paste $label"
key enter
sleep 2
has "picking e2e-paste sends the review there" "sent to e2e-paste" "$(screen_of)"
log=$(cat "$tmp/a.log")
has "it arrives as one bracketed paste, headed by the worktree" $'\e[200~Worktree: '"$demo" "$log"
# shellcheck disable=SC2016  # backticks are part of tuicr's export
has "with each comment at its file and line" '`hello.py:' "$log"
has "and its text" "Rename excited to loud" "$log"
if [[ $log == *$'\e[201~' ]]; then ok "and not submitted"; else no "and not submitted" "$(printf %q "$log")"; fi
if [ -z "$(find "$ADIFF_DIR/reviews" -type f 2>/dev/null)" ]; then ok "a sent review leaves no file behind"; else no "a sent review leaves no file behind" "$(find "$ADIFF_DIR/reviews" -type f)"; fi
saved=$(tuicr_here review list --repo "$demo" 2>&1)
if [ "$(jq '[.[].comment_count] | add // 0' <<<"$saved" 2>/dev/null)" = 0 ]; then ok "and tuicr's saved review drops the sent comment, so the next one starts clean"; else no "and tuicr's saved review drops the sent comment, so the next one starts clean" "$saved"; fi
V=$("$rex" -s "$sid" split -b "$A" --split=below --label adiff-2 -c "$demo" --shell=none --focus=false \
  --json -- bash -c "$(adiff_pane)" | id_of)
sleep 2
lacks "a new review does not bring the sent comment back" "Rename excited to loud" "$(screen_of)"
comment "Keep the old greeting"
keys y
sleep 2
key escape
sleep 0.5
# the pane is narrow, so the message wraps: match it with the lines joined
has "esc in the picker keeps the review in a file" "not sent; your review is in $ADIFF_DIR/reviews/" "$(screen_of | tr -d '\n')"
kept=$(find "$ADIFF_DIR/reviews" -type f | head -1)
has "with the comment" "Keep the old greeting" "$(cat "$kept" 2>/dev/null)"
saved=$(tuicr_here review list --repo "$demo" 2>&1)
if [ "$(jq '[.[].comment_count] | add // 0' <<<"$saved" 2>/dev/null)" = 1 ]; then ok "and in tuicr, for the next review"; else no "and in tuicr, for the next review" "$saved"; fi

echo "the Rex action (when init.lua loads it)"
if ! actions=$("$rex" "do" adiff_agents --json 2>&1); then
  echo "  skip  adiff_agents is not loaded: $actions"
else
  has "adiff_agents sees agents in other sessions than its own" "\"block_id\": \"$A\"" "$actions"
  : >"$tmp/a.log"
  out=$("$rex" "do" adiff_send --json --args "$(jq -nc --arg to "$A" --arg t "$export_text" '{to: $to, text: $t}')" 2>&1)
  sleep 0.5
  has "adiff_send pastes into the agent it is given" "Rename excited to loud" "$(cat "$tmp/a.log")"
  has "and reports where it went, without asking the app to switch sessions" "\"sent_to\": \"e2e-paste\"" "$out"
  out=$("$rex" "do" adiff_send --args "$(jq -nc --arg to "$C" '{to: $to, text: "a\nb"}')" 2>&1)
  has "adiff_send refuses an agent waiting at a prompt" "waiting at a prompt" "$out"
  lacks "with a message free of Lua file positions" "adiff_actions.lua:" "$out"
fi

echo
echo "$pass passed, $fail failed  (session $label left open, files in $tmp)"
[ "$fail" = 0 ]
