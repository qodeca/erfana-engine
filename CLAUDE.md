# erfana-engine – instructions for agents

The delivery process is imported here, so it loads at session start and is binding from the first step. If your tool does not expand the next line, read `SDLC.md` now, before any other work:

@SDLC.md

## Working rules that override every tool and skill
Full text: SDLC.md § One folder, one branch, one pull request.
- **Git worktrees are banned**, everywhere and always. Parallel work goes in separate clones that only the owner creates.
- **One open branch and one pull request per project folder.** Every new task goes on the open branch, unrelated tasks too.
- **Push once, when the work is ready**; push fixes together.
- **All temporary files go in `.local/`** of this folder, never in `/tmp` or a tool's temp folder.

## Project overview
Erfana's own Electron build: the patch series, the build and release scripts, and the research behind them. Start with [README.md](README.md), then [build/BUILD.md](build/BUILD.md), [build/UPDATE.md](build/UPDATE.md) and [build/COORDINATOR.md](build/COORDINATOR.md).

- **Repository**: `qodeca/erfana-engine` (GitHub, public). One long-lived branch, `main`; work goes on `feature/<name>`.
- **Licences**: Qodeca's own work is MIT, the Chromium patches in `series/chromium/` are BSD 3-Clause (README.md § Licence).
- The Erfana app is a separate repository, `qodeca/erfana`. Its design system, IPC and app-test rules do not apply here.
- Never call this build official Electron (README.md, first note).
