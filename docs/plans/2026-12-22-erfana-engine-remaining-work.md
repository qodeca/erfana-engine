# erfana-engine – work left to unlock the Erfana browser

Date: 2026-12-22. Status: item 4 is partly done (pull request #17), and so is item 5 (the Windows build step); the other items have not started. Files, branches and issues named here are in `qodeca/erfana-engine`, unless the text says otherwise.

## In short

erfana-engine is our own build of Electron. It lets a web page sit inside Erfana's own window, so Erfana's menus, find bar and Select outline can appear over the page. With standard Electron, Erfana needs workarounds for that.

The engine builds and runs on macOS (Apple chips), Windows and Linux. **Erfana can start to integrate it now**, on the beta.6 test builds: Erfana's Linux tests already run on them. **The 6 items below are needed before we ship it to users.**

**Version (owner decision, 2026-12-22):** we integrate and ship the current Electron 46, not a later stable one. The newest is 46.0.0-beta.7. Our fixes apply to it without changes (`tools/port-check.sh v46.0.0-beta.7`, PASS).

**When it is done:** all 6 items are finished, and one signed beta.7 build from the main branch is the normal release for all 3 systems.

## What each item unlocks

| # | Work | Browser function it unlocks | Need to ship |
|---|---|---|---|
| 1 | Fix the Select outline | Select mode: the outline stays on the element when the page scrolls | Must |
| 2 | Full screen only after a click | A site's full-screen button works, but a page cannot go full screen by itself | Must |
| 3 | Find the cause of the "race20" failure (done on Linux) | None directly: an exit check of the test build failed. It did not belong to the phone and tablet touch fix | Must |
| 4 | Finish the engine tests: write one new test (the others are written, and the repair of one outline test is done) | Proof that our fixes work, for this build and every later one | Must |
| 5 | Keep the crash files of the final build, and prove once that they work | We can find the place in the code when Erfana crashes for a user | Must |
| 6 | Make and publish one final build | Erfana can ship with our engine | Must |

## Work per machine

There are 3 sets. The Mac takes the shared work, except the part that only the Linux machine can do. The numbers point to the details below.

### Set 1 – Mac: shared work and macOS

Shared work:
- [ ] Fix the Select outline (1).
- [ ] Write the patch for full screen only after a click (2).
- [ ] Write the test that checks that the outline moves when the page scrolls, together with the outline fix (1, 4).
- [ ] Write the test for full screen only after a click, together with its patch (2).
- [x] Merge the engine tests from Linux into the main branch (4).
- [ ] Add one step to the macOS and Linux build scripts: pack the crash files and copy them out of the build folder (5).
- [ ] Write in `build/BUILD.md` where the files are and how to read a crash report (5).
- [ ] Choose the `erfana.<n>` number of the final build and freeze the code (6).
- [ ] Publish the test build with its source code. After Erfana's checks and the owner's yes, make it the normal release (6).

macOS only:
- [ ] Build, check and sign the macOS version (6).
- [ ] Check the finished build: full screen with and without a click (2), and one crash on purpose, read with the kept files (5).

### Set 2 – Windows

- [x] Add one step to the Windows build script: pack the crash files and copy them out of the build folder (5).
- [ ] Build, check and sign the Windows version (6).
- [ ] Check the finished build: full screen with and without a click (2), and one crash on purpose, read with the kept files (5).

### Set 3 – Linux

Shared work that only this machine can do:
- [x] Upload the existing engine tests: 3 commits and 2 changed patch files (4).
- [x] Put the repairs of Electron's old test helpers into the repo (4). **These two come first, because the Mac needs them for item 1.**
- [x] Repair the 1 outline test that has a mistake of its own (4). It now stops at the bug of item 1.
- [x] Find the cause of the "race20" failure (3).
- [ ] Run all tests of our own fixes on the finished code (1, 2, 4).

Linux only:
- [ ] Remove the temporary test changes from the build folder (6).
- [ ] Build, check and sign the Linux version (6).
- [ ] Check the finished build: full screen with and without a click (2), and one crash on purpose, read with the kept files (5).

### Who waits for whom

1. Linux uploads the tests and the helper repairs (done). At the same time, the Mac starts item 2, and Windows adds its step for the crash files (5).
2. The Mac finishes the shared fixes. Linux finds the cause of "race20" and runs all engine tests.
3. The Mac freezes the code. All 3 machines build, and each one checks full screen and the crash files on its finished build.
4. The Mac publishes the test build. Erfana runs its own checks on it.
5. The owner approves, and the test build becomes the normal release.

## The work in detail

### 1. Fix the Select outline
- **Problem:** for an ordinary page element, the outline can be drawn relative to the whole page, not to the area that scrolls. Then it does not move with the element, and it is not cut off at the edge of that area.
- **Evidence:** 11 of 13 tests of this patch crash in the test build. All 11 now crash because of this bug; the mistake in 1 of the tests is repaired (item 4). Nobody has seen the wrong outline in Erfana itself yet.
- **Where:** `series/chromium/feat_overlay_persistent_outline.patch`.
- **Fix that Linux proposed:** make Chromium keep the paint position of every outlined element, as it already does for the tap highlight.
- **Done when:** all 13 tests and the new scroll test (item 4) pass, and the outline follows an element in a scrolling area in Erfana.

### 2. Full screen only after a click
- **Problem:** Electron 46 blocks a site's full-screen button unless Erfana also lets pages go full screen with no click. Erfana allows that today, and the owner accepted it for now.
- **Where:** engine issue #1. No patch exists yet.
- **Check together with this patch:** on Linux, the Escape key at random does not leave full screen (6 of 30 test runs on our build, 0 of 32 on official Electron). The cause is not proven (engine issue #26).
- **Done when:** the button works after a click, a page that asks without a click is refused, and a new engine test checks both.

### 3. Find the cause of the "race20" failure
- **Problem:** this repeated test logged `Check failed: !errors.` in all 12 runs that finished.
- **Cause:** a stock Electron helper, `NetworkHintsHandlerImpl`, kept a direct pointer to the browser context (the data of a session). When the app exits, the context can be deleted before the helper. The touch fix is not the cause: a small app with two `<webview>` pages and no touch emulation failed in the same way.
- **Fix:** `series/electron/erfana-fix-10-network-hints-browser-context.diff`. The pointer now empties itself when the context is deleted.
- **Proof (Linux, 2026-12-23):** with simulated mouse clicks, the small app failed in 4 of 8 runs before the fix and in 0 of 24 runs after it. Without clicks it did not fail. The unchanged `race20.sh` had 0 failed runs of 20.
- **Limit:** the test and the small app exist only on the Linux machine, so no test in the repo catches this bug if it comes back.

### 4. Finish the engine tests

Most tests are written and on the main branch. What is left: write one new test.

| Our fix | Test today |
|---|---|
| Page size, keyboard focus | In the repo; they pass on Linux |
| Select outline | 13 tests in the repo, and 11 of them crash (see item 1). One more test is in the repo and passes on Linux; it checks setting, replacing and clearing outlines, not scrolling |
| Touch in phone mode | Two tests in the repo; they pass on Linux |
| Page closes when Erfana reloads | In the repo |
| Embedded pages in phone mode | In the repo |
| Full screen, 2 older fixes | One has a test in Electron's `spec/webview.spec.ts`. Erfana's browser tests cover the other |

- **Upload:** done in pull request #17, with the helper repairs. The new tests have not run on macOS or Windows yet; they first run there in the build checks of the final build (item 6).
- **Repair:**
  - Done: the repairs of Electron's old test helpers are in `series/chromium/testing/`.
  - Done: the outline test `NodeInASameProcessIframe` had a mistake: it had no frame for its inner page. It now has one, and it stops at the bug of item 1, like the other 10.
- **Write new:** one test that checks that the outline moves with its element when the page scrolls. The test for full screen after a click belongs to item 2.
- **Not needed:** new engine tests for the 2 older full screen fixes.
- **Done when:** all of this is on the main branch, the tests can be built from a fresh copy of the repo, and all tests of our own fixes pass on Linux.

### 5. Keep the crash files of the final build
- **Problem:** a crash report holds only numbers. The crash files turn these numbers into a place in the code. They must come from the same build. Our releases do not hold them. Only the Windows build script keeps them so far.
- **What we have:** the macOS build already makes these files (`out/Release/breakpad_symbols`, 2.1 GB before packing). Electron has a script that packs them, `script/zip-symbols.py`. On macOS and Linux we have not run it. On Windows, the `symbols` step of `build/build-windows.ps1` now keeps them, and a test crash of beta.6 was read with the kept files. Nobody has checked the Linux build folder yet.
- **Work, and nothing more:**
  1. **Keep:** after the build, the build script packs the files and copies them to a folder for that version, outside the build folder. Each machine keeps the files of its own system.
  2. **Prove:** each machine crashes its finished build once on purpose and reads the report with the kept files.
  3. **Write down:** `build/BUILD.md` gets a few lines: where the files are, and the exact command that reads a report.
- **Not included:** collecting or sending crash reports from Erfana, a server, a public download, and files for older builds.
- **Limits:** a user must send us the report by hand. There is one copy per system, so a broken disk loses it.
- **Done when:** on each of the 3 systems, the report of the test crash shows the name of the function that crashed.

### 6. Make and publish one final build
- **Problem:** the systems use different builds today: `erfana.2` on macOS, `erfana.1` on Windows and Linux. The macOS build also comes from a commit that is not on the main branch, so Erfana's release check refuses it.
- **Work:**
  - Build 46.0.0-beta.7 on all 3 systems from the main branch.
  - Start on Linux from a source folder without the temporary test changes.
  - Run the build checks on each system. Sign the files.
  - Keep the crash files and do the crash check (item 5) before the publishing.
  - Publish it as a test build, with its source code in `qodeca/electron`. When Erfana's checks pass on it, the owner approves it as the normal release.
- **Done when:** all 3 systems have the same version, and the build checks and Erfana's checks pass on each.

## Risks

- **The Mac has no engine test build yet.** The outline fix (1) needs one, or Linux must run its tests after each change.
- **We ship a beta.** Bugs and security holes that Electron fixes later stay with users until we make a new build. After the first release, compare our version with the newest Electron 46 before each Erfana release.
- **The main part of the engine is an unfinished Electron change** (electron/electron #54314, a draft with no update since 24 September 2026). We must fix its bugs and move it to new versions ourselves.
- **Items 1, 3 and 4 rest on reports from the Linux machine.** Nobody has repeated those tests.

## Small cleanup

- Engine issue #2 (embedded pages shrink in phone and tablet mode) can be closed. The fix is in the engine, and its tests passed on all 3 systems.
