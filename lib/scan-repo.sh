#!/bin/bash
# The check adiff runs on every repo it scans, kept in a file of its own so that a run costs one
# small bash, not a parse of the whole adiff script (a scan starts one per repo).
#   scan-repo.sh <repo>   prints "<newest change, epoch>\t<repo>" when the repo has uncommitted changes
#   scan-repo.sh committed <repo> <time of its last recorded edit>   prints the repo when it has commits to show
# adiff sources this file for mtime, scan_repo and committed_base.

committed_lookback=3600  # commits from this long before the last recorded edit still count as its work

# mtime <path>...: each path's modification time in epoch seconds (GNU or BSD stat)
mtime() {
  if stat --version >/dev/null 2>&1; then stat -c %Y "$@"; else stat -f %m "$@"; fi
}

# scan_repo <repo>: "<newest change, epoch>\t<repo>" when the repo has uncommitted changes. A
# deleted file has no time of its own, so its folder's (which the deletion touched) stands in.
scan_repo() {
  local r=$1 entry st path paths=()
  while IFS= read -r -d '' entry; do
    st=${entry:0:2}
    path=$r/${entry:3}
    [[ $st == R* || $st == C* ]] && IFS= read -r -d '' _
    if [ -e "$path" ] || [ -L "$path" ]; then paths+=("$path"); else paths+=("$(dirname "$path")"); fi
    [ ${#paths[@]} -ge 400 ] && break
    # GIT_OPTIONAL_LOCKS=0: a scan must never take the index lock from an agent's own git command
  done < <(GIT_OPTIONAL_LOCKS=0 git -C "$r" -c core.quotepath=off status --porcelain=v1 -z --untracked-files=all 2>/dev/null)
  [ ${#paths[@]} -gt 0 ] || return 0
  mtime "${paths[@]}" 2>/dev/null | sort -n | tail -1 | awk -v r="$r" 'NF { print $1 "\t" r }'
}

# committed_base <repo> <time of the last recorded edit>: the commit before the oldest one made
# from an hour before that edit on, i.e. where the agent's committed work starts; nothing when
# there is none (or it starts at the root commit)
committed_base() {
  local oldest
  oldest=$(git -C "$1" log --since="@$(($2 - committed_lookback))" --format=%H 2>/dev/null | tail -1)
  [ -n "$oldest" ] && git -C "$1" rev-parse -q --verify "$oldest^" 2>/dev/null
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  if [ "$1" = committed ]; then
    # shellcheck disable=SC2015
    committed_base "$2" "$3" >/dev/null && printf '%s\n' "$2"
  else
    scan_repo "$1"
  fi
fi
