# Engine behaviours that Erfana works around

Erfana found these on macOS with `v46.0.0-beta.7-erfana.1`, in pages inside a `<webview>`. Erfana handles each one in its own code. This repository has no analysis of the cause, except where the table names it, and no comparison with stock Electron 46. Look here first when a `<webview>` bug report sounds like one of them. The owner decides if the engine changes. A change here can break the workaround, so open an issue in `qodeca/erfana` when a build changes one of them.

| Behaviour | What Erfana does (paths in `src/main/services/browser/` of qodeca/erfana) |
|---|---|
| When the app focuses the page's own `webContents`, the window loses its focus for about 1 ms and gets it back. The `webContents` also says that it has the focus while a button outside the page has it, and sends no `blur` | Takes page focus from the window, not from the page (`input/BrowserTabInput.ts`) |
| The point of the `context-menu` event is in window coordinates, but for a moment after the page is laid out it is in page coordinates | Compares it with the last mouse press, which is always in page coordinates (`contextMenu/TabContextMenu.ts`) |
| The guest closes although the page's `beforeunload` asks to stay (`WebContents::BeforeUnloadFired`) | Prevents the internal event `-before-unload-fired` (`dialogs/leavePage.ts`) |
| A guest page in full screen covers the whole window, not only its own area. The `<webview>` element does this when it gets the internal event `-will-enter-html-full-screen` (fix 6) | Does not forward that event (`webview/attachGuard.ts`) |
| The first `about:blank` of a guest commits late, so it can stay in the history before the first real page | Removes the blank entries at the next commit (`page/tabFirstDocument.ts`) |
