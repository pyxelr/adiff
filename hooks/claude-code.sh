#!/bin/bash
# The Claude Code hook behind `adiff` (bin/adiff). Best effort and silent: it must never block or
# slow an edit.
#   UserPromptSubmit: number the prompt (turns.tsv: number, time, first 60 characters)
#   PreToolUse:       for a file outside any git repo, keep a baseline copy from before its first
#                     edit in the session, plus one copy per prompt that touches it (last 10)
#   PostToolUse:      record the edit in a small registry, one row per repo or file
# Noise (settings, scratch files) is skipped for non-git files: built-in list below plus one glob
# per line in ~/.config/adiff/ignore (matched against the path as given and with symlinks resolved).

dir=${ADIFF_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/adiff}
noise=${ADIFF_NOISE:-"$HOME/.claude/*:$HOME/.config/*:$HOME/.cache/*:$HOME/Library/*:/tmp/*:/private/tmp/*:/private/var/*"}
max_bytes=1048576
max_rows=200
max_age_days=30
keep_versions=10

json=$(cat)
# one jq for every field; the Bash command goes last, as it may hold newlines, and a NUL ends the record
IFS=$'\x1f' read -r -d '' ev sid f prompt tool cwd cmd < <(jq -j '[.hook_event_name, .session_id, .tool_input.file_path, ((.prompt // "") | gsub("[\\n\\r\\t\\x1f]"; " ") | .[0:60]), .tool_name, .cwd, .tool_input.command] | map(. // "") | join("\u001f") + "\u0000"' 2>/dev/null <<<"$json")

# record <git|file> <target>: bump the registry row of a repo or file (one row each)
record() {
  local reg=$dir/registry.tsv lock=$dir/.lock now tmp
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    mkdir "$lock" 2>/dev/null && break
    sleep 0.1
  done
  trap 'rmdir "$lock" 2>/dev/null' EXIT
  touch "$reg"
  now=$(date +%s)
  tmp=$(mktemp "$dir/reg.XXXXXX") || return 0
  awk -F'\t' -v OFS='\t' -v k="$1" -v t="$2" -v now="$now" -v sid="$sid" -v cut="$((now - max_age_days * 86400))" '
    $1 == k && $2 == t { print k, t, $3 + 1, now, sid; found = 1; next }
    $4 >= cut { print }
    END { if (!found) print k, t, 1, now, sid }
  ' "$reg" | sort -t$'\t' -k4,4nr | head -n "$max_rows" >"$tmp" && mv "$tmp" "$reg"
  rm -f "$tmp" 2>/dev/null
  # let go now: a Bash call can record several repos, and each one would wait for the last
  rmdir "$lock" 2>/dev/null
}

# Edits made through Bash (scripts, sed, python, git) carry no file_path. After a Bash call, look at
# the git repo it ran in and at the repos its command names by path (cd, git -C, ~/..., /...), and
# record each one the command changed or committed in: its working tree changed a moment ago, or
# its newest commit is that fresh. A repo it ran in is also recorded when its working tree differs
# from the last time we looked (a long command), or is already dirty at its first sighting (we
# cannot tell who dirtied it). Merely naming a repo does not record it.
if [ "$ev" = PostToolUse ] && [ "$tool" = Bash ] && [ -z "$f" ]; then
  recent=120
  here=$(cd "$(dirname "$0")/../lib" 2>/dev/null && pwd -P)
  # shellcheck source=/dev/null
  [ -r "$here/scan-repo.sh" ] && . "$here/scan-repo.sh"
  now=$(date +%s)
  roots="" n=0
  # candidates: the folder it ran in (own=1), then the repos of the paths in the command, at most 6
  while IFS=$'\t' read -r own cand; do
    [ -n "$cand" ] || continue
    [ -d "$cand" ] || cand=$(dirname "$cand")
    top=$(git -C "$cand" rev-parse --show-toplevel 2>/dev/null) || continue
    case $'\n'$roots$'\n' in *$'\n'"$own"$'\t'"$top"$'\n'*) continue ;; esac
    roots+=${roots:+$'\n'}$own$'\t'$top
    n=$((n + 1))
    [ "$n" -ge 7 ] && break
  done < <({
    [ -n "$cwd" ] && printf '1\t%s\n' "$cwd"
    printf '%s\n' "$cmd" | grep -oE "(~|\\\$HOME|/)[^[:space:]\"'\`;|&()<>]*" | head -20 | while IFS= read -r p; do
      p=${p/#\~/$HOME}
      p=${p/#\$HOME/$HOME}
      [ -e "$p" ] && printf '0\t%s\n' "$p"
    done
  })
  [ -n "$roots" ] || exit 0
  mkdir -p "$dir/bash-state" 2>/dev/null || exit 0
  while IFS=$'\t' read -r own root; do
    porcelain=$(git -C "$root" status --porcelain=v1 2>/dev/null)
    # cksum, not shasum: shasum is a perl script, and this runs after every Bash call
    state=$(printf %s "$root" | cksum)
    state=$dir/bash-state/${state%% *}
    old=$(cat "$state" 2>/dev/null)
    sig=""
    # the signature is only worth its git diff for the folder the command ran in, or a repo we have seen
    if [ "$own" = 1 ] || [ -n "$old" ]; then
      sig=$({ printf '%s\n' "$porcelain"; git -C "$root" diff HEAD --no-ext-diff --no-color 2>/dev/null; } | cksum)
      sig=${sig%% *}
      printf %s "$sig" >"$state"
    fi
    newest=""
    if command -v scan_repo >/dev/null && [ -n "$porcelain" ]; then
      newest=$(scan_repo "$root")
      newest=${newest%%$'\t'*}
    fi
    committed=$(git -C "$root" log -1 --format=%ct 2>/dev/null)
    if [ -n "$newest" ] && [ $((now - newest)) -le "$recent" ]; then record git "$root"
    elif [ -n "$committed" ] && [ $((now - committed)) -le "$recent" ]; then record git "$root"
    elif [ -n "$porcelain" ] && [ -n "$sig" ] && [ "$sig" != "$old" ]; then record git "$root"
    fi
  done <<<"$roots"
  exit 0
fi

if [ "$ev" = UserPromptSubmit ]; then
  [ -n "$sid" ] || exit 0
  mkdir -p "$dir/snapshots/$sid" 2>/dev/null || exit 0
  t=$dir/snapshots/$sid/turns.tsv
  if [ -f "$t" ]; then n=$(($(wc -l <"$t") + 1)); else n=1; fi
  printf '%s\t%s\t%s\n' "$n" "$(date +%s)" "$prompt" >>"$t"
  exit 0
fi

[ -n "$f" ] || exit 0

f0=$f
d=$(cd "$(dirname "$f")" 2>/dev/null && pwd -P) || exit 0
f=$d/$(basename "$f")

root=$(git -C "$d" rev-parse --show-toplevel 2>/dev/null)
if [ -n "$root" ]; then
  kind=git
  target=$root
else
  kind="file"
  target=$f
  IFS=: read -ra pats <<<"$noise"
  [ -r "${XDG_CONFIG_HOME:-$HOME/.config}/adiff/ignore" ] && while IFS= read -r p; do
    [ -n "$p" ] && pats+=("${p/#\~/$HOME}")
  done <"${XDG_CONFIG_HOME:-$HOME/.config}/adiff/ignore"
  for p in "${pats[@]}"; do
    # the glob match is intended
    # shellcheck disable=SC2053
    [[ $f == $p || $f0 == $p ]] && exit 0
  done
fi

mkdir -p "$dir/snapshots" 2>/dev/null || exit 0

if [ "$ev" = PreToolUse ]; then
  [ "$kind" = file ] || exit 0
  sd=$dir/snapshots/$sid
  s=$sd/$(printf %s "$f" | shasum | cut -c1-16)
  if [ ! -e "$s/path" ]; then
    if [ -e "$f" ]; then
      [ "$(wc -c <"$f")" -le "$max_bytes" ] || exit 0
      if [ -s "$f" ] && ! grep -Iq . "$f" 2>/dev/null; then exit 0; fi
      mkdir -p "$s" && cp -p "$f" "$s/content" || exit 0
    else
      mkdir -p "$s" && : >"$s/new" || exit 0
    fi
    printf %s "$f" >"$s/path"
  fi
  [ -e "$s/path" ] || exit 0

  # one copy per prompt, taken the first time that prompt touches the file
  turn=0
  [ -f "$sd/turns.tsv" ] && turn=$(wc -l <"$sd/turns.tsv")
  v=$(printf 't%04d' "$turn")
  if [ ! -e "$s/$v" ] && [ ! -e "$s/$v.new" ]; then
    if [ -e "$f" ]; then cp "$f" "$s/$v" 2>/dev/null; else : >"$s/$v.new"; fi
    for x in "$s"/t[0-9]*; do [ -e "$x" ] && echo "${x##*/}"; done | sort |
      awk -v keep="$keep_versions" '{ a[NR] = $0 } END { for (i = 1; i <= NR - keep; i++) print a[i] }' |
      while IFS= read -r old; do rm -f "$s/$old"; done
  fi

  # drop sessions with no activity for 7 days (a copy, a prompt or a new file would keep one alive)
  for sdir in "$dir"/snapshots/*/; do
    [ -d "$sdir" ] || continue
    [ -n "$(find "$sdir" -type f -mtime -7 -print -quit 2>/dev/null)" ] || rm -rf "$sdir"
  done
  exit 0
fi

[ "$ev" = PostToolUse ] || exit 0

record "$kind" "$target"
exit 0
