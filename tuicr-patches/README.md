# tuicr patches

adiff reviews changes in [tuicr](https://github.com/agavra/tuicr). A brew install builds tuicr with the patches in this folder, so adiff gets a few things stock tuicr does not have yet:

- a comment count (`✎2`) next to each file in the file tree
- a red `✕` in a comment's frame that deletes it (after a yes/no), plus double-click to add or edit a comment, and clickable `[Y]es` / `[N]o` in the Confirm dialog
- hints that say what each key does, offer `i edit` / `dd delete` on a comment, and stay visible beside a status message (Esc dismisses it)
- help search that finds a key as well as text (`/y`)

The build goes into `<adiff>/tuicr/bin/tuicr`, which adiff uses ahead of any tuicr on your `PATH` (`ADIFF_TUICR` still wins). Your own tuicr is left alone, and the two share the same settings and saved reviews.

| File | What it is |
| --- | --- |
| `VERSION` | the tuicr release the patches apply to, one line, no `v` |
| `*.patch` | the changes, in order, made with `git format-patch` |
| `refresh.sh` | rebuilds the patches from a tuicr checkout |
| `check.sh` | applies the patches to a tuicr release and builds it |

## Moving to a new tuicr release

1. In a tuicr checkout, rebase the working branch onto the new tag (`git rebase --onto vNEW vOLD BRANCH`) and fix conflicts. Its tests are the ones to run (`cargo test`, and `e2e/run.py`).
2. `tuicr-patches/refresh.sh <checkout> <branch> NEW` rewrites the patches and `VERSION`.
3. In the Homebrew formula, point the `tuicr` resource at the new tag and its checksum (`shasum -a 256` of the tag's tarball).
4. `tuicr-patches/check.sh` builds the result. A weekly workflow runs it against tuicr's latest release too, and fails when the patches stop applying.

## Why patches, not a fork

A fork needs its own releases and a rebase on every upstream release. Patches stay next to the one thing that uses them, and show exactly how adiff's tuicr differs from upstream. Anything upstream accepts can simply be removed from the folder.
