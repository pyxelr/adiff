#!/bin/bash
# adiff's tests: the hook, the list, the scan for uncommitted changes, the viewers and reviewing in
# tuicr (through a stand-in), all in a throwaway folder with Rex switched off. Run: tests/run.sh
set -u
here=$(cd "$(dirname "$0")/.." && pwd -P)
adiff=$here/bin/adiff
hook=$here/hooks/claude-code.sh

tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
# Rex and tuicr off: diffs come out as text, and the tuicr tests use a stand-in
export ADIFF_DIR=$tmp/data ADIFF_NOISE='/nonexistent/*' ADIFF_REX="" ADIFF_TUICR="" ADIFF_SCAN_TTL=0 XDG_CONFIG_HOME=$tmp/config
unset REX_SERVER REX_BLOCK ADIFF_SCAN_ROOTS ADIFF_GIT_VIEWER ADIFF_SCAN ADIFF_SCAN_DEPTH
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

pass=0 fail=0
ok() { pass=$((pass + 1)); printf '  ok    %s\n' "$1"; }
no() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/        /'; }
has() { if grep -qF -- "$2" <<<"$3"; then ok "$1"; else no "$1" "expected to find: $2"$'\n'"in:"$'\n'"$3"; fi; }
lacks() { if grep -qF -- "$2" <<<"$3"; then no "$1" "did not expect: $2"$'\n'"in:"$'\n'"$3"; else ok "$1"; fi; }

# hook_event <event> <session> <tool> <file> <cwd> [prompt]: run the hook as Claude Code would
hook_event() {
  jq -nc --arg e "$1" --arg s "$2" --arg t "$3" --arg f "$4" --arg c "$5" --arg p "${6:-}" --arg x "${7:-}" \
    '{hook_event_name: $e, session_id: $s, tool_name: $t, tool_input: {file_path: $f, command: $x}, cwd: $c, prompt: $p}' | "$hook"
}

repo() {  # repo <path>: a repo with one committed file, a.txt
  mkdir -p "$1" && git -C "$1" init -q && printf 'one\n' >"$1/a.txt" && git -C "$1" add a.txt &&
    git -C "$1" commit -qm init
}

echo "the command line"
mkdir -p "$tmp/bin" && ln -s "$adiff" "$tmp/bin/adiff"  # as a package manager links it
out=$("$tmp/bin/adiff" --version)
has "--version prints the version" "adiff $(sed -n 's/^version=//p' "$adiff")" "$out"
out=$("$tmp/bin/adiff" --help)
has "--help, run through a symlink, prints the usage" "adiff send      paste text" "$out"
lacks "and stops before the code" "version=" "$out"

echo "notes outside git"
note=$tmp/notes/todo.md
mkdir -p "$tmp/notes" && printf 'first line\n' >"$note"
hook_event UserPromptSubmit s1 "" "" "$tmp" "add a second line"
hook_event PreToolUse s1 Edit "$note" "$tmp"
printf 'first line\nsecond line\n' >"$note"
hook_event PostToolUse s1 Edit "$note" "$tmp"
out=$("$adiff" --list)
has "a recorded note is listed" "/notes/todo.md" "$out"
has "with its edit count" "1 edit" "$out"
out=$("$adiff" 1)
has "its diff shows the added line" "second line" "$out"
out=$("$adiff" 1 -l)
has "the prompt that touched it is listed" "add a second line" "$out"
"$adiff" reset 1 >/dev/null
out=$("$adiff" 1)
has "after a reset the note is unchanged" "unchanged since its baseline" "$out"

echo "repos, recorded by the hook"
repo "$tmp/work/alpha"
printf 'one\ntwo\n' >"$tmp/work/alpha/a.txt"
hook_event PostToolUse s1 Edit "$tmp/work/alpha/a.txt" "$tmp/work/alpha"
hook_event PostToolUse s1 Edit "$tmp/work/alpha/a.txt" "$tmp/work/alpha"
out=$(ADIFF_SCAN=0 "$adiff" --list)
has "an edited repo is listed once, with both edits" "2 edits" "$out"
repo "$tmp/work/beta"
hook_event PostToolUse s1 Bash "" "$tmp/work/beta"
out=$(ADIFF_SCAN=0 "$adiff" --list)
lacks "a clean repo touched by Bash is not listed" "/work/beta" "$out"
sleep 1  # newer than the note recorded above: rows are ordered by whole seconds
printf 'changed by a script\n' >"$tmp/work/beta/a.txt"
hook_event PostToolUse s1 Bash "" "$tmp/work/beta"
out=$(ADIFF_SCAN=0 "$adiff" --list)
has "a repo a Bash command changed is listed" "/work/beta" "$out"
sleep 1  # recorded after beta, so it is the newest: rows are ordered by whole seconds
GIT_COMMITTER_DATE="@$(($(date +%s) - 604800)) +0000" repo "$tmp/work/gamma"  # an older history the agent built on
printf 'one\nlater\n' >"$tmp/work/gamma/a.txt"
hook_event PostToolUse s1 Edit "$tmp/work/gamma/a.txt" "$tmp/work/gamma"
git -C "$tmp/work/gamma" commit -qam "the agent commits its work"
out=$(ADIFF_SCAN=0 "$adiff" --list)
out=$(ADIFF_SCAN=0 ADIFF_COMMITTED_HOURS=0 "$adiff" --list)
lacks "a repo whose recorded edits are all committed is not listed when committed changes are off" "/work/gamma" "$out"
out=$(ADIFF_SCAN=0 "$adiff" --list)
has "a repo whose recorded edits were committed is listed" "/work/gamma" "$out"
has "(as committed)" "committed" "$(grep /work/gamma <<<"$out")"
has "(the others still are)" "/work/beta" "$out"
out=$(ADIFF_SCAN=0 "$adiff" 1 2>&1)
has "adiff opens the commits made since the agent's edit" "committed changes in" "$out"
has "(with what they changed)" "later" "$out"
lacks "(and does not say it has nothing to show)" "no uncommitted changes" "$out"
ed0=$tmp/editor0
printf '#!/bin/sh\nprintf "%%s\\n" "$@"\n' >"$ed0"
chmod +x "$ed0"
out=$(ADIFF_SCAN=0 ADIFF_EDITOR=$ed0 "$adiff" e 1 2>&1)
has "adiff e opens the files the agent committed" "$tmp/work/gamma/a.txt" "$out"
if grep -qx "$tmp/work/gamma" <<<"$out"; then no "(not the whole folder)" "$out"; else ok "(not the whole folder)"; fi
out=$(ADIFF_SCAN=0 ADIFF_EDITOR=$ed0 "$adiff" e -d 1 2>&1)
oldg=$(grep -v -x -e "--diff" -e "$tmp/work/gamma/a.txt" <<<"$out" | head -1)
if [ -f "$oldg" ] && [ "$(cat "$oldg")" = "one" ]; then ok "e -d for committed work diffs against where the agent's commits start"; else no "e -d for committed work diffs against where the agent's commits start" "$oldg: $(cat "$oldg" 2>/dev/null)"; fi
# an edit recorded two days ago is past the default day: not listed
old=$(($(date +%s) - 172800))
awk -F'\t' -v OFS='\t' -v t="$old" '$2 ~ /\/work\/gamma$/ { $4 = t } { print }' "$ADIFF_DIR/registry.tsv" >"$ADIFF_DIR/registry.new" && mv "$ADIFF_DIR/registry.new" "$ADIFF_DIR/registry.tsv"
out=$(ADIFF_SCAN=0 "$adiff" --list)
lacks "committed changes recorded more than a day ago are not listed" "/work/gamma" "$out"
out=$(ADIFF_SCAN=0 ADIFF_COMMITTED_HOURS=72 "$adiff" --list)
has "ADIFF_COMMITTED_HOURS widens that" "/work/gamma" "$out"
GIT_COMMITTER_DATE="@$((old - 7200)) +0000" git -C "$tmp/work/gamma" commit -q --amend --no-edit --date="@$((old - 7200)) +0000" >/dev/null 2>&1
out=$(ADIFF_SCAN=0 ADIFF_COMMITTED_HOURS=72 "$adiff" --list)
lacks "a commit from long before the agent's edit is not the agent's work" "/work/gamma" "$out"
out=$(ADIFF_SCAN=0 "$adiff" 2>&1)
has "adiff opens the change that is left" "a.txt" "$out"

echo "repos a shell command worked in, whatever folder it ran from"
mkdir -p "$tmp/elsewhere"
repo "$tmp/work/delta"
printf 'two\n' >>"$tmp/work/delta/a.txt"
hook_event PostToolUse s2 Bash "" "$tmp/elsewhere" "" "cd $tmp/work/delta && printf 'two\n' >> a.txt"
out=$(ADIFF_SCAN=0 "$adiff" --list)
has "a repo a command edited is recorded though it ran from another folder" "/work/delta" "$out"
GIT_COMMITTER_DATE="@$(($(date +%s) - 604800)) +0000" repo "$tmp/work/epsilon"
printf 'new\n' >"$tmp/work/epsilon/b.txt"
git -C "$tmp/work/epsilon" add b.txt && git -C "$tmp/work/epsilon" commit -qm "a command commits"
hook_event PostToolUse s2 Bash "" "$tmp/elsewhere" "" "git -C $tmp/work/epsilon add b.txt && git -C $tmp/work/epsilon commit -qm x"
out=$(ADIFF_SCAN=0 "$adiff" --list)
has "so is one it committed in" "/work/epsilon" "$out"
GIT_COMMITTER_DATE="@$(($(date +%s) - 604800)) +0000" repo "$tmp/work/zeta"
hook_event PostToolUse s2 Bash "" "$tmp/elsewhere" "" "cat $tmp/work/zeta/a.txt"
out=$(ADIFF_SCAN=0 "$adiff" --list)
lacks "a clean old repo a command only read is not" "/work/zeta" "$out"
GIT_COMMITTER_DATE="@$(($(date +%s) - 604800)) +0000" repo "$tmp/work/eta"
printf 'left over\n' >>"$tmp/work/eta/a.txt"
touch -t 202001010000 "$tmp/work/eta/a.txt"
hook_event PostToolUse s2 Bash "" "$tmp/elsewhere" "" "cat $tmp/work/eta/a.txt"
out=$(ADIFF_SCAN=0 "$adiff" --list)
lacks "nor is a repo whose old changes a command only read" "/work/eta" "$out"
repo "$tmp/work/theta"
printf 'x\n' >>"$tmp/work/theta/a.txt"
hook_event PostToolUse s2 Bash "" "$tmp/elsewhere" "" "echo start
cd $tmp/work/theta
ls"
out=$(ADIFF_SCAN=0 "$adiff" --list)
has "a command of several lines is read whole" "/work/theta" "$out"
hook_event PostToolUse s2 Bash "" "$tmp/elsewhere" "" "ls ~/nowhere /nonexistent/x"
ok "paths that do not exist are ignored"

echo "repos with uncommitted changes, found without a hook"
repo "$tmp/scan/one/dirty"
repo "$tmp/scan/one/clean"
repo "$tmp/scan/.hidden/repo"
repo "$tmp/scan/a/b/c/d/too-deep"
printf 'edited by any agent\n' >>"$tmp/scan/one/dirty/a.txt"
printf 'x\n' >>"$tmp/scan/.hidden/repo/a.txt"
printf 'x\n' >>"$tmp/scan/a/b/c/d/too-deep/a.txt"
out=$(ADIFF_SCAN_ROOTS=$tmp/scan "$adiff" --list)
has "a dirty repo below a scanned folder is listed" "/scan/one/dirty" "$out"
has "as uncommitted, found by the scan" "uncommitted" "$out"
lacks "a clean repo is not" "/scan/one/clean" "$out"
lacks "a repo in a hidden folder is not" "/.hidden/" "$out"
lacks "a repo deeper than ADIFF_SCAN_DEPTH is not" "too-deep" "$out"
out=$(ADIFF_SCAN_ROOTS=$tmp/scan ADIFF_SCAN_DEPTH=5 "$adiff" --list)
has "ADIFF_SCAN_DEPTH reaches deeper" "too-deep" "$out"
out=$(ADIFF_SCAN_ROOTS=$tmp/scan/one/dirty/sub "$adiff" --list)
lacks "a missing folder is skipped" "/scan/one/dirty" "$out"
mkdir -p "$tmp/scan/one/dirty/sub"
out=$(ADIFF_SCAN_ROOTS=$tmp/scan/one/dirty/sub "$adiff" --list)
has "a folder inside a repo scans that repo" "/scan/one/dirty" "$out"
repo "$tmp/scan/one/deleted"
rm "$tmp/scan/one/deleted/a.txt"
out=$(ADIFF_SCAN_ROOTS=$tmp/scan "$adiff" --list)
has "a repo whose only change is a deletion is listed" "/scan/one/deleted" "$out"
out=$(ADIFF_SCAN_ROOTS=$tmp/work "$adiff" --list)
n=$(grep -c "/work/alpha" <<<"$out")
if [ "$n" = 1 ]; then ok "a repo both recorded and scanned is one row"; else no "a repo both recorded and scanned is one row" "$out"; fi
has "keeping the hook's edit count" "2 edits" "$out"
out=$(ADIFF_SCAN_ROOTS=$tmp/scan "$adiff" rm 1 2>&1)
has "rm on a scanned repo explains why it stays" "uncommitted changes" "$out"

echo "showing a repo"
view=$tmp/viewer
# shellcheck disable=SC2016  # $1 belongs to the stub viewer, not to this script
printf '#!/bin/sh\necho "VIEW $1"\n' >"$view" && chmod +x "$view"
out=$(ADIFF_GIT_VIEWER=$view "$adiff" "$tmp/work/alpha")
has "ADIFF_GIT_VIEWER gets the repo" "VIEW $tmp/work/alpha" "$out"
bin=$tmp/bin && mkdir -p "$bin"
for t in git jq awk sed sort grep head tail cut tr shasum stat date dirname basename mktemp cat ls find xargs diff less mkdir rm mv touch cp wc column readlink; do
  p=$(command -v "$t") && ln -sf "$p" "$bin/$t"
done
printf 'new file\n' >"$tmp/work/alpha/new.txt"
out=$(PATH=$bin "$adiff" "$tmp/work/alpha")
has "without a viewer, git diff shows the edit" "+two" "$out"
has "and new untracked files" "+new file" "$out"
mkdir -p "$tmp/work/alpha/runs/run-1" && printf 'log\n' >"$tmp/work/alpha/runs/run-1/out.log" && ln -s run-1 "$tmp/work/alpha/runs/latest"
out=$(PATH=$bin "$adiff" "$tmp/work/alpha" 2>&1)
lacks "a new symlink to a folder is shown without an error" "Could not access" "$out"
has "as a link to that folder" "+run-1" "$out"
has "(the folder's files are still shown)" "+log" "$out"
out=$(PATH=$bin "$adiff" "$tmp/scan/one/clean")
has "a clean repo says so" "no uncommitted changes" "$out"

echo "agents and send outside Rex"
out=$("$adiff" agents 2>&1)
has "agents explains that it needs Rex" "not in a Rex terminal" "$out"
out=$(echo hi | "$adiff" send 2>&1)
has "send explains that it needs Rex" "not in a Rex terminal" "$out"

echo "reviewing in tuicr"
# a stand-in tuicr: records where it ran, its arguments and the diff it was given on stdin, names
# its session on stderr as tuicr does, and prints $STUB_REVIEW (the export) to stdout
stub=$tmp/tuicr
# shellcheck disable=SC2016  # the stand-in expands these
printf '#!/bin/sh
if [ "$1" = review ]; then printf "%%s\n" "$@" >"%s/tui.clear"; exit 0; fi
{ pwd; printf "%%s\n" "$@"; } >"%s/tui.args"
for a; do [ "$a" = --stdin ] && cat >"%s/tui.stdin"; done
echo "tuicr-session: stub@main/worktree/abc" >&2
[ -n "${STUB_WARN:-}" ] && echo "$STUB_WARN" >&2
echo "tuicr-summary: reviewed 0/1 files, 1 comment added" >&2
[ -n "$STUB_REVIEW" ] && printf "%%s\n" "$STUB_REVIEW"
exit 0
' "$tmp" "$tmp" "$tmp" >"$stub"
chmod +x "$stub"
review=$'## Local tuicr Comments\n\n1. `a.txt:2` - Keep the old wording'
out=$(ADIFF_TUICR=$stub STUB_REVIEW=$review "$adiff" "$tmp/work/alpha" 2>&1)
args=$(cat "$tmp/tui.args")
if [ "$(head -1 <<<"$args")" = "$tmp/work/alpha" ]; then ok "tuicr runs in the repo"; else no "tuicr runs in the repo" "$args"; fi
if grep -qx -- -w <<<"$args"; then ok "on its uncommitted changes (-w)"; else no "on its uncommitted changes (-w)" "$args"; fi
if grep -qx -- --stdout <<<"$args"; then ok "exporting to adiff, not the clipboard"; else no "exporting to adiff, not the clipboard" "$args"; fi
has "outside Rex, the review is kept in a file" "your review is in $ADIFF_DIR/reviews/" "$out"

# the tuicr that ships with adiff (a brew install builds one into <install>/tuicr/bin) is used when
# ADIFF_TUICR is not set, ahead of any tuicr on PATH; ADIFF_TUICR still wins
inst=$tmp/inst
mkdir -p "$inst/bin" "$inst/tuicr/bin" "$tmp/pathbin"
cp "$adiff" "$inst/bin/adiff" && ln -s "$here/lib" "$inst/lib"
printf '#!/bin/sh\necho bundled >"%s/which"\n' "$tmp" >"$inst/tuicr/bin/tuicr"
printf '#!/bin/sh\necho onpath >"%s/which"\n' "$tmp" >"$tmp/pathbin/tuicr"
chmod +x "$inst/tuicr/bin/tuicr" "$tmp/pathbin/tuicr"
rm -f "$tmp/which"
(unset ADIFF_TUICR; PATH="$tmp/pathbin:$PATH" "$inst/bin/adiff" "$tmp/work/alpha" >/dev/null 2>&1)
has "the tuicr that ships with adiff is used by default" "bundled" "$(cat "$tmp/which" 2>/dev/null)"
rm -f "$tmp/which"
(unset ADIFF_TUICR; PATH="$tmp/pathbin:$PATH" "$adiff" "$tmp/work/alpha" >/dev/null 2>&1)
has "without one, the tuicr on PATH is" "onpath" "$(cat "$tmp/which" 2>/dev/null)"
rm -f "$tmp/which"
(ADIFF_TUICR=$tmp/pathbin/tuicr "$inst/bin/adiff" "$tmp/work/alpha" >/dev/null 2>&1)
has "ADIFF_TUICR beats the one that ships with adiff" "onpath" "$(cat "$tmp/which" 2>/dev/null)"
if grep -q 'tuicr-session\|tuicr-summary' <<<"$out"; then no "tuicr's session lines stay out of sight" "$out"; else ok "tuicr's session lines stay out of sight"; fi
saved=$(sed -n 's/.*your review is in \(.*\) (from a Rex.*/\1/p' <<<"$out")
if [ "$(cat "$saved" 2>/dev/null)" = "Worktree: $tmp/work/alpha"$'\n\n'"$review" ]; then ok "headed by the worktree, so the agent knows which repo"; else no "headed by the worktree, so the agent knows which repo" "$(cat "$saved" 2>&1)"; fi
if [ ! -e "$tmp/tui.clear" ]; then ok "a review not sent keeps its comments in tuicr"; else no "a review not sent keeps its comments in tuicr" "$(cat "$tmp/tui.clear")"; fi
if find "$ADIFF_DIR/reviews" -name '*.err' | grep -q .; then no "no stderr file is left behind"; else ok "no stderr file is left behind"; fi
n=$(find "$ADIFF_DIR/reviews" -type f | wc -l | tr -d ' ')
out=$(ADIFF_TUICR=$stub STUB_REVIEW="" "$adiff" "$tmp/work/alpha" 2>&1)
if [ -z "$out" ] && [ "$(find "$ADIFF_DIR/reviews" -type f | wc -l | tr -d ' ')" = "$n" ]; then ok "quitting without exporting keeps nothing and says nothing"; else no "quitting without exporting keeps nothing and says nothing" "$out"; fi
out=$(ADIFF_TUICR=$stub STUB_REVIEW="" STUB_WARN="Error: something broke" "$adiff" "$tmp/work/alpha" 2>&1)
has "tuicr's own errors still show" "Error: something broke" "$out"
rm -f "$tmp/tui.args"
out=$(ADIFF_TUICR=$stub "$adiff" "$tmp/scan/one/clean")
has "a clean repo says so" "no uncommitted changes" "$out"
if [ ! -e "$tmp/tui.args" ]; then ok "without opening tuicr"; else no "without opening tuicr"; fi
out=$(ADIFF_TUICR=$stub ADIFF_GIT_VIEWER=$view "$adiff" "$tmp/work/alpha")
has "ADIFF_GIT_VIEWER still wins over tuicr" "VIEW $tmp/work/alpha" "$out"
printf 'first line\nsecond line\nthird line\n' >"$note"
out=$(ADIFF_TUICR=$stub STUB_REVIEW=$'1. `todo.md:3` - Drop this' "$adiff" "$note" 2>&1)
args=$(cat "$tmp/tui.args")
if [ "$(head -1 <<<"$args")" = "$(dirname "$note")" ]; then ok "a note opens in its own folder"; else no "a note opens in its own folder" "$args"; fi
has "with its diff on stdin" "--stdin" "$args"
diff_in=$(cat "$tmp/tui.stdin")
has "headed the git way, under its own name" "diff --git a/todo.md b/todo.md" "$diff_in"
if grep -qx '+third line' <<<"$diff_in" && ! grep -q '^-' <<<"$(tail -n +4 <<<"$diff_in")"; then ok "between its baseline and now"; else no "between its baseline and now" "$diff_in"; fi
saved=$(sed -n 's/.*your review is in \(.*\) (from a Rex.*/\1/p' <<<"$out")
has "its review is headed by the file" "File: $note" "$(cat "$saved" 2>&1)"
hook_event PreToolUse s1 Write "$tmp/notes/fresh.md" "$tmp"
printf 'brand new\n' >"$tmp/notes/fresh.md"
hook_event PostToolUse s1 Write "$tmp/notes/fresh.md" "$tmp"
ADIFF_TUICR=$stub STUB_REVIEW="" "$adiff" "$tmp/notes/fresh.md" >/dev/null
diff_in=$(cat "$tmp/tui.stdin")
if grep -qx 'new file mode 100644' <<<"$diff_in" && grep -qx '+brand new' <<<"$diff_in"; then ok "a new note shows as an added file"; else no "a new note shows as an added file" "$diff_in"; fi

echo "the stock tuicr"
out=$(unset ADIFF_TUICR; PATH="$tmp/pathbin:$PATH" "$adiff" "$tmp/work/alpha" 2>&1)
has "a review in the stock tuicr says what it lacks" "stock tuicr" "$out"
out=$(unset ADIFF_TUICR; PATH="$tmp/pathbin:$PATH" "$inst/bin/adiff" "$tmp/work/alpha" 2>&1)
lacks "the tuicr that ships with adiff does not" "stock tuicr" "$out"
out=$(ADIFF_TUICR=$tmp/pathbin/tuicr "$adiff" "$tmp/work/alpha" 2>&1)
lacks "nor one chosen with ADIFF_TUICR" "stock tuicr" "$out"

echo "the commit list"
rm -f "$tmp/tui.args"
ADIFF_TUICR=$stub STUB_REVIEW="" "$adiff" -c "$tmp/work/alpha" >/dev/null 2>&1
args=$(cat "$tmp/tui.args" 2>/dev/null)
if [ "$(head -1 <<<"$args")" = "$tmp/work/alpha" ]; then ok "-c opens tuicr in the repo"; else no "-c opens tuicr in the repo" "$args"; fi
if grep -qx -- -w <<<"$args"; then no "without -w, so tuicr offers the commits" "$args"; else ok "without -w, so tuicr offers the commits"; fi
rm -f "$tmp/tui.args"
n=$("$adiff" --list | grep -n /work/alpha | head -1 | cut -d: -f1)
ADIFF_TUICR=$stub STUB_REVIEW="" "$adiff" -c "$n" >/dev/null 2>&1
if [ -e "$tmp/tui.args" ]; then ok "-c <n> opens the n-th change of the list"; else no "-c <n> opens the n-th change of the list"; fi
out=$("$adiff" -c "$tmp/notes/fresh.md" 2>&1)
has "a file is not a repo" "not in a git repo" "$out"
out=$(PATH=$bin "$adiff" -c "$tmp/work/alpha")
has "without tuicr, the log of the repo" "init" "$out"

echo "what is new since you looked"
rm -f "$ADIFF_DIR/seen.tsv"
out=$("$adiff" --list)
has "a change you have not opened is marked" "* repo" "$(grep /work/alpha <<<"$out")"
ADIFF_TUICR=$stub STUB_REVIEW="" "$adiff" "$tmp/work/alpha" >/dev/null 2>&1
out=$("$adiff" --list)
lacks "an opened one is not" "* repo" "$(grep /work/alpha <<<"$out")"
sleep 1
hook_event PostToolUse s1 Edit "$tmp/work/alpha/a.txt" "$tmp/work/alpha"
out=$("$adiff" --list)
has "until the agent changes it again" "* repo" "$(grep /work/alpha <<<"$out")"

echo "marking changes as seen"
out=$("$adiff" --list)
has "alpha is new again" "* repo" "$(grep /work/alpha <<<"$out")"
if "$adiff" seen </dev/null >/dev/null 2>&1; then no "seen without a terminal is refused" ""; else ok "seen without a terminal is refused"; fi
out=$("$adiff" --list)
has "and marks nothing" "* repo" "$(grep /work/alpha <<<"$out")"
num=$(grep /work/alpha <<<"$out" | awk '{print $1}')
"$adiff" seen "$num" >/dev/null
out=$("$adiff" --list)
lacks "seen <n> clears that row" "* repo" "$(grep /work/alpha <<<"$out")"
sleep 1
hook_event PostToolUse s1 Edit "$tmp/work/alpha/a.txt" "$tmp/work/alpha"
out=$("$adiff" --list)
has "it comes back when the agent edits again" "* repo" "$(grep /work/alpha <<<"$out")"
"$adiff" seen --list 1 >/dev/null
out=$("$adiff" --list)
lacks "seen --list <n> works too" "*" "$(sed -n 1p <<<"$out" | cut -c1-12)"
if "$adiff" seen 99 >/dev/null 2>&1; then no "a number that is not listed is refused" ""; else ok "a number that is not listed is refused"; fi
"$adiff" seen -y >/dev/null
out=$("$adiff" --list)
if grep -q '^ *[0-9]*  \*' <<<"$out"; then no "seen -y clears every mark" "$out"; else ok "seen -y clears every mark"; fi

echo "clearing saved comments"
cstub=$tmp/tuicr-clear
cat >"$cstub" <<'STUB'
#!/bin/sh
if [ "$1 $2" = "review list" ]; then printf '[{"slug":"s1"},{"slug":"s2"}]\n'; exit 0; fi
if [ "$1 $2" = "review clearc" ]; then printf '%s %s\n' "$(pwd)" "$4" >>"$CLEAR_LOG"; exit 0; fi
exit 0
STUB
chmod +x "$cstub"
export CLEAR_LOG=$tmp/clear.log
: >"$CLEAR_LOG"
if ADIFF_TUICR=$cstub "$adiff" clear all </dev/null >/dev/null 2>&1; then no "clear all without a terminal is refused" ""; else ok "clear all without a terminal is refused"; fi
if [ ! -s "$CLEAR_LOG" ]; then ok "and clears nothing"; else no "and clears nothing" "$(cat "$CLEAR_LOG")"; fi
out=$(ADIFF_TUICR=$cstub "$adiff" clear all -y 2>&1)
has "clear all -y clears the sessions of a repo" "s1" "$(cat "$CLEAR_LOG")"
has "every session of it" "s2" "$(cat "$CLEAR_LOG")"
has "in that repo" "$tmp/work/alpha" "$(cat "$CLEAR_LOG")"
: >"$CLEAR_LOG"
num=$("$adiff" --list | grep /work/alpha | awk '{print $1}')
ADIFF_TUICR=$cstub "$adiff" clear "$num" >/dev/null 2>&1
has "clear <n> clears one repo" "$tmp/work/alpha" "$(cat "$CLEAR_LOG")"
if ADIFF_TUICR=$cstub "$adiff" clear 99 >/dev/null 2>&1; then no "a number that is not listed is refused" ""; else ok "a number that is not listed is refused"; fi

echo "opening a change in an editor"
ed=$tmp/editor
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s/editor.args"\n' "$tmp" >"$ed"
chmod +x "$ed"
num=$("$adiff" --list | grep /work/alpha | awk '{print $1}')
dirty=$(git -C "$tmp/work/alpha" status --porcelain | head -1 | cut -c4-)
rm -f "$tmp/editor.args"
ADIFF_EDITOR=$ed "$adiff" e "$num" >/dev/null 2>&1
has "e <n> opens the changed files of that repo" "$tmp/work/alpha/$dirty" "$(cat "$tmp/editor.args" 2>/dev/null)"
rm -f "$tmp/editor.args"
ADIFF_EDITOR=$ed "$adiff" edit "$num" >/dev/null 2>&1
has "edit is the long form" "$tmp/work/alpha/$dirty" "$(cat "$tmp/editor.args" 2>/dev/null)"
rm -f "$tmp/editor.args"
ADIFF_EDITOR="$ed --wait" "$adiff" e "$num" >/dev/null 2>&1
has "the editor command may carry options" "--wait" "$(cat "$tmp/editor.args" 2>/dev/null)"
rm -f "$tmp/editor.args"
ADIFF_EDITOR=$ed "$adiff" e >/dev/null 2>&1
if [ -s "$tmp/editor.args" ]; then ok "e with no number opens the most recent change"; else no "e with no number opens the most recent change" ""; fi
rm -f "$tmp/editor.args"
ADIFF_EDITOR=$ed "$adiff" e -r "$num" >/dev/null 2>&1
if [ "$(cat "$tmp/editor.args" 2>/dev/null)" = "$tmp/work/alpha" ]; then ok "e -r <n> opens the whole repo"; else no "e -r <n> opens the whole repo" "$(cat "$tmp/editor.args" 2>/dev/null)"; fi
rm -f "$tmp/editor.args"
ADIFF_EDITOR=$ed "$adiff" e "$num" --repo >/dev/null 2>&1
if [ "$(cat "$tmp/editor.args" 2>/dev/null)" = "$tmp/work/alpha" ]; then ok "--repo works after the number too"; else no "--repo works after the number too" "$(cat "$tmp/editor.args" 2>/dev/null)"; fi
rm -f "$tmp/editor.args"
ADIFF_EDITOR=$ed "$adiff" e -r >/dev/null 2>&1
if [ -s "$tmp/editor.args" ]; then ok "e -r alone opens the whole repo of the most recent change"; else no "e -r alone opens the whole repo of the most recent change" ""; fi
rm -f "$tmp/editor.args"
ADIFF_EDITOR=$ed "$adiff" e -d "$num" >/dev/null 2>&1
dargs=$(cat "$tmp/editor.args" 2>/dev/null)
has "e -d hands the editor pairs to diff" "--diff" "$dargs"
has "(the changed file is the new side)" "$tmp/work/alpha/$dirty" "$dargs"
oldf=$(grep -v -x -e "--diff" -e "$tmp/work/alpha/$dirty" <<<"$dargs" | head -1)
if [ -f "$oldf" ] && [ "$(cat "$oldf")" = "$(git -C "$tmp/work/alpha" show "HEAD:$dirty")" ]; then ok "(and the old side is what git has at HEAD)"; else no "(and the old side is what git has at HEAD)" "$oldf"; fi
notenum=$("$adiff" --list | grep todo.md | awk '{print $1}')
rm -f "$tmp/editor.args"
if [ -n "$notenum" ]; then
  ADIFF_EDITOR=$ed "$adiff" e -d "$notenum" >/dev/null 2>&1
  nargs=$(cat "$tmp/editor.args" 2>/dev/null)
  has "e -d on a note diffs it against its baseline" "--diff" "$nargs"
  has "(the note itself is the new side)" "todo.md" "$nargs"
else
  no "e -d on a note diffs it against its baseline" "no todo.md row in the list"
fi
# VS Code's --diff takes one pair, so it is run once per file
mkdir -p "$tmp/codebin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s/code.calls"\n' "$tmp" >"$tmp/codebin/code"
chmod +x "$tmp/codebin/code"
two=$tmp/work/two
repo "$two"
echo b >"$two/b.txt" && git -C "$two" add b.txt && git -C "$two" commit -qm "b"
echo changed >>"$two/a.txt"; echo changed >>"$two/b.txt"
rm -f "$tmp/code.calls"
ADIFF_EDITOR="$tmp/codebin/code" "$adiff" e -d "$two" >/dev/null 2>&1
if [ "$(wc -l <"$tmp/code.calls" 2>/dev/null | tr -d ' ')" = 2 ]; then ok "a VS Code style editor is run once per file with --diff"; else no "a VS Code style editor is run once per file with --diff" "$(cat "$tmp/code.calls" 2>/dev/null)"; fi
if grep -qv '^--diff [^ ]* [^ ]*$' "$tmp/code.calls" 2>/dev/null; then no "(each call is one pair)" "$(cat "$tmp/code.calls")"; else ok "(each call is one pair)"; fi
# with ADIFF_EDITOR unset, adiff takes the first editor of ADIFF_EDITORS (default: zed code cursor) it finds
rm -f "$tmp/editor.args" "$tmp/code.calls"
(unset ADIFF_EDITOR; ADIFF_EDITORS="/nonexistent/zed $ed $tmp/codebin/code" "$adiff" e "$num" >/dev/null 2>&1)
if [ -s "$tmp/editor.args" ] && [ ! -e "$tmp/code.calls" ]; then ok "the first editor that exists is used"; else no "the first editor that exists is used" "$(cat "$tmp/editor.args" 2>/dev/null)"; fi
rm -f "$tmp/editor.args" "$tmp/code.calls"
(unset ADIFF_EDITOR; ADIFF_EDITORS="$tmp/codebin/code $ed" "$adiff" e "$num" >/dev/null 2>&1)
if [ -s "$tmp/code.calls" ] && [ ! -e "$tmp/editor.args" ]; then ok "and the order decides when several exist"; else no "and the order decides when several exist" ""; fi
out=$(unset ADIFF_EDITOR; ADIFF_EDITORS="/nonexistent/a /nonexistent/b" "$adiff" e "$num" 2>&1); rc=$?
if [ "$rc" != 0 ]; then ok "none found is refused"; else no "none found is refused" "$out"; fi
has "(saying what to set)" "ADIFF_EDITOR" "$out"
if ADIFF_EDITOR=$ed "$adiff" e 99 >/dev/null 2>&1; then no "a number that is not listed is refused" ""; else ok "a number that is not listed is refused"; fi
if ADIFF_EDITOR=/nonexistent/editor "$adiff" e "$num" >/dev/null 2>&1; then no "a missing editor is refused" ""; else ok "a missing editor is refused"; fi
many=$tmp/work/many
git init -q "$many" && for i in $(seq 1 40); do echo x >"$many/f$i.txt"; done
rm -f "$tmp/editor.args"
ADIFF_EDITOR=$ed "$adiff" e "$many" >/dev/null 2>&1
has "a path works too" "$many" "$(cat "$tmp/editor.args" 2>/dev/null)"
if [ "$(wc -l <"$tmp/editor.args" | tr -d ' ')" = 1 ]; then ok "more than 30 files opens the folder instead"; else no "more than 30 files opens the folder instead" "$(wc -l <"$tmp/editor.args")"; fi

echo "the list as JSON"
out=$("$adiff" --list --json)
nrows=$("$adiff" --list | grep -c .)
if [ "$(printf '%s\n' "$out" | jq -c . | grep -c .)" = "$nrows" ] && [ "$nrows" -gt 0 ]; then ok "--json prints one JSON object per listed change"; else no "--json prints one JSON object per listed change" "$out"; fi
has "(with the path)" "\"path\":\"$tmp/work/" "$(printf '%s\n' "$out" | jq -c .)"
if printf '%s\n' "$out" | jq -e -s 'all(.[]; (.n|type=="number") and (.new|type=="boolean") and (.time|type=="number") and (.kind=="repo" or .kind=="note"))' >/dev/null; then ok "(typed fields: n, new, time, kind)"; else no "(typed fields: n, new, time, kind)" "$out"; fi
if [ "$(printf '%s\n' "$out" | jq -r -s '.[0].n')" = 1 ]; then ok "(numbered as in --list)"; else no "(numbered as in --list)" "$out"; fi
"$adiff" --list --json >/dev/null && "$adiff" seen -y >/dev/null
if [ "$("$adiff" --list --json | jq -r -s 'map(select(.new)) | length')" = 0 ]; then ok "(new is false once seen)"; else no "(new is false once seen)" ""; fi
if "$adiff" --list --bogus >/dev/null 2>&1; then no "an unknown option after --list is refused" ""; else ok "an unknown option after --list is refused"; fi

echo "doctor"
export CLAUDE_CONFIG_DIR=$tmp/claude
mkdir -p "$CLAUDE_CONFIG_DIR"
out=$(ADIFF_TUICR=$stub "$adiff" doctor 2>&1); rc=$?
has "doctor names the version and where adiff is" "adiff $(sed -n 's/^version=//p' "$adiff")" "$out"
has "no hook registered is called out" "hook" "$(grep -i 'warn' <<<"$out")"
if [ "$rc" = 0 ]; then ok "warnings alone do not fail it"; else no "warnings alone do not fail it" "$out"; fi
jq -n --arg h "$hook" '{hooks: {
  UserPromptSubmit: [{hooks: [{type: "command", command: $h}]}],
  PreToolUse: [{matcher: "Edit|Write|MultiEdit", hooks: [{type: "command", command: $h}]}],
  PostToolUse: [{matcher: "Edit|Write|MultiEdit|Bash", hooks: [{type: "command", command: $h}]}]}}' >"$CLAUDE_CONFIG_DIR/settings.json"
out=$(ADIFF_TUICR=$stub "$adiff" doctor 2>&1)
has "a registered hook is ok" "ok    Claude Code hook" "$out"
jq -n '{hooks: {PostToolUse: [{hooks: [{type: "command", command: "/elsewhere/adiff/hooks/claude-code.sh"}]}]}}' >"$CLAUDE_CONFIG_DIR/settings.json"
out=$(ADIFF_TUICR=$stub "$adiff" doctor 2>&1)
has "a hook that is missing events is called out" "UserPromptSubmit" "$(grep -i warn <<<"$out")"
has "and one that points somewhere else" "/elsewhere/adiff/hooks/claude-code.sh" "$out"
out=$(unset ADIFF_TUICR; PATH="$tmp/pathbin:$PATH" "$adiff" doctor 2>&1)
has "doctor says when tuicr is the stock one" "stock tuicr" "$(grep -i warn <<<"$out")"
out=$(unset ADIFF_TUICR; PATH="$tmp/pathbin:$PATH" "$inst/bin/adiff" doctor 2>&1)
has "and when it is the one that ships with adiff" "ok    tuicr" "$out"
out=$(PATH=$bin "$adiff" doctor 2>&1); rc=$?
has "a missing tool fails it" "FAIL  fzf" "$out"
if [ "$rc" != 0 ]; then ok "with a non-zero exit"; else no "with a non-zero exit" "$out"; fi
unset CLAUDE_CONFIG_DIR

echo
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
