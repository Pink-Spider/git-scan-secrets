# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Two standalone Bash scripts that mirror-clone remote Git repositories into a temp dir and scan their full history (all branches) for leaked secrets. There is no build, test, or lint setup; the scripts are run directly.

- `scan-secrets.sh` — self-contained grep-based scanner. Needs only `git`.
- `quick-scan.sh` — thin wrapper around `gitleaks` (auto-installs it via brew, or curl on Linux, if missing).

Comments and console headers are in Korean; report output is in English. `README.md` (Korean) is the user-facing doc and lists the detector categories, so update it when `PATTERNS` or `SENSITIVE_FILES` change. License is MIT.

## Running

The files are not executable in git, so run them with `bash` (or `chmod +x` first):

```bash
bash scan-secrets.sh
bash quick-scan.sh
```

Both scripts need SSH access to GitHub (clone URLs are `git@github.com:...`).

### Target repositories are hardcoded

Neither script takes arguments. To scan different repos:

- `scan-secrets.sh`: edit the `REPOS` array near the top.
- `quick-scan.sh`: edit the `scan_repo` calls at the bottom.

Both currently point at the same two `dev-minimalism/*-canslim-notifier` repos.

## How scan-secrets.sh works

`scan_repository()` runs once per repo, in this order:

1. `git clone --mirror` into `mktemp -d` (bare repo, every ref included).
2. Sensitive-file check: `git log --all --full-history -- "*<name>"` for each entry in `SENSITIVE_FILES`. The first 50 lines of the latest version are dumped into the report.
3. Pattern check: `git log --all -p` piped through `grep -E`, once per entry in `PATTERNS`, capped at 20 matches per pattern.
4. `.gitignore` check on `HEAD` against a short list of must-have ignores.
5. Report written to `./secret-scan-results/<repo>-scan-report.txt`; temp dir removed.

To add a detector, append to `PATTERNS` (must be `grep -E` compatible, single-quoted; use `\x27` for a literal single quote) or to `SENSITIVE_FILES`.

## Caveats

- `secret-scan-results/` is written to the current directory and contains the matched lines, i.e. the secrets themselves. This repo has no `.gitignore`, so the reports are not ignored.
- `quick-scan.sh` passes `--no-git` to gitleaks while pointing it at a bare mirror clone. Per the gitleaks help text, `--no-git` scans files on disk and does not walk commit history. In a bare repo the files on disk are compressed objects, so a clean result from this script does not prove the history is clean.
- `quick-scan.sh`'s Linux install path hardcodes `gitleaks_8.18.0` under the `releases/latest/download/` URL. That URL breaks once a newer release is latest.
- Both scripts use `set -e`. A failed clone aborts the whole run, including any repos listed after it. `scan-secrets.sh` does `return 1` from the function, but `set -e` still exits the script at the call site in the `for` loop.
