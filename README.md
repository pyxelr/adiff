# adiff

**adiff** (agentic diff): review what your coding agents changed, from any directory, and send your comments back to the agent.

> **Needs [Rex](https://www.superlogical.com/rex)** to find your agents and send reviews to them. Without it, adiff still lists what the Claude Code hook recorded and the folders in `ADIFF_SCAN_ROOTS`, and an exported review is saved to a file for you to paste.

[![Release](https://img.shields.io/github/v/release/pyxelr/adiff)](https://github.com/pyxelr/adiff/releases)
[![License](https://img.shields.io/github/license/pyxelr/adiff)](LICENSE)
[![tuicr patches](https://img.shields.io/github/actions/workflow/status/pyxelr/adiff/tuicr-patches.yml?label=tuicr%20patches)](https://github.com/pyxelr/adiff/actions/workflows/tuicr-patches.yml)

![adiff: comment on a change in tuicr and send the review to the agent](docs/demo.gif)

```mermaid
flowchart LR
    run["adiff"] --> open["tuicr opens<br>the latest change"]
    open --> comment["comment on lines<br>(c)"]
    comment --> export["export<br>(y)"]
    export --> pick["pick the agent"]
    pick --> input["your review sits<br>in its input, unsent"]
    pick -.->|"Esc"| kept["kept in a file<br>to send later"]
    open -.->|":q"| nothing["nothing sent"]
```

## ✨ What it does

**Find the change**
- 📂 **Opens the latest change, from any folder.** No `cd` first: `adiff` finds the most recent change across every repo an agent works in.
  - A git repo shows its uncommitted changes, staged or not, new files included.
  - If the agent already committed them, adiff shows those commits instead (for a day after its last edit, see `ADIFF_COMMITTED_HOURS`).
- 📝 **Covers files outside git.** Git diffs need a repo. For a file no repo tracks, such as a note or a config, adiff keeps its own copy instead: the Claude Code hook saves the file just before Claude first edits it, and adiff diffs against that copy. It also keeps a version per prompt. This works only for edits Claude Code makes, not for other agents or your own edits.
- 🆕 **Marks what is new.** A `*` in the list is a change you have not opened since it last changed.

**Review it**
- 🔍 **Opens in [tuicr](https://tuicr.dev).** Comment on any line and mark files reviewed.
- 🌿 **Shows the commit list on request.** Review the staged and unstaged changes, or pick commits (`adiff -c`).

**Send it back**
- 💬 **Sends your comments straight to the agent.** Export with `y` and pick the agent: the review lands in its input without pressing Enter, so you can add to it before you send.
  - Esc keeps the review in a file for `adiff send`, and `:q` leaves tuicr without sending anything.
- 📋 **Pastes anything else, too.** `adiff send` pastes any text (stdin, or the clipboard) into an agent you pick. In Rex, `alt+cmd+s` does the same from the command palette.

**Keep it tidy**
- 🧹 **Starts clean each time.** Once a review is sent, adiff clears its comments in tuicr, keeping the files you marked reviewed.
- 🗑️ **Lets you clear things by hand.** Mark changes seen, drop saved comments, remove a row, or make a file's current content its new baseline (see Usage).

**Check it**
- 🩺 **Checks its own setup.** `adiff doctor` lists what is missing or drifted: the tools, which tuicr is in use (the stock one has no comment counts, delete button or key hints), Rex, the Claude Code hook, and what the scan finds.

## 🧭 How it works

It finds changes two ways, and lists both, newest first:

| Source | Covers | Needs |
| --- | --- | --- |
| The scan | every git repo with uncommitted changes in or below the folder of a pane where an agent runs (Claude Code, Codex, Gemini, Copilot, OpenCode, and others) | a Rex terminal, or folders named in `ADIFF_SCAN_ROOTS` |
| The hook | each edit Claude Code makes, with an edit count, and for files outside git a per-prompt history (`adiff 2 1` shows what the last prompt changed, `adiff 2 -l` lists the prompts) | `hooks/claude-code.sh` in Claude Code's settings |

How long a change stays in the list:

| Change | Listed |
| --- | --- |
| Uncommitted changes in a repo | until they are committed, if the newest is under 30 days old |
| Commits the agent made | for a day after the last edit Claude Code recorded there (`ADIFF_COMMITTED_HOURS`). A repo only the scan found leaves the list once it is committed |
| A file outside git | until its Claude Code session has had no prompt or edit for 7 days, when the saved copy is deleted. The versions from its last 10 prompts are kept |
| Anything the hook recorded | 30 days at most, and only the newest 200 records |

Agents are reached through [Rex](https://www.superlogical.com/rex), the terminal they run in: adiff lists every agent pane in every session, the ones working in the reviewed repo first.

The review itself happens in tuicr: adiff finds the right change to open there, and gets your comments back out to the right agent. With one agent in one repo, tuicr and a paste do nearly the same job. adiff helps most with several agents and repos open at once.

## ⚖️ How it compares

adiff does not replace these tools. It uses tuicr for the review itself, and the others are good at different things.

| | adiff | [tuicr](https://tuicr.dev) | [Hunk](https://github.com/modem-dev/hunk) | [agent-diff](https://github.com/Newbie012/agent-diff) | [Claude Code `/diff`](https://code.claude.com/docs/en/interactive-mode#review-changes-with-%2Fdiff) |
| --- | :---: | :---: | :---: | :---: | :---: |
| Lists changes from every repo your agents work in, from any folder | ✅ | ❌ | ❌ | ❌ | ❌ |
| Marks changes you haven't looked at yet | ✅ | ❌ | ❌ | ❌ | ❌ |
| Diffs files outside git, such as notes and configs ¹ | ✅ | ❌ | ❌ | ❌ | ❌ |
| Your line comments go back to the agent ² | ✅ no skill needed | ❌ | ✅ needs a skill | ✅ needs a skill or MCP | ❌ |
| Agent notes or replies next to the code | ❌ | ❌ | ✅ | ✅ | ❌ |
| Shows what each prompt changed | outside git only | ❌ | ❌ | ❌ | ✅ |
| Built into the agent, nothing to install | ❌ | ❌ | ❌ | ❌ | ✅ |
| Pull request review | ❌ | ✅ | ✅ | ✅ | ❌ |
| Jujutsu, Mercurial or Sapling | ❌ | ✅ | ✅ | ❌ | ❌ |
| Browser view | ❌ | ❌ | ✅ | ✅ | ❌ |

✅ supported, ❌ not supported. This reflects each project's own documentation at the time of writing, so check theirs for the latest.

1. adiff does this for edits Claude Code makes, through its hook (see [the Claude Code hook](#-the-claude-code-hook-optional)). The others diff against a repo (Hunk can compare two files you name, and Hunk and tuicr can show a patch you pipe in, but neither keeps the old copy for you), and `/diff` does not open outside a git repo.
2. adiff pastes your comments into the agent's input without pressing Enter. Hunk and agent-diff hand them over through a skill the agent loads (agent-diff also offers an MCP server for Claude Code). tuicr copies them to the clipboard for you to paste. `/diff` has no line comments: its `ask` button attaches a whole file's diff to your next prompt.

**adiff or `/diff`?** `/diff` is the quickest look at what one Claude Code session changed in its repo, and it updates as Claude works. adiff is for several agents (any of them, not only Claude Code) across several repos, when you want to comment on lines and send the review to the right one.

## 📦 Install

```sh
brew install pyxelr/tap/adiff
alias d=adiff   # optional, in your shell's rc file
```

Brew builds its own copy of [tuicr](https://tuicr.dev) with a few extras (see [`tuicr-patches/`](tuicr-patches/)), kept apart from any tuicr you have, and brings [jq](https://jqlang.org) and [fzf](https://github.com/junegunn/fzf) along. After installing, brew prints the paths the two optional steps below need.

<details>
<summary>Without Homebrew</summary>

Requires bash, git, jq and fzf, and tuicr to comment on changes (without it, adiff shows them in [delta](https://github.com/dandavison/delta) or `less`).

A checkout uses the tuicr on your `PATH`, which is the stock one: no comment counts, no delete button, no key hints on a comment. To get adiff's patched build, run `tuicr-patches/check.sh -o ~/.local/share/adiff/tuicr` (needs `cargo`) and add `export ADIFF_TUICR=~/.local/share/adiff/tuicr` to your shell's rc file. `adiff doctor` tells you which tuicr it is using.

```sh
git clone https://github.com/pyxelr/adiff ~/src/adiff
ln -s ~/src/adiff/bin/adiff ~/.local/bin/adiff
```

In the steps below, use `~/src/adiff` in place of `/opt/homebrew/opt/adiff/libexec`.
</details>

### 🪝 The Claude Code hook (optional)

Without the hook, adiff finds changes by scanning the git repos agents work in. With it, every edit Claude Code makes is recorded the moment it happens, which adds:

- **Files outside git.** The hook saves a copy of a file just before Claude first edits it. adiff diffs against that copy, so a note or config that no repo tracks still gets a diff.
- **Per-prompt history for those files.** Each prompt's edits are kept apart: `adiff 2 1` shows only what the last prompt changed in that file.

The hook is a Claude Code feature, so these extras cover only Claude Code's edits. Other agents are still found by the scan, in git repos.
- **Changes the scan can't see.** An agent running outside Rex, or in a folder the scan doesn't cover, still has its changes listed, each with how many edits it took. (Sending comments back still goes through Rex.)

Add to `~/.claude/settings.json` (on an Intel Mac, `/usr/local` replaces `/opt/homebrew`):

```json
{
  "hooks": {
    "UserPromptSubmit": [
      { "hooks": [{ "type": "command", "command": "/opt/homebrew/opt/adiff/libexec/hooks/claude-code.sh", "timeout": 10 }] }
    ],
    "PreToolUse": [
      { "matcher": "Edit|Write|MultiEdit",
        "hooks": [{ "type": "command", "command": "/opt/homebrew/opt/adiff/libexec/hooks/claude-code.sh", "timeout": 10 }] }
    ],
    "PostToolUse": [
      { "matcher": "Edit|Write|MultiEdit|Bash",
        "hooks": [{ "type": "command", "command": "/opt/homebrew/opt/adiff/libexec/hooks/claude-code.sh", "timeout": 10 }] }
    ]
  }
}
```

Edits made through a shell command (a script, `sed`, `git commit`) are caught too: after each Bash call the hook looks at the repo it ran in and at the repos its command names by path, and records the ones it changed or committed in within the last two minutes. A repo it only read is left alone.

Files under `~/.claude`, `~/.config`, `~/.cache`, `~/Library` and `/tmp` are not tracked outside git. Add more globs, one per line, to `~/.config/adiff/ignore`.

### 🦖 Rex palette action (optional)

`adiff send` needs a shell. The palette action does the same from anywhere in Rex: copy some text (an error from a log, a review you kept for later, notes from another agent), press `alt+cmd+s`, and pick the agent. The text lands in that agent's input, unsent, and Rex switches to it, so you never leave the pane you're in to find the agent's tab.

Add to `~/.config/rex/init.lua`:

```lua
package.path = "/opt/homebrew/opt/adiff/libexec/lib/rex/?.lua;" .. package.path
require("adiff_actions")
rex.bind("alt+cmd+s", "adiff_send")
```

### ✅ Check the setup

Run `adiff doctor` in a Rex pane. It checks the tools, which tuicr adiff uses, Rex, the Claude Code hook and what the scan finds, and says what to fix:

```text
$ adiff doctor
  ok    git
  ok    jq
  ok    fzf
  ok    tuicr: the patched build that ships with adiff (...)
  ok    Rex: running in it, so the scan and sending reviews to an agent work
  ok    Claude Code hook: registered on UserPromptSubmit, PreToolUse and PostToolUse
  ok    scan: 5 folders, 132 repos, 0 s
  ok    records: 72 in ~/.cache/adiff
```

It does not check the Rex palette action: press `alt+cmd+s` to try that one.

## 🚀 Usage

Run these from any folder. Changes are numbered as in `adiff --list`, newest first.

```sh
adiff              # open the most recent change in tuicr
adiff 2            # the second most recent
adiff ~/notes/a.md # a git repo, a path inside one, or a file outside git the hook saved
adiff -l           # pick from a list with fzf
adiff --list       # print the list (a * marks one you have not opened since it changed)
adiff --list --json  # the same as one JSON object per line, for scripts
```

In tuicr, comment on a line with `c` then Enter, export with `y`, and pick the agent that gets the review. `:q` leaves without sending.

| Command | What it does |
| --- | --- |
| `adiff <n> <k>` / `adiff <n> -l` | for a file outside git: what the k-th most recent prompt changed / list those prompts |
| `adiff e [n]` (or `edit`) | open change n (default 1) in your editor: the repo's changed files (or the files of the agent's commits, if it already committed), the repo folder when there are none or over 30, or the file outside git |
| `adiff e -r [n]` | open the whole repo instead |
| `adiff e -d [n]` | open a diff view of each changed file, in Zed or VS Code (and its forks), with `--diff <old> <new>`: once for all files in Zed, once per file in VS Code. The old copies are kept for a day |
| `adiff -c [n]` | open a repo with tuicr's commit list |
| `adiff seen [-y]` / `adiff seen <n>` | mark all / one change as seen (`ctrl-s` in `adiff -l`) |
| `adiff clear <n>` / `adiff clear all` | drop the comments tuicr saved for one / every listed repo |
| `adiff rm <n>` / `adiff rm all` | remove a change / all of them from the list |
| `adiff reset <n>` / `adiff reset all` | for a file outside git: make its current content the new baseline, so the next diff starts from here |
| `adiff agents` | list the agent panes a review can go to (`--json` for scripts) |
| `adiff send` | paste text (stdin, else the clipboard) into an agent you pick |
| `adiff doctor` | check the setup |
| `adiff --version` | print the version |

In `adiff -l`: `enter` opens, `ctrl-o` commit list, `ctrl-s` mark seen, `ctrl-p` prompts, `ctrl-r` reset baseline, `ctrl-x` remove, `esc` quits.

**Set your editor.** `adiff e` opens a change in the first of Zed, VS Code and Cursor that it finds (`zed`, `code`, `cursor` on your `PATH`). To choose one, set `ADIFF_EDITOR` once in your shell's rc file: `export ADIFF_EDITOR=code` for VS Code (`codium` works too), or reorder the search with `ADIFF_EDITORS`. `adiff e -d` then opens a diff view for each changed file, and VS Code hides the lines that did not change. tuicr's own `e` key has a setting of its own, in `~/.config/tuicr/config.toml`: `editor = "code -g {file}:{line}"`.

**tuicr tips.** The review runs in tuicr, so its own commands work here too (type them with `:` and press Enter; `?` lists every key, and [tuicr's docs](https://tuicr.dev) have the rest):

| Command or key | What it does |
| --- | --- |
| `:wrap`, or `wrap = true` in `~/.config/tuicr/config.toml` | wrap long lines instead of cutting them off |
| `:diff` | switch between unified and side-by-side |
| `:focus` | switch between one file at a time and all files |
| `v`, move with `j`/`k`, then `y` | copy the selected source lines |
| drag with Option (or Shift) held | select any text, as the terminal does it (a plain drag is captured by tuicr) |
| `e` | open the file in your editor (the `editor` setting in the same config file) |

## 📨 Sending a review

Exporting from tuicr (`y`) offers your comments to an agent. adiff puts the repo (`Worktree: <path>`) or the file (`File: <path>`) the review is about on top of tuicr's export, which gives each comment at its `file:line`:

```text
Worktree: /Users/you/src/app

## Session: app@main/staged-and-unstaged/4f79a0c

I reviewed your code and have the following comments. Please address them.

Reviewing staged + unstaged changes

## Local tuicr Comments

1. `hello.py:2` - Rename excited to loud
```

The lines around the comments come from tuicr's `[export]` settings. tuicr also keeps your comments in a saved review, so once a review is sent adiff clears them there (keeping the files you marked reviewed), and the next review starts clean.

A review you do not send (Esc in the picker, or outside Rex) stays in `~/.cache/adiff/reviews/`, and in tuicr for the next time you open that change. `adiff send < <that file>` sends it later. From anything else:

```sh
adiff agents                     # the agent panes, with their ids
adiff send                       # the clipboard, to an agent picked with fzf
git diff | adiff send --to <id>  # stdin, to that agent
```

A send is refused, unless you add `--force` to `adiff send`:

- an agent waiting at a prompt (a permission question, for example), where the paste could answer it
- multi-line text to a program that has not turned on bracketed paste, where every line break would submit a line

## ⚙️ Settings

| Variable | Default | |
| --- | --- | --- |
| `ADIFF_DIR` | `~/.cache/adiff` | where the hook's records and unsent reviews live |
| `ADIFF_GIT_VIEWER` | | a command to show a repo instead of tuicr, given its path (no comments to send then) |
| `ADIFF_TUICR` | the bundled tuicr, else `tuicr` on `PATH` | the tuicr command; empty shows diffs in delta |
| `ADIFF_SCAN` | `1` | `0` lists only what the hook recorded |
| `ADIFF_SCAN_ROOTS` | | more folders to scan, separated by `:` |
| `ADIFF_SCAN_DEPTH` | `3` | how deep to look for repos below a folder that is not one |
| `ADIFF_SCAN_TTL` | `15` | seconds a scan is reused |
| `ADIFF_COMMITTED_HOURS` | `24` | how long after an agent's last recorded edit its commits are still listed (and opened) once the repo is clean; `0` lists only uncommitted changes |
| `ADIFF_EDITOR` | the first of `zed`, `code`, `cursor` that is installed | the program `adiff e` opens changes in, for example `code` for VS Code. Add options in the same value, such as `code -r` |
| `ADIFF_EDITORS` | `zed code cursor` | the editors to look for, in order, when `ADIFF_EDITOR` is not set |
| `ADIFF_REX` | `rex` on `PATH` | the rex command |
| `ADIFF_SESSIONS` | every session | only offer agents in these Rex sessions, separated by `:`, and only scan their repos (for example to keep work and personal sessions apart). The palette action always offers every session |

tuicr reads its own settings from `~/.config/tuicr/config.toml` ([its options](https://github.com/agavra/tuicr/blob/main/docs/CONFIG.md)). These suit adiff:

```toml
show_file_list = true      # the changed files on the left (tuicr hides them in panes under 100 columns; ;e shows them)
single_file_view = true    # one file at a time instead of all of them in one scroll (;f switches)
```

The scan skips hidden folders, `node_modules` and `~/Library`, and runs git with `GIT_OPTIONAL_LOCKS=0`, so it never takes the index lock from an agent's own git command.

## 🧪 Tests

```sh
tests/run.sh       # the hook, the list, the scan, the viewers and the review flow, in a throwaway folder
tests/e2e-rex.sh   # in a Rex terminal: agents, send, the review flow in real tuicr, and the Rex action
```

`tests/e2e-rex.sh` opens a session named `adiff-e2e` with stand-in agents and leaves it open. It never touches the clipboard, and runs tuicr with a throwaway home folder, so your tuicr settings and saved reviews stay as they are.

## 🙏 Credits

Comments are made in [tuicr](https://github.com/agavra/tuicr) (MIT), which adiff runs. Brew builds it from source with the small patches in [`tuicr-patches/`](tuicr-patches/): comment counts and a delete button in the mouse UI, clearer hints.

## 📄 License

[MIT](LICENSE)
