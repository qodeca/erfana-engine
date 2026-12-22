# Coordinating the three platform builds

The coordinator (the main-Mac session) owns every platform build. Agents on the other machines only execute their prompt in [`agent-prompts/`](agent-prompts) and report. The owner is asked only for admin installs, licences, storing each machine's new signing key in 1Password, and promoting a release.

## 1. Hand out a build

1. Push any change to `series/`, `tools/` or `build/` to `main` first – the agents build the pushed commit and the release tag points at it.
2. Pick `REF` and `REV` (BUILD.md, "Names"). Same pair for all three machines.
3. Send each machine its prompt – `agent-prompts/macos-arm64.md`, `windows-x64.md`, `linux-x64.md` – with the two parameter lines edited. The owner pastes it into a fresh Claude Code session there.
4. The macOS arm64 build can run on the main Mac with `build/build-macos.sh` directly, under the same reporting rules.

## 2. Collect the reports

Each agent prints a `=== ERFANA-ENGINE BUILD REPORT ===` block, sends it with `SendMessage` to this session (named "restart the app when they're done") when it can, and always pushes it as `build/reports/<platform>-<tag>.md` on branch `reports/<platform>-<tag>`:

```bash
git fetch origin 'refs/heads/reports/*:refs/remotes/origin/reports/*'
git show origin/reports/linux-x64-v46.0.0-beta.5-erfana.1:build/reports/linux-x64-v46.0.0-beta.5-erfana.1.md
```

| STATUS | Coordinator action |
|---|---|
| `OK` | Verify (section 3) |
| `FAILED-TESTS` | Read the failing tests. Known/explained → hand out a re-run with `--from test` and `ALLOW_TEST_FAILURES=1` (section 4), list them in the release notes. Unexplained → treat as BLOCKED |
| `BLOCKED` | Read `ERROR` and `QUESTIONS`. Admin/licence/key → ask the owner. Series does not apply → fix it per UPDATE.md on this Mac, push, re-run. Anything else → diagnose from the log tail, re-run with the fix |

**New public keys.** On a machine's first build its agent creates that machine's minisign key pair (BUILD.md § 4) and commits `build/keys/<platform>.pub` on its `reports/<platform>-<tag>` branch; the report names the secret key's path. Then:

1. Check the report branch adds only `build/keys/<platform>.pub` and report files – no `.key`, no other change: `git diff --name-only origin/main...origin/reports/<platform>-<tag>`.
2. Merge that `.pub` into `main` and push: `git checkout origin/reports/<platform>-<tag> -- build/keys/<platform>.pub`, commit `chore: add the <platform> build signing public key`, push `main`. From then on the scripts and § 3 verify that platform against it.
3. Ask the owner to store the secret key from the reported path in 1Password (on that machine; it is never sent anywhere else).

A `.pub` that changes for a platform that already has one is a key replacement: accept it only when the owner confirms the old key was lost or replaced.

Merge the report branches into `main` (or keep them as branches) once the release is promoted; never let an agent push to `main`.

## 3. Verify a platform result

Do this from the main Mac for each platform before promoting – it does not trust the agent's own check:

```bash
TAG=v46.0.0-beta.5-erfana.1
P=linux-x64; K=linux-x64    # P (file names): darwin-arm64 | win32-x64 | linux-x64;  K (key): macos-arm64 | windows-x64 | linux-x64
mkdir -p .local/verify/$TAG && cd .local/verify/$TAG    # from the repo root
gh release view "$TAG" -R qodeca/erfana-engine --json isPrerelease,assets -q '.isPrerelease, (.assets[] | "\(.size)\t\(.name)")'
gh release download "$TAG" -R qodeca/erfana-engine -p "SHASUMS256-$K.txt*" -p "*-$P*" -p 'node-v*-headers.tar.gz' --clobber
minisign -V -p <repo>/build/keys/$K.pub -m SHASUMS256-$K.txt     # this platform's own key, from main
shasum -a 256 -c SHASUMS256-$K.txt                               # every file that platform lists
```

Pass when: the signature verifies with **that platform's** `build/keys/<K>.pub` on `main` (a checksum file signed by another platform's key fails – each machine has its own); every platform file is in `SHASUMS256-<K>.txt` and its sha256 matches; the sizes match the report's FILES lines; `BUILD-INFO-<platform>.json` shows the expected `electron_version`, `chromium_version` and a `series_repo_commit` that is on `main`; the release is still a pre-release; the other platforms' `SHASUMS256-*.txt` files are unchanged since their own reports. `node-v<ver>-headers.tar.gz` is listed by exactly one platform's checksum file.

**Smoke-run on the platform** – send the reporting agent this short task (it already knows the safety rules from its prompt):

> Verify-only task for `<TAG>`, platform `<platform>`. In a new empty folder outside any `node_modules` tree: download `SHASUMS256-<key platform>.txt`, its `.minisig` and `electron-v<ver>-<platform>.zip` from the release with `gh release download`; verify the signature with `minisign -V -p build/keys/<key platform>.pub -m SHASUMS256-<key platform>.txt` (from your clone, after `git pull`) and the zip's sha256 against that file; unzip; run the binary with `ELECTRON_RUN_AS_NODE=1 <binary> -p "JSON.stringify(process.versions)"`; then start it once without that variable (macOS/Windows: on the desktop; Linux: under `xvfb-run -a`) with `--version`, and once with a tiny main script that opens a `BrowserWindow` with a `<webview>` loading `about:blank` and quits after 5 s, and report the exit codes and any crash output. Report as a REPORT block with STATUS OK/BLOCKED, push it as `build/reports/<platform>-<TAG>-verify.md` on the same `reports/…` branch.

## 4. Hand out a re-run

Send the same prompt with one extra line at the top of the parameters, for example:

- `RESUME: run the script with --from test (Windows -From test); ALLOW_TEST_FAILURES=1 is approved by the coordinator for: <test names>` 
- `RESUME: series fixed in <commit>; git pull, then run with --from checkout`
- `RESUME: re-publish only: --only publish`

The agent resumes in the same build root (never wiped) and pushes a new report commit on the same branch. A changed series on the same Electron version means a new `REV`, so all three platforms rebuild (`--from checkout`).

## 5. Promote

When all three platforms verify and Erfana's own gates pass on this build (its Linux e2e and packaging dry run), the owner clears the pre-release flag: `gh release edit <TAG> -R qodeca/erfana-engine --prerelease=false`. Never delete a release asset; a bad build is superseded by a new `REV`.
