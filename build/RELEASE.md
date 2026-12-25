# Releasing the three platform builds

**The owner coordinates. There is no coordinator agent.** One agent per machine (macOS arm64, Windows x64, Linux x64) works independently, in its own clone, under the owner's supervision. Agents do not hand work to each other: when a step needs another machine, the agent tells the owner. The owner starts each build, decides on failed tests, licences, admin installs and signing keys, merges the pull requests, and promotes the release.

## 1. Start a build

1. Any change to `series/`, `tools/` or `build/` is merged into `main` through a reviewed pull request first – the agents build a commit of `main` and the release tag points at it.
2. Pick `REF` and `REV` (BUILD.md, "Names"). Same pair for all three machines.
3. Send each machine its prompt – `agent-prompts/macos-arm64.md`, `windows-x64.md`, `linux-x64.md` – with the two parameter lines edited. The owner pastes it into a fresh Claude Code session there.

**Merge freeze.** From the start of the first build until all three platforms have published, merge nothing into `main`, the report pull requests included: every build must have the same `series_repo_commit`. No script checks this. So merge the public key of a new machine (§ 2) before the first build starts. What no build needs, for example a document, waits until the last platform has published. When a build cannot go on without a merge (a fix, or a replaced key):

1. The owner stops the work on all three machines, so that nothing publishes from the old commit.
2. The owner merges the change.
3. All three platforms build again from the new commit, always with a new `REV`. The old release, if there is one, stays a pre-release: its tag points at the old commit, so it gets no more files.

## 2. Reports

Each agent prints a `=== ERFANA-ENGINE BUILD REPORT ===` block for the owner. It also pushes the report as `build/reports/<platform>-<tag>.md` on branch `reports/<platform>-<tag>` and opens a pull request into `main`, which the owner merges.

After the last platform has published, the owner merges the report pull requests one at a time. Each one changes `MANIFEST.sha256`, so after each merge the owner asks the agent of the next report to merge `main` into its branch, regenerate the manifest and push.

| STATUS | What happens next |
|---|---|
| `OK` | Verify (section 3) |
| `FAILED-TESTS` | The agent explains each failing test. The owner decides: accept it (a re-run with `--from test --no-upload` and `ALLOW_TEST_FAILURES=1`, section 4, and a line in the release notes) or treat it as BLOCKED |
| `BLOCKED` | Admin, licence or key → the owner acts. The series does not apply → the agent the owner names fixes it per UPDATE.md, through a pull request, then the builds re-run. Anything else → the same agent diagnoses it from the log tail and proposes the fix |

**New public keys.** On a machine's first build its agent creates that machine's minisign key pair (BUILD.md § 4), commits `build/keys/<platform>.pub` on the branch `reports/<platform>-key`, opens its pull request and stops before the build, because preflight refuses a key that is not on `main`. Its report has the status `BLOCKED` and names the secret key's path. Then:

1. The reviewer of that pull request checks that it changes only `build/keys/<platform>.pub` and `MANIFEST.sha256` – no `.key`, no other change: `git diff --name-only origin/main...origin/reports/<platform>-key`.
2. The owner merges it. From then on the scripts and § 3 verify that platform against the key.
3. The owner stores the secret key from the reported path in 1Password (on that machine; it is never sent anywhere else).
4. The owner sends the same build prompt again in a new session. The build starts from `main`, which now has the key.

A `.pub` that changes for a platform that already has one is a key replacement: accept it only when the owner confirms the old key was lost or replaced.

No agent pushes to `main`.

## 3. Verify a platform result

The owner asks an agent on **another machine** than the one that built the platform to do this before promoting – nobody approves their own build:

Run this from the root of the clone, in bash or zsh (on Windows, Git Bash). First set `TAG`, `P` and `K` in the block to the release and the platform that you check. `P` is the platform in the file names (`darwin-arm64`, `win32-x64` or `linux-x64`); `K` is the key name (`macos-arm64`, `windows-x64` or `linux-x64`). Use minisign 2.0 or newer and always pass `-x` ([BUILD.md § 4](BUILD.md#4-signing-keys) says why). The public key comes from `origin/main`, never from the branch that is checked out. The block stops at the first command that fails, and only a full pass ends with `ALL COMMANDS PASSED`. (The `&&` signs do this. `set -e` does not stop the block in the shell of some agents.) It also stops when its folder exists from an earlier run: rename that folder, then run the block again. The file `node-v<ver>-win-x64.lib` is checked only for `windows-x64`.

```bash
TAG=v46.0.0-beta.8-erfana.1
P=linux-x64
K=linux-x64
sums() { if command -v shasum >/dev/null; then shasum -a 256 -c "$1"; else sha256sum -c "$1"; fi; }
(
mkdir -p .local/verify &&
mkdir .local/verify/$TAG-$K &&
cd .local/verify/$TAG-$K &&
gh release view "$TAG" -R qodeca/erfana-engine --json isPrerelease,assets -q '.isPrerelease, (.assets[] | "\(.size)\t\(.name)")' &&
gh release download "$TAG" -R qodeca/erfana-engine -p "SHASUMS256-$K.txt*" -p "*-$P*" -p 'node-v*-headers.tar.gz' -p 'node-v*-win-x64.lib' -p 'BUILD-INFO-*.json' --clobber &&
git fetch -q origin main &&
git show origin/main:build/keys/$K.pub > $K.pub &&
minisign -V -p $K.pub -x SHASUMS256-$K.txt.minisig -m SHASUMS256-$K.txt &&
sums SHASUMS256-$K.txt &&
git ls-remote --exit-code origin "refs/tags/$TAG" &&
grep -E 'series_repo_commit|electron_patched_tree' BUILD-INFO-*.json &&
echo "ALL COMMANDS PASSED"
)
```

Pass when: the signature verifies with **that platform's** `build/keys/<K>.pub` on `main` (a checksum file signed by another platform's key fails – each machine has its own); the trusted comment is `erfana-engine <TAG> <K>` (`erfana-electron <TAG> <K>` for `v46.0.0-beta.5-erfana.1`, from before the rename) and `tag` in `BUILD-INFO-<platform>.json` is `<TAG>` (an older signed set would pass the signature check too); every platform file is in `SHASUMS256-<K>.txt` and its sha256 matches; the sizes match the report's FILES lines; `BUILD-INFO-<platform>.json` shows the expected `electron_version`, `chromium_version` and a `series_repo_commit` that is on `main`, is the commit of the release tag, and is the same in the `BUILD-INFO` files of all three platforms, as is `electron_patched_tree` (the block prints them with `git ls-remote` and `grep`, so do this check after the third platform has published); the release is still a pre-release; the other platforms' `SHASUMS256-*.txt` files are unchanged since their own reports. `node-v<ver>-headers.tar.gz` is listed by exactly one platform's checksum file.

**Smoke-run on the platform** – the owner gives the agent on that platform this short task (it already knows the safety rules from its prompt):

> Verify-only task for `<TAG>`, platform `<platform>`. In a new empty folder under `.local/verify/` of your clone, outside any `node_modules` tree: download `SHASUMS256-<key platform>.txt`, its `.minisig` and `electron-v<ver>-<platform>.zip` from the release with `gh release download`; save the public key with `git fetch origin main && git show origin/main:build/keys/<key platform>.pub > <key platform>.pub`; verify the signature with `minisign -V -p <key platform>.pub -x SHASUMS256-<key platform>.txt.minisig -m SHASUMS256-<key platform>.txt` (run both in the download folder) and the zip's sha256 against that file; the trusted comment that minisign prints must be `erfana-engine <TAG> <key platform>`; if a check fails, stop and report BLOCKED, and do not run the binary; unzip; run the binary with `ELECTRON_RUN_AS_NODE=1 <binary> -p "JSON.stringify(process.versions)"`; then start it once without that variable (macOS/Windows: on the desktop; Linux: under `xvfb-run -a`) with `--version`, and once with a tiny main script that opens a `BrowserWindow` with a `<webview>` loading `about:blank` and quits after 5 s, and report the exit codes and any crash output. If your shell has no desktop (for example Windows session 0), give the owner both commands to run on the desktop, and ask for the output with the exit codes (in PowerShell, end each command with `| Out-Host; "exit $LASTEXITCODE"`). Report as a REPORT block with STATUS OK/BLOCKED, commit it as `build/reports/<key platform>-<TAG>-verify.md` with the steps in § 6 of your build prompt, but with this file name in steps 3 and 4, so that the build report stays as it is: on the `reports/…` branch if its pull request is still open, otherwise on a new branch `reports/<key platform>-<TAG>-verify` from `origin/main` with its own pull request, titled `docs: verify report <key platform> <TAG>` (use the same title for the commit).

## 4. Re-run

The owner sends the same prompt with one extra line at the top of the parameters. For a new `REV`, the owner also changes each place in the prompt that sets `REV`. Examples:

- `RESUME: run the script with --from test --no-upload (Windows -From test -NoUpload; if your shell has no desktop, the owner runs -Only test -NoUpload, see "Without a desktop" in § 5 of the prompt), read its result as BUILD.md § 5 "Read the rerun" says, then the checks on the finished build, then --only publish; ALLOW_TEST_FAILURES=1 is approved by the owner for: <test names>`
- `RESUME: series fixed in <commit>; REV is now <new REV>; git pull, then run again from part 1 of § 5 of your prompt`
- `RESUME: re-publish only: --only publish (the files are still the checked ones)`

The agent resumes in the same build root (never wiped) and pushes a new report commit on the same branch; a new `REV` is a new tag, so it gets its own report and branch. A merge during the builds, a changed series included, means a new `REV`, so all three platforms rebuild from part 1 of § 5 of the prompt (§ 1, "Merge freeze").

## 5. Promote

First, each build machine makes a second copy of its crash files ([BUILD.md § 8](BUILD.md#8-crash-files-read-a-crash-report)), and the owner moves it to a private place on another disk.

Then Erfana's own checks must pass while the release is still a pre-release. They run in `qodeca/erfana`, on a commit whose `electron-engine.lock.json` pins `<TAG>` for all three platforms ([UPDATE.md § 3](UPDATE.md#3-build-test-release) says how Erfana moves to a build):

1. **Browser tests:** 0 failed and 0 flaky in the CI workflow `E2E (Linux, xvfb)`. Use a run whose shards ran, for example a push to `develop`, and write down the number of tests: on a change of documents only, the workflow is green with 0 tests.
2. **Supply chain:** `node scripts/release-supply-chain.mjs --engine own --dry-run` ends with exit code 0. Its output must name `darwin-arm64`, `win32-x64` and `linux-x64`. The script checks the Linux files too since [qodeca/erfana#689](https://github.com/qodeca/erfana/pull/689) (2026-12-25), although Erfana does not ship for Linux: the owner decided that a check by hand (§ 3) is not enough. § 3 does not check the fuses (switches inside the Electron binary), and it does not compare the zip with the sha256 in Erfana's lock.
3. **Packaging:** a green dry run of the release workflow: `gh workflow run release.yml -R qodeca/erfana --ref <branch that pins TAG> -f dry-run=true`. The run waits for the owner's approval (`production-signing`), and then it signs and notarizes, but it uploads no release ([release.md](https://github.com/qodeca/erfana/blob/develop/docs/build/release.md), § Lessons 1).
4. **Select outline:** in Erfana, the outline stays on the element when its area scrolls (027-AC-002).
5. **Browser tests by hand:** a full run of `npm run test:e2e` on macOS and one on Windows, 0 failed, because Erfana's CI runs these tests only on Linux. The promotion waits for both (owner decision, 2026-12-25). Which failures can still count, and which test must run on Windows, is in check 4 of [027-FR-022](https://github.com/qodeca/erfana/blob/develop/specs/spec-t3-027-erfana-engine-ship-ready/requirements/02-requirements.md#final-build-fr-016-to-fr-020-fr-022). Write down the numbers of passed, failed and skipped tests, and the name of each failed or skipped test.

Write each result, and the owner's yes with its date, in `verification/results.md` of spec 027 in `qodeca/erfana` **before** the promotion, and save the full outputs in the same `verification/` folder. Nobody can repeat this later. Also save the output of `gh release view <TAG> -R qodeca/erfana-engine --json isPrerelease` while the checks run (`true`) and after the promotion (`false`). The checks are 027-AC-002, -020 and -021 in [its acceptance list](https://github.com/qodeca/erfana/blob/develop/specs/spec-t3-027-erfana-engine-ship-ready/requirements/03-acceptance.md). If a check fails or did not run, the release stays a pre-release, and a repair gets a new `REV`.

Only a dry run accepts a pre-release engine. A real Erfana release refuses it, so the promotion comes before the Erfana release. The source code in `qodeca/electron` is a separate decision of the owner ([remaining work](../docs/plans/2026-12-22-erfana-engine-remaining-work.md), item 6).

When all three platforms verify and these checks pass, the owner clears the pre-release flag: `gh release edit <TAG> -R qodeca/erfana-engine --prerelease=false`. Never delete a release asset; a bad build is superseded by a new `REV`.
