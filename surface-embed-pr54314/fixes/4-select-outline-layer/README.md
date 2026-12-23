# Fix 4 – a Select outline that Chromium draws, glued to the element

**Date:** 2026-12-17 · **For:** the owner of Erfana · **Decision behind it:** Erfana #530, D5
**Target:** Chromium 155.0.8046.0 as checked out for Electron PR #54314 (`aa9ec29b8326`)
**Status:** **compiled and measured** on 2026-12-17 (local testing build of Electron PR #54314, Chromium 155, macOS arm64). The product code compiled with **no changes**; the unit-test file needed one compile fix (§ 13). The lag measurement passed: the new outline was off in **0 of 2,218** in-app captures across 9 scenarios × 2 modes. Real-screen captures are still pending (the screen was locked). Unit and protocol tests not run (§ 12). Sections 1–11 below are the original write-up, kept as written; § 12 has the results.

## 1. Summary in plain words

**What this is.** Today the Select-mode outline is drawn by Erfana on top of the page, so when the page scrolls the outline arrives one frame late. You decided the outline must be drawn by Chromium itself, so it moves with the element in the very same frame, while the page sees nothing new (no new elements, styles or events). This folder holds that Chromium change, ready to compile.

**Result in one line.** The change is written, with tests and a measuring tool, and the patch applies cleanly to a copy of the original files – but **it has not been compiled or run**, so everything below is unproven until the build.

**How it works, in one paragraph.** Chromium keeps, for every element, a record of what moves and clips it (which scroll area it is in, which transforms apply). The compositor – the part of Chromium that puts finished pictures on screen and does the scrolling – uses that record to move content without asking the page. The change paints the outline *with the element's own record*. So whatever moves the element moves the outline in the same step. The outline is only paint: it is not an element, has no style, takes no clicks, and the page cannot detect it.

**What Erfana gets.** Three new commands on the debugging channel Erfana already uses (CDP, the Chrome DevTools Protocol): show or move an outline, clear it, and hide all outlines for a screenshot. Several outlines at once (hover and selected), in Erfana's colours, with an optional painted "…" bubble.

| Question | Answer |
|---|---|
| Does it stay glued while scrolling? | By design yes, in every kind of scrolling. **To be proven** by the measurement in § 8 |
| Does it add anything to the page? | No – no element, no style, no event, no hit target. A unit test checks this |
| Hover and selected at the same time? | Yes – each outline has a name (`hover`, `selected`); up to 32 |
| Erfana's look (#7680FF line, violet fill)? | Yes – colours, width and fill are parameters |
| The "…" bubble? | Chromium can **paint** it, glued. The **click** stays with Erfana's mouse router, as today (§ 5) |
| Pages inside frames? | Yes, both kinds (§ 6) |
| Screenshots? | The outline is in the picture, so Erfana hides it first – one command (§ 4) |
| How big is the change? | About 775 lines of product code and 500 lines of tests (§ 2) – more than the 200–350 estimated, see below |

**Why it is bigger than estimated.** The estimate was for the drawing alone. The total also has the protocol text (79 lines), the bubble, the constant-width line under zoom, the safety checks, and comments. The drawing core is about 250 lines.

**One design change from the proposal.** The proposal was "a second overlay layer with the element's state". I paint the outline as ordinary drawing commands in the element's state instead of making a separate layer. The glue guarantee is the same (it comes from the element's state, not from the layer), and it needs no layer bookkeeping. Chromium then decides whether the outline shares a layer with the content or gets its own. Chromium's own tap highlight (`LinkHighlightImpl`) is the model I followed for the state; it does use a separate layer, and switching to that is a small follow-up (about 80 lines) if the measurement shows a cost when the hover outline changes often.

## 2. What is in this folder

| Path | What it is |
|---|---|
| `4-select-outline-layer.patch` | The Chromium change. Apply from the Chromium `src` root: `git apply 4-select-outline-layer.patch` |
| `src/` | The changed and new files, at their real paths |
| `orig/` | Untouched copies of the four changed files, as the patch base |
| `electron/patches/chromium/feat_overlay_persistent_outline.patch` | The same change in Electron's patch format (mail header + diff) |
| `electron/patches/chromium/.patches.addition` | The line to append to `electron/patches/chromium/.patches` |
| `erfana-glue/selectOutline.sketch.ts` | Sketch of how Erfana's main process calls the commands. Not compiled |
| `measure/` | The test page and the tool that measures the lag (§ 8). Not run |

Lines added (nothing is removed):

| File | Lines | New? |
|---|---|---|
| `third_party/blink/public/devtools_protocol/domains/Overlay.pdl` | 79 | changed |
| `third_party/blink/renderer/core/inspector/inspector_overlay_agent.h` | 20 | changed |
| `third_party/blink/renderer/core/inspector/inspector_overlay_agent.cc` | 131 | changed |
| `third_party/blink/renderer/core/inspector/build.gni` | 3 | changed |
| `third_party/blink/renderer/core/inspector/inspector_persistent_outline.h` | 156 | new |
| `third_party/blink/renderer/core/inspector/inspector_persistent_outline.cc` | 386 | new |
| `third_party/blink/renderer/core/inspector/inspector_persistent_outline_test.cc` | 355 | new (unit tests) |
| `third_party/blink/web_tests/inspector-protocol/overlay/overlay-persistent-outline.js` | 103 | new (protocol test) |
| `third_party/blink/web_tests/inspector-protocol/overlay/overlay-persistent-outline-expected.txt` | 41 | new (expected output, hand-written) |

**Evidence that the patch is well-formed** (the only check possible without building):

- `git apply --check` of both patch files in a scratch copy of the original files – passed, and the result is byte-identical to `src/`.
- The four originals in `orig/` were compared with the checkout after the work – identical, so the base is current.
- `node --check measure/main.js` – passed (syntax only).

## 3. The design, in technical terms

Terms: a **property tree state** is the element's transform + clip + effect nodes; a **paint chunk** is a run of drawing commands that share one state; the **compositor** turns chunks into layers and moves them.

- **Where it paints.** `InspectorOverlayAgent::PaintOverlay()` runs after the frame's contents are painted (`LocalFrameView`, "Devtools overlays … after other paintings"). It now first calls `InspectorPersistentOutlines::Paint()`, then the existing DevTools overlay, so DevTools' own highlight stays on top.
- **With which state.** For each `FragmentData` of the node: `fragment.LocalBorderBoxProperties()` – the node's own transform (which includes every scroll translation above it) and clip – with the effect replaced by the **root effect**. Root effect means the node's opacity, filters and blend modes do not fade or blur the outline. This is the same combination `LinkHighlightImpl::Paint()` uses.
- **Why that is 0 frames.** The outline's chunk has the same transform node as the node's content. If the scroller is composited, the compositor thread moves both with one scroll offset in one frame. If it is not, the main thread repaints both in one paint. There is no path where one is updated without the other.
- **What is drawn.** `DrawingRecorder` display items (type `kFrameOverlay`, own `DisplayItemClient` per outline – no new display item type): the fill over each box, a ring for the line (`FillDRRect`), and optionally the bubble (a square and three dots). Rects come from `LayoutObject::CollectOutlineRectsAndAdvance()`, so an inline element broken over lines gets one ring per line, and multi-column fragments each get theirs.
- **Constant line width.** Lengths are device-independent pixels *on screen*. The painter divides by the scale between the node's space and the screen (`GeometryMapper::SourceToDestinationProjection` to the root), so 2 px stays 2 px under page zoom, pinch zoom, device emulation and `transform: scale()`. The line follows a rotated element exactly.
- **No effect on the page.** Display items carry no hit-test data, no DOM node, no accessibility node. The overlay page (the hidden document DevTools uses for its highlight) is not created, and `Overlay.enable` is not needed – that matters because `Overlay.enable` switches the page's input to unbuffered mode.

### Following changes (invalidation)

`InspectorOverlayAgent::UpdatePrePaint()` already runs in every rendering update, right after Chromium has recomputed positions (`LocalFrameView::RunPrePaintLifecyclePhase`). There each outline re-reads its rects and compares them with the last ones.

| What happens to the element | What the outline does |
|---|---|
| Scrolled, in any scroller | Nothing to do – same rects, the scroll node moved. No repaint |
| Moved or resized by layout, or its style changed its box | Rects differ → the outline's drawing is invalidated and repainted in the same update |
| A transform animation on it or an ancestor | Compositor animation: moves with it, no repaint. Main-thread animation: repainted with it |
| `display: none`, or no box (`display: contents`) | Paints nothing; the entry is kept and the outline returns when the box does |
| Removed from the document | Paints nothing. When the node is garbage-collected the entry is dropped |
| Its frame is throttled (off-screen frame) or it is inside a locked `content-visibility` subtree | Paints nothing (the data there is stale; the content is not painted either) |
| The page navigates, or the debugger detaches | All outlines are dropped (`disable()` runs on detach). Not restored after navigation – Erfana re-sends |

## 4. The commands

All four are `experimental` in the Overlay domain.

**`Overlay.setPersistentOutline`** – show an outline, or move/restyle the one with the same id.

```json
{
  "outlineId": "selected",
  "backendNodeId": 42,
  "style":  { "color": {"r":118,"g":128,"b":255,"a":1}, "width": 2,
              "fillColor": {"r":160,"g":168,"b":255,"a":0.2}, "inset": false },
  "bubble": { "offsetX": 102, "offsetY": -22, "size": 20,
              "color": {"r":118,"g":128,"b":255,"a":1}, "dotColor": {"r":255,"g":255,"b":255,"a":1} }
}
```

| Parameter | Meaning |
|---|---|
| `outlineId` | A name chosen by the caller. Erfana uses `hover` and `selected`. Outlines paint in the order they were first set |
| `nodeId` / `backendNodeId` / `objectId` | The element – one of the three, as in `Overlay.highlightNode` |
| `style.color`, `style.width` | The line. Default: no line, width 2. Drawn just outside the box, as Erfana's band is |
| `style.fillColor` | The fill over the box. Default: none (pass none in forced colours) |
| `style.inset` | Draw the line inside the box edge instead. Default: false |
| `bubble` | Optional painted badge, § 5 |

Errors: empty `outlineId`; no node given; node not found; node belongs to another page or another process's frame tree; more than 32 outlines.

**`Overlay.clearPersistentOutlines`** `{ outlineId? }` – remove one, or all when no id is given.

**`Overlay.setPersistentOutlinesHidden`** `{ hidden }` – stop or resume painting without forgetting the outlines. For screenshots: the outline is in `capturePage` and `Page.captureScreenshot` pictures (it is part of the page's picture, like the engine outline today), so Erfana hides first. The command returns before the next frame is drawn, so the capture still has to wait for a frame – the same wait Erfana already has for the engine outline.

**`Overlay.getPersistentOutlinesForTest`** – returns each outline's id and rects, for the protocol test.

How Erfana calls them from main: `erfana-glue/selectOutline.sketch.ts`. Three new entries are needed in Erfana's CDP allow-list (`cdpAllowList.ts`), with colours and width pinned as `Overlay.highlightQuad` is today. On stock Electron the command does not exist; the sketch returns `false` so the caller keeps today's band.

## 5. The "…" bubble – paint in Chromium, click in Erfana

- **Chromium can paint it**, glued like the outline: a square in the line colour with three dots. It is paint only.
- **The click stays in Erfana.** A painted bubble cannot take a click without Chromium intercepting page input, which is exactly what you ruled out. Erfana's mouse router already takes the press on the bubble before the page sees it (`pickMouse.ts`), so nothing changes there.
- **Erfana still chooses the corner.** The shared placement rule ("top-right first, another corner when clipped, always inside the visible page") depends on what is visible, so it stays in Erfana. Erfana sends the bubble's offset from the element's top-left corner; Chromium keeps it there. When scrolling changes the best corner, Erfana sends the new offset.
- **One limit to know.** The bubble is clipped like the element: if the element sits at the very edge of a scroll area, a bubble placed outside the box on that side is cut off. The placement rule would need to count the scroll area's edge as "clipped". Until that is decided the bubble can stay host-drawn while the outline moves to Chromium – the two are independent.

## 6. Frames

| Case | Behaviour |
|---|---|
| Element in a same-process frame | Works with the page's own session. The outline uses the frame's scroll and clip, so it scrolls with the frame's content and is cut at the frame's edge. Covered by a unit test |
| Element in an out-of-process frame (a frame from another site) | The frame has its own debugging target and session. Erfana sends the command on **that** session with the node id from that session – as it does for `Overlay.highlightQuad` today. The frame's own renderer paints the outline into the frame's picture, so it is glued to the frame's content, and the whole frame moves with the parent page as one picture |
| Wrong session for the node | Refused with an error ("Node does not belong to a frame of this target") rather than silently drawing nothing |
| Guest page of a `<webview>` (Surface Embed) | The guest is its own page; the debugger is attached to the guest, so this is the plain case |

## 7. Tests written

**Unit tests** (`inspector_persistent_outline_test.cc`, 13 tests, run in `blink_unittests`). They paint the outlines and inspect what was recorded:

| Test | What it proves |
|---|---|
| `UsesTheNodesScrollAndClipNodes` | The outline's transform node **is** the scroller's scroll translation, its clip is the scroller's clip, its effect is the root |
| `ScrollingDoesNotChangeWhatIsPainted` | After scrolling, nothing needs repainting |
| `LayoutChangeInvalidates` | A resized element gets a resized outline and a repaint is requested |
| `AddsNothingToThePage` | The document's HTML is unchanged, and `elementFromPoint` still returns the element under the fill, the line and the bubble |
| `NodeWithoutABoxPaintsNothing` | `display: none` and removal paint nothing; the outline returns with the box |
| `HiddenPaintsNothingAndComesBack`, `SeveralOutlinesAndReplaceById`, `CapsTheNumberOfOutlines` | Hide, several outlines, replace by id, the cap of 32 |
| `IgnoresTheNodesEffects` | Opacity and blur on the element do not touch the outline |
| `LineWidthIsConstantOnScreen`, `InsetLineStaysInsideTheBox` | Line width under `scale(2)`; the inset option |
| `InlineElementOverTwoLines`, `NodeInASameProcessIframe` | One ring per line; frames |

**Protocol test** (`inspector-protocol/overlay/overlay-persistent-outline.js`): the commands end to end without `Overlay.enable` – errors, two outlines, scroll, `hideHighlight` leaves them, move by id, layout change, hide/show, `display: none`, removal, clear – and that the page's HTML, element count and hit tests are unchanged.

How to run once built (from the Chromium `src` root; commands not run):

```
autoninja -C out/Testing blink_unittests
out/Testing/blink_unittests --gtest_filter='InspectorPersistentOutlineTest.*'
autoninja -C out/Testing blink_tests
third_party/blink/tools/run_web_tests.py -t Testing inspector-protocol/overlay/overlay-persistent-outline.js
```

## 8. Measurement plan – proving 0 frames of lag

Same method as the Surface Embed spike (`.local/browser-tab-direction/surface-embed-macos-test.md`): capture the window many times while the page moves – `screencapture -x -o -l<window id>` for what the screen shows, `webContents.capturePage()` for every compositor frame – and count the captures where the mark is not where it should be ("off in N of M captures").

**The page** (`measure/page/outline-lag.html`) shows three magenta boxes side by side, each with a 4 px green line above it, drawn three ways:

| Box | Line drawn by | Expected |
|---|---|---|
| a | `Overlay.setPersistentOutline` – the new command | Never off |
| b | The page's own CSS outline – known to be glued | Never off. If it is, the method is broken |
| c | DevTools `Overlay.highlightNode` – drawn at the root, updated by the page's main thread | Off while the compositor scrolls. Proves the method can see a late mark |

**The measurement.** In each capture, along a column through each box, find the first green row and the first magenta row. The line is exactly 4 px above its box when glued; any other distance is a slip. Scrolling moves 20+ px per frame, so a one-frame slip is five times the line's width and cannot hide.

**Scenarios** (each about 4 seconds, in two modes: page loaded directly, and as a `<webview>` guest):

| Scenario | What moves the boxes |
|---|---|
| `doc-gesture`, `doc-js` | The page itself scrolls – by wheel input (compositor) and by script each frame (main thread) |
| `nested-gesture`, `nested-js` | A scroll area inside the page |
| `iframe-gesture`, `iframe-js` | A same-process frame |
| `oopif-gesture`, `oopif-js` | A frame from another site (own process, own session) |
| `transform-none` | A CSS animation on an ancestor, run by the compositor |

**Pass:** box a off in **0** captures with at least 100 measured, box b off in 0, box c off at least once. The tool writes `measure/out/result-<mode>.json` and keeps only the screen captures that show a slip, as evidence.

**Run** (after the build): `measure/run.sh` – it uses the patched build by default. Run it once with `APP=<stock Electron.app>` first: there the new command fails, and boxes b and c alone show whether the method works on this machine.

**Then by eye:** one run in Erfana's real colours on a real site, with fast trackpad scrolling, hover changing between elements, page zoom 50 % and 200 %, and a device-emulated page.

## 9. What is unverified until compiled

Everything. In order of how likely each is to need a fix:

1. **It compiles.** Method names of the generated protocol classes (`getFillColor`, `getOffsetX`, the `PersistentOutlineInfo` builder) and a few helper signatures were taken from neighbouring code, not from a build.
2. **The protocol test's expected output** is hand-written; two numbers in it (HTML length, element count) are guesses. Regenerate with `--reset-results` and read the diff.
3. **The unit tests' exact rectangles**, and that painting into a standalone `PaintController` works as the tests assume.
4. **0 frames of lag on screen** – the claim itself. The argument is sound from the source, and Chromium's tap highlight relies on the same mechanism, but only § 8 proves it.
5. **Unusual ancestors:** `filter`, `backdrop-filter`, `clip-path`, view transitions, 3D transforms with perspective (the constant-width maths assumes 2D scale), SVG elements, fixed and sticky positioning. Expected to work; none tried.
6. **Cost of a fast-changing hover outline.** If Chromium merges the outline into the content's layer, each hover change re-rasters two small areas of that layer. Expected to be negligible; if not, give the outline its own layer as the tap highlight has.
7. **The Electron patch file** has short `index` hashes. After the first successful apply, re-export it with Electron's own tooling (`e patches chromium`) so the hashes are canonical.
8. **`measure/main.js`** was syntax-checked only.

## 10. Risks

| Risk | How serious | What limits it |
|---|---|---|
| Carrying a Blink patch across Chromium upgrades | Medium – this is the ongoing cost | Almost all of it is two new files; the changes to existing files are additions in four places. The paint APIs it uses are the ones the tap highlight uses, so upstream keeps them working |
| The outline is in screenshots | Low | One command hides it; same rule as today's engine outline |
| An outline drawn over content that covers the element | Low | The outline paints after all content, so it shows over a sticky header or a dialog that covers the element. Erfana's band did the same |
| Line cut at a scroll area's edge | Low | A line just outside the box is clipped when the box touches the edge of its scroller. `inset: true` avoids it if you prefer |
| Any debugging client can draw outlines | Low | Paint only; sizes and count are capped; a node from another page is refused |
| Upstreaming | Open | Written in Chromium style with tests so it can be offered as a change later; not required for Erfana's own build |

## 11. Decisions for the owner

1. **Bubble:** paint it in Chromium now (and teach the placement rule about scroll-area edges), or keep it host-drawn for the first version and move only the outline? I assumed the second is acceptable; the command supports both.
2. **Line at a scroller's edge:** keep "just outside the box" (matches today, can be clipped at the edge) or switch to `inset`? I kept today's look.
3. **Hover while scrolling:** today a wheel ends the hover because the outline could not keep up. With this change it could stay. That is a product choice, not part of this patch.

## 12. Build and test results (2026-12-17)

**Build.** Applied with `git apply 4-select-outline-layer.patch` from the Chromium `src` root of the local build tree (together with fix 5), then an incremental build of the `electron` target (`node src/e build -k0`, log `build/logs/build-5.log`, 1,092 steps, about 20 minutes). **Compile errors: none. Changes to the patch: none.** (`git apply` warns about one blank line at the end of a new file; harmless.) The patch file is unchanged; `git status` of the tree before and after is in `build/logs/apply-4-5.log`.

**Lag measurement** (`measure/run.sh`, both modes; results `measure/out/result-direct.json`, `measure/out/result-webview.json`). The screen was locked, so every number is from `webContents.capturePage()` (every compositor frame); `screencapture` got no picture (0 measured), so **real-screen proof is pending**. "off / measured (largest slip in px)":

| Scenario | a – new command | b – in-page CSS (control) | c – `Overlay.highlightNode` (late control) |
|---|---|---|---|
| direct, doc-gesture | 0 / 124 | 0 / 124 | 83 / 124 (57 px) |
| direct, doc-js | 0 / 121 | 0 / 121 | 0 / 121 |
| direct, nested-gesture | 0 / 128 | 0 / 128 | 80 / 128 (59 px) |
| direct, nested-js | 0 / 122 | 0 / 122 | 0 / 122 |
| direct, iframe-gesture | 0 / 129 | 0 / 129 | 78 / 129 (59 px) |
| direct, iframe-js | 0 / 121 | 0 / 121 | 0 / 121 |
| direct, oopif-gesture (frame in its own process) | 0 / 128 | 0 / 128 | 100 / 128 (60 px) |
| direct, oopif-js | 0 / 122 | 0 / 122 | 0 / 122 |
| direct, transform-none (compositor animation) | 0 / 120 | 0 / 120 | 116 / 120 (213 px) |
| webview, doc-gesture ¹ | 0 / 126 | 0 / 126 | 95 / 126 (50 px) |
| webview, doc-js | 0 / 121 | 0 / 121 | 0 / 121 |
| webview, nested-gesture | 0 / 125 | 0 / 125 | 101 / 125 (61 px) |
| webview, nested-js | 0 / 122 | 0 / 122 | 0 / 122 |
| webview, iframe-gesture | 0 / 126 | 0 / 126 | 100 / 126 (60 px) |
| webview, iframe-js | 0 / 121 | 0 / 121 | 0 / 121 |
| webview, oopif-gesture | 0 / 126 | 0 / 126 | 100 / 126 (60 px) |
| webview, oopif-js | 0 / 121 | 0 / 121 | 0 / 121 |
| webview, transform-none | 0 / 115 | 0 / 115 | 111 / 115 (213 px) |
| **Total** | **0 / 2,218** | **0 / 2,218** | **964 / 2,218** |

¹ In the first webview run this scenario failed before measuring (`ERR_ABORTED` – the guest was still loading its first `about:blank`). `measure/main.js` now retries that first load once; the scenario was re-run alone (`measure/out/webview-doc-gesture/`). This retry is the only change to the measuring tool.

**What it shows.** The new outline never slipped, in any kind of scrolling, in a frame from another process, under a compositor animation and inside a `<webview>`. The late control slipped in most compositor-driven captures (by 50–60 px, i.e. a full scroll step; 213 px under the animation), so the method can see a late mark. In the script-driven (`-js`) scenarios the main thread repaints everything in the same frame, so even the late control stays glued – as expected.

**Method check on a build without fix 4** (`run/darwin_arm64-patched`, fixes 1–3 only; `measure/out/method-check-fixes1-3/`): the new command is refused (`'Overlay.setPersistentOutline' wasn't found`), the in-page control is off 0 of 1,099 and the late control off 400 of 1,099 – the method behaves the same on both builds.

**Still to do.**
- Real-screen captures (`screencapture`) with the screen unlocked: `measure/run.sh` again.
- The unit tests (`blink_unittests`, 13 tests) and the protocol test: compiled only, **not run** – see § 13.
- Erfana's real colours on a real site, zoom 50 / 200 %, device emulation – by eye.

## 13. Tests: compile fix, and why they were not run

**Compile fix (the only change to the patch).** The test file was compiled on its own (`ninja … obj/third_party/blink/renderer/core/unit_tests/inspector_persistent_outline_test.o`, `build/logs/build-8-test-objects.log`). Blink's garbage-collection checker refused it: `[blink-gc] Class 'PaintedChunk' contains invalid fields` – the test's helper struct keeps raw pointers to paint property nodes, which are garbage-collected objects. The pointers are only compared while the painted result that owns the nodes is alive, so each of the three fields is now marked `GC_PLUGIN_IGNORE("test-only; compared, never dereferenced")`, with `#include "third_party/blink/renderer/platform/wtf/gc_plugin.h"` and a two-line comment (+6 lines in `inspector_persistent_outline_test.cc`). After that it compiles (`build/logs/build-9-test-objects.log`). Updated in `4-select-outline-layer.patch`, `src/`, `electron/patches/chromium/feat_overlay_persistent_outline.patch` and the port series. Product code: unchanged.

**Update 2026-12-23:** all these tests have run since then; the results are in `series/PORT-REPORT.md` and the commands in `build/BUILD.md` § 5. The copies of the patch in this folder and in `series/orig-155/` keep the old, wrong expected page size of the web test (`492`, 10 elements); `series/chromium/` has the correct one. The text below is the state of that day.

**Not run.** Linking `blink_unittests` needs 3,486 build steps on this tree (`ninja -n`), and the protocol test needs `content_shell` and `blink_tests` on top – about two hours or more each on this machine today, so skipped as agreed. The lag measurement in § 12 covers the main claim; the unit and protocol tests remain to run on a build machine:

```
autoninja -C out/Testing blink_unittests && out/Testing/blink_unittests --gtest_filter='InspectorPersistentOutlineTest.*'
autoninja -C out/Testing blink_tests && third_party/blink/tools/run_web_tests.py -t Testing inspector-protocol/overlay/overlay-persistent-outline.js
```
