# erfana-engine – work left to unlock the Erfana browser

Date: 2026-12-22. Status (2026-12-28): `v46.0.0-beta.7-erfana.1` is built from commit `9b48437`, checked, signed and published as a pre-release for all 3 systems ([reports](../../build/reports)). Erfana runs only on this build since 2026-12-24 (qodeca/erfana#675, on its `develop` branch; no Erfana release has it yet). **The normal release is `v46.0.0-beta.8-erfana.1`** since 2026-12-28, after the engine's own proof and the owner's yes (#69), for all 3 systems ([reports](../../build/reports); see § The release `v46.0.0-beta.8-erfana.1`). Its source code is in `qodeca/electron` (#66). It did not wait for Erfana's checks (owner decision, 2026-12-28), and nobody had tested it inside the Erfana app then. `v46.0.0-beta.7-erfana.2` is dropped. Files, branches and issues named here are in `qodeca/erfana-engine`, unless the text says otherwise.

## In short

erfana-engine is our own build of Electron. It lets a web page sit inside Erfana's own window, so Erfana's menus, find bar and Select outline can appear over the page. With standard Electron, Erfana needed workarounds for that.

The engine builds and runs on macOS (Apple chips), Windows and Linux. **Erfana uses it now**, on the pre-release `v46.0.0-beta.7-erfana.1`: its `electron-engine.lock.json` pins the files of all 3 systems by sha256. Erfana's install script does not check the minisign signature, so check it by hand for each new build ([RELEASE.md](../../build/RELEASE.md) § 3). **The 6 items below were needed before the normal release. All 6 are done with `v46.0.0-beta.8-erfana.1`.**

**Version (owner decision, 2026-12-25):** the release is built on Electron `v46.0.0-beta.8`. This replaces the decision of 2026-12-22, which named beta.7, the newest one then. What stays: we ship the current Electron 46, not a later stable one. Our fixes apply to beta.8 (`tools/port-check.sh v46.0.0-beta.8`, PASS).

**When it is done:** all 6 items are finished, and one signed beta.8 build from the main branch is the normal release for all 3 systems.

## The release `v46.0.0-beta.8-erfana.1`

**Done:** it is the normal release since 2026-12-28, 19:58 UTC.

The order of work, the freeze and the owner's part are in [issue #59](https://github.com/qodeca/erfana-engine/issues/59). Each machine works from its own issues. Open work is tracked there, not in the sets below, which are the record of `v46.0.0-beta.7-erfana.1`.

| Step | macOS | Windows | Linux |
|---|---|---|---|
| Before the freeze | #56 (pull request), #27, #46, #60 | #54, #61 | #62, then #63 (last test) |
| Build, check, publish | #57 | #64 | #65 |
| After the builds | #66 (source code), #69 (proof and promotion) | – | – |

The Erfana project decides itself if and when it moves to the build and tests it: qodeca/erfana#703 and qodeca/erfana#704, which replace #67 and #68 (owner decision, 2026-12-26). This release does not wait for them (owner decision, 2026-12-28).

#16 holds the proof that dialogs close, for all 3 systems. Not part of this release: #70, a test build on Electron `main`.

**Decisions of the owner (2026-12-25):**
- The release is built on beta.8. The work goes up to the normal release. Until 2026-12-28 this included Erfana's own checks.
- The source code is published in `qodeca/electron` as part of this release.
- #27, #46 and #54 are solved before the freeze. #2, #19 and #40 are closed.
- Fix 15 also closes the dialog of a plain window that closes or is destroyed. Official Electron leaves it open on Linux and Windows; on macOS it closes it too ([result](../../research/dialog-check/README-macos.md)). This is accepted.
- ~~Erfana's browser tests must also pass by hand on Windows and macOS before the promotion.~~ Removed by the owner on 2026-12-28.
- The full screen patch may have 64 changed lines (fixes 11, 13 and 14), more than the 30 of 027-NFR-001.
- The engine tests and the checks on the finished build may run on the owner's own Mac screen.
- 027-AC-011 (the tests build from a fresh copy) is dropped.
- Erfana's supply-chain script must check the Linux engine files too.
- A build session may post its results in some issues: [SDLC.md](../../SDLC.md) § Untrusted input.

## What each item unlocks

| # | Work | Browser function it unlocks | Need to ship |
|---|---|---|---|
| 1 | Fix the Select outline | Select mode: the outline stays on the element when the page scrolls | Must |
| 2 | Full screen only after a click | A site's full-screen button works, but a page cannot go full screen by itself | Must |
| 3 | Find the cause of the "race20" failure (done on Linux) | None directly: an exit check of the test build failed. It did not belong to the phone and tablet touch fix | Must |
| 4 | Finish the engine tests (done: all planned tests are written) | Proof that our fixes work, for this build and every later one | Must |
| 5 | Keep the crash files of the final build, and prove once that they work (done on all 3 systems) | We can find the place in the code when Erfana crashes for a user | Must |
| 6 | Make and publish one final build | Erfana can ship with our engine | Must |

## Work per machine

There are 3 sets. The Mac takes the shared work, except the part that only the Linux machine can do. The numbers point to the details below.

### Set 1 – Mac: shared work and macOS

Shared work:
- [x] Fix the Select outline (1).
- [x] Write the patch for full screen only after a click (2). Tested on macOS on 2026-12-23: all 18 cases match Electron 44.9.3. The test build also needed fix 12, a correction of a wrong debug check for `<webview>`.
- [x] Write the test that checks that the outline moves when the page scrolls, together with the outline fix (1, 4).
- [x] Write the test for full screen only after a click, together with its patch (2). It fails without the patch and passes with it.
- [x] Merge the engine tests from Linux into the main branch (4).
- [x] Add one step to the macOS and Linux build scripts: pack the crash files and copy them out of the build folder (5).
- [x] Write in `build/BUILD.md` where the files are and how to read a crash report (5).
- [x] Before the release: run the full screen tests on the unlocked Mac (2). All passed on 2026-12-23.
- [x] Choose the `erfana.<n>` number of the final build and freeze the code (6). Done on 2026-12-24: `v46.0.0-beta.7-erfana.1`, commit `9b48437` (`erfana.0` was a trial build that was never published).
- [x] Publish the test build (6).
- [x] Check the published files of each system on another machine, with a short test start ([RELEASE.md](../../build/RELEASE.md) § 3). On 2026-12-24 the test start passed on all 3 systems, and the Linux and Windows files passed the check on the Mac (`-verify` reports in [`build/reports/`](../../build/reports)). On 2026-12-25 the macOS files passed the check on the Linux machine.
- [x] Move the second copy of the crash files of each system to a private place outside the build machine (5, [BUILD.md § 8](../../build/BUILD.md#8-crash-files-read-a-crash-report)). On 2026-12-24 each machine made and checked its zip, still on its own disk. The Windows zip was checked again on 2026-12-25; its sha256 is `c6af9a5b4b978ba83da25f48e2200af34c7e5c5aea6b339ef965e289632d377d`. Since 2026-12-28 the zips of all 3 systems are in the private project `qodeca/erfana-engine-crash-files`, not on another disk.
- [x] Name the accepted test failures of Windows and Linux (2 each) in the release notes ([RELEASE.md](../../build/RELEASE.md) § 2).
- Replaced by `v46.0.0-beta.8-erfana.1`: publish its source code in `qodeca/electron` (6). This was not done for `v46.0.0-beta.7-erfana.1`. The build only made the source tag `v46.0.0-beta.7-erfana.1` in `src/electron` of each build root, because `ERFANA_SOURCE_GIT` was not set. The source is the same on all 3, so one machine can push its tag. The owner decides if and from which machine. The source of `v46.0.0-beta.8-erfana.1` was published in this way on 2026-12-28 (#66).
- [x] Move Erfana to this build (6). Done on 2026-12-24 in qodeca/erfana#675. Its browser tests passed on Linux in its CI. On macOS, 1 test of the full run failed; it passed after a repair of the tests, and the full run was not repeated.
- [x] Run Erfana's browser tests on Windows with this build (6), the touch test in `browser-webview-defects.e2e.ts` included. Done on 2026-12-25 with 5 failures, results in #68. From now on, the Erfana project does this work: qodeca/erfana#704.
- Not part of this project since 2026-12-28 (owner decision): the rest of Erfana's checks, 027-AC-002, 027-AC-020 and 027-AC-021 of spec 027 in qodeca/erfana ([RELEASE.md § 5](../../build/RELEASE.md#5-promote)). Erfana's supply-chain check covers Linux since qodeca/erfana#689 (2026-12-25; #67, step 1b).
- Replaced by `v46.0.0-beta.8-erfana.1`, the normal release since 2026-12-28 (#69): after the owner's yes, make it the normal release (6). Erfana cannot release before this: its release check refuses an engine that is still a pre-release.

macOS only:
- [x] Build, check and sign the macOS version (6).
- [x] Check the finished build: full screen with and without a click (2), and one crash on purpose, read with the kept files (5).

### Set 2 – Windows

- [x] Add one step to the Windows build script: pack the crash files and copy them out of the build folder (5).
- [x] Build, check and sign the Windows version (6).
- [x] Check the finished build: full screen with and without a click (2), and one crash on purpose, read with the kept files (5).
- [x] Run G1 10 more times on the published build, for issue #40. Done on 2026-12-25: the `searchInPath` test passed in all 10 rounds. One other test timed out in 1 round (issue #54), and `:2151` failed in each round, because a normal window may not make a network share.
- [x] Check on Windows if a dialog stays open when its page is removed (issue #16). Done on 2026-12-25 with the published `erfana.1`: the dialog stayed in 12 of 12 cases (`alert` and `confirm`; `<webview>` removed, guest destroyed, host reloaded; 2 runs each). When the test app sent the event `-cancel-dialogs` at `destroyed`, which has the same effect as fix 15, the dialog closed in 12 of 12. Fix 15 itself was not in this build.
- Dropped on 2026-12-25: build `v46.0.0-beta.7-erfana.2` with fix 15 on Windows. Fix 15 comes with `v46.0.0-beta.8-erfana.1` (#64).

### Set 3 – Linux

Shared work that only this machine can do:
- [x] Upload the existing engine tests: 3 commits and 2 changed patch files (4).
- [x] Put the repairs of Electron's old test helpers into the repo (4). **These two come first, because the Mac needs them for item 1.**
- [x] Repair the 1 outline test that has a mistake of its own (4). With the outline fix of item 1 it passes: 16 of 16 on macOS.
- [x] Find the cause of the "race20" failure (3).
- [x] Run all tests of our own fixes on the finished code (1, 2, 4). 55 of 55 passed on `f704baf`; after it, the series changed only in 2 web tests, which passed too ([PORT-REPORT.md](../../series/PORT-REPORT.md), last section).

Linux only:
- [x] Remove the temporary test changes from the build folder (6).
- [x] Build, check and sign the Linux version (6).
- [x] Check the finished build: full screen with and without a click (2), and one crash on purpose, read with the kept files (5).

After the build (2026-12-25; details in the [Linux `-verify` report](../../build/reports/linux-x64-v46.0.0-beta.7-erfana.1-verify.md)):
- [x] Start the published build on Wayland, start `chromedriver` and `mksnapshot`, and run the G3 probe.
- [x] Find the cause of the 2 test failures outside G1 (engine issues #18 and #19, explained in [BUILD.md § 5](../../build/BUILD.md#5-test-gates)). #19 passes in some runs and fails in others, on official Electron too. The probable cause is timing (inferred, not proven). #18 shows a real difference: on our engine a `<webview>` in a hidden or unsized view attaches only when the view is visible.
- [x] Close the dialog of a page whose `<webview>` was removed (engine issue #16): fix 15, tested on Linux and macOS (2026-12-25). Windows has the same problem without the fix (Set 2); the fix was tested on Windows on 2026-12-28, with `v46.0.0-beta.8-erfana.1` (#16).
- Dropped on 2026-12-25: build `v46.0.0-beta.7-erfana.2` with fix 15 on all 3 systems. Fix 15 comes with `v46.0.0-beta.8-erfana.1` (#57, #64, #65). What the plan was: `erfana.1` does not have the fix. The owner decided on 2026-12-25 to fix the dialog before the normal release. Extra check for issue #16 on Windows and macOS, before the publish step:
  - The two specs "with an open JavaScript dialog" in `spec/webview.spec.ts` (part of G1) pass. They use a stand-in for the dialog, so real dialogs need their own check.
  - Real dialogs: the test app of 2026-12-25 is not in the repository, so make a small one. Open `alert()` and `confirm()` in the page of a `<webview>`. With the dialog open, remove the `<webview>`, call `guest.destroy()`, or reload the host page; do each case 2 times. Count the visible dialog windows of the app before, and 1.5 s after (on Windows: window class `#32770`). Pass: the dialog is open before and closed after in all 12 cases, and the app sends no `-cancel-dialogs` itself.

### Who waits for whom

1. Linux uploads the tests and the helper repairs (done). At the same time, the Mac starts item 2, and Windows adds its step for the crash files (5).
2. The Mac finishes the shared fixes. Linux finds the cause of "race20" and runs all engine tests.
3. The Mac freezes the code. All 3 machines build, and each one checks full screen and the crash files on its finished build.
4. The Mac publishes the test build. (Until 2026-12-28, step 5 waited for Erfana's own checks on it.)
5. The owner approves, and the test build becomes the normal release.

## The work in detail

### 1. Fix the Select outline
- **Problem:** for an ordinary page element, the outline can be drawn relative to the whole page, not to the area that scrolls. Then it does not move with the element, and it is not cut off at the edge of that area.
- **Evidence:** 11 of 13 tests of this patch crash in the test build. Before the fix, all 11 crashed because of this bug, after the mistake in 1 of the tests was repaired (item 4). Nobody has seen the wrong outline in Erfana itself yet.
- **Where:** `series/chromium/feat_overlay_persistent_outline.patch`.
- **Confirmed on the Mac (2026-12-23):** 11 of 13 tests crash before the fix, 10 because of this bug. An ordinary element has no paint position of its own.
- **Fix, as Linux proposed (done):** Chromium keeps the paint position of every outlined element, as it already does for the tap highlight. All 13 tests and 3 new ones pass on macOS, together with the test repair from Linux (item 4).
- **Shown in a test app, not in Erfana:** `surface-embed-pr54314/fixes/4-select-outline-layer/plain-element/` has pictures from before and after.
- **Done when:** all 13 tests and the new scroll test (item 4) pass. (Until 2026-12-28, the outline also had to follow an element in a scrolling area in Erfana, 027-AC-002. The owner removed this: it tests Erfana.)

### 2. Full screen only after a click
- **Problem:** stock Electron 46 blocks a site's full-screen button unless the app also lets pages go full screen with no click. Erfana allowed that until 2026-12-24. With this build it refuses `automatic-fullscreen` again (qodeca/erfana#675).
- **Cause (measured on macOS):** not the permission. Chromium 160 refuses full screen when the page's view has no keyboard focus, also right after a click. With focus, the button works on stock Electron 46 too. The clicks in this test were synthetic; a real mouse click may give the view the focus.
- **Where:** engine issue #1. The patch is `series/electron/erfana-fix-11-fullscreen-after-click.diff`; the probe and its results are in `research/fullscreen-activation/`.
- **Owner's decision (2026-12-23):** keep the patch, although it turns a Chromium safety check off for every page. README.md and the release notes name the risk.
- **Limit (fix 14, tested on all 3 systems):** a page is refused when its window is not the active one, also just after a click, while the app's permission check refuses `automatic-fullscreen`. Erfana's check refuses it since 2026-12-24, so fix 14 now applies in Erfana too, as 027-FR-021 of its spec 027 asks.
- **Checked together with this patch (done):** on Linux, the Escape key at random did not leave full screen (engine issue #26). Cause: the outer page also asks for full screen (fix 6), and that request could arrive after Escape. Fixes 10, 11 and 12 did not repair it (3 of 30 runs failed). Fix 13 refuses the late request: 30 of 30 runs pass on Linux (2026-12-23). On a macOS Testing build both new tests pass in 5 of 5 runs and the Escape test in 30 of 30. The two tests of fix 13 are in the test step of the Windows build of `v46.0.0-beta.7-erfana.1`, and they passed there.
- **Done when:** the button works after a click, a page that asks without a click is refused, and a new engine test checks both.

### 3. Find the cause of the "race20" failure
- **Problem:** this repeated test logged `Check failed: !errors.` in all 12 runs that finished.
- **Cause:** a stock Electron helper, `NetworkHintsHandlerImpl`, kept a direct pointer to the browser context (the data of a session). When the app exits, the context can be deleted before the helper. The touch fix is not the cause: a small app with two `<webview>` pages and no touch emulation failed in the same way.
- **Fix:** `series/electron/erfana-fix-10-network-hints-browser-context.diff`. The pointer now empties itself when the context is deleted.
- **Proof (Linux, 2026-12-23):** with simulated mouse clicks, the small app failed in 4 of 8 runs before the fix and in 0 of 24 runs after it. Without clicks it did not fail. The unchanged `race20.sh` had 0 failed runs of 20.
- **Test in the repo:** `surface-embed-pr54314/fixes/5-touch-emulation-scope/probe/race20.sh`. On a Testing build without fix 10 it stopped in its first run; the failure depends on timing, so it can need more runs. You start it by hand; it is not part of a build check. The full cause is in the README of the touch fix, § 9.6.

### 4. Finish the engine tests

All planned tests are written.

| Our fix | Test today |
|---|---|
| Page size, keyboard focus | In the repo; they pass on Linux |
| Select outline | 16 tests in the repo; all pass on macOS. 3 of them check scrolling and the paint position. One more test is in the repo and passes on Linux; it checks setting, replacing and clearing outlines, not scrolling |
| Touch in phone mode | Two tests in the repo; they pass on Linux |
| Page closes when Erfana reloads | In the repo |
| Embedded pages in phone mode | In the repo |
| Full screen after a click | One spec file in the repo, with 6 tests |
| Full screen, 2 older fixes | One has a test in Electron's `spec/webview.spec.ts`. Erfana's browser tests cover the other |

- **Upload:** done in pull request #17, with the helper repairs. On 2026-12-23 the Linux build folder was compared with `main`: the branch `test/e4-series-tests` (head `9cddcb2`) is part of `main`, and every line that the uncommitted test changes and helper repairs added is in `series/`. No test change exists only on Linux. The new tests have run on macOS. The new spec files also ran on Windows in the build checks of the final build. The gtests, the web tests and the specs of fix 9 did not.
- **Repair:**
  - Done: the repairs of Electron's old test helpers are in `series/chromium/testing/`. They now compile on macOS too.
  - Done: the outline test `NodeInASameProcessIframe` had a mistake: it had no frame for its inner page. It now has one, and it passes with the scroll fix of item 1.
- **Write new:** `inspector_persistent_outline_scroll_test.cc` is done. `spec/erfana-fullscreen-activation.spec.ts` is done: it fails without fix 11 and passes with it (item 2).
- **Not needed:** new engine tests for the 2 older full screen fixes.
- **Done when:** all of this is on the main branch, the tests can be built from a fresh copy of the repo, and all tests of our own fixes pass on Linux. The build of the tests from a fresh copy is not shown on Linux: it was stopped at 31,763 of 52,666 steps, because the owner dropped this point before the code freeze.

### 5. Keep the crash files of the final build
- **Problem:** a crash report holds only numbers. The crash files turn these numbers into a place in the code. They must come from the same build. Our releases do not hold them.
- **What we have:** all 3 build scripts pack and keep the files (`build/BUILD.md` § 8). On macOS a crash on purpose of the beta.6 build was read with them and names the function. On 2026-12-24 each machine kept the files inside the full build of `v46.0.0-beta.7-erfana.1`, crashed the finished build once on purpose, and read the function name in the report.
- **Work, and nothing more:**
  1. **Keep:** after the build, the build script packs the files and copies them to a folder for that version, outside the build folder. Each machine keeps the files of its own system.
  2. **Prove:** each machine crashes its finished build once on purpose and reads the report with the kept files.
  3. **Write down:** `build/BUILD.md` gets a few lines: where the files are, and the exact command that reads a report.
- **Not included:** collecting or sending crash reports from Erfana, a server, a public download, and files for older builds.
- **Limits:** a user must send us the report by hand. The crash files are safe from a broken disk only when the second copy is in the private project `qodeca/erfana-engine-crash-files`.
- **Done when:** on each of the 3 systems, the report of the test crash shows the name of the function that crashed.

### 6. Make and publish one final build
- **Problem (before 2026-12-24):** the systems used different builds: `erfana.2` on macOS, `erfana.1` on Windows and Linux. The macOS build also came from a commit that is not on the main branch, so Erfana's release check refused it.
- **Now:** all 3 systems have `v46.0.0-beta.7-erfana.1` from the same commit of the main branch. What is left is in the status at the top.
- **Work:**
  - Build 46.0.0-beta.7 on all 3 systems from the main branch.
  - Start on Linux from a source folder without the temporary test changes.
  - Run the build checks on each system. Sign the files.
  - Keep the crash files and do the crash check (item 5) before the publishing.
  - Publish it as a test build, with its source code in `qodeca/electron`. The owner then approves it as the normal release. (Until 2026-12-28, Erfana's checks had to pass first.)
- **Done when:** all 3 systems have the same version, and the build checks pass on each.

## Risks

- **We ship a beta.** Bugs and security holes that Electron fixes later stay with users until we make a new build. After the first release, compare our version with the newest Electron 46 before each Erfana release.
- **The main part of the engine is an unfinished Electron change** (electron/electron #54314, a draft with no update since 24 September 2026). We must fix its bugs and move it to new versions ourselves.
- **Item 3 rests on reports from the Linux machine.** Nobody has repeated that test. The outline and touch tests ran on the Mac too.

## Small cleanup

- Engine issue #2 (embedded pages in phone and tablet mode) was closed on 2026-12-25. The size is fixed. An embedded page still reports the pixel ratio of the real display, and the owner accepted that.
