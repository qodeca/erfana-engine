# erfana-engine – instructions for agents

The delivery process is imported here, so it loads at session start and is binding from the first step. If your tool does not expand the next line, read `SDLC.md` now, before any other work:

@SDLC.md

## VERY IMPORTANT: this is a standalone project
This rule comes before every other rule, guide and issue in this repository. The owner set it on 2026-12-26.

- **erfana-engine is part of the Erfana suite of projects, but it stands alone.** Work only inside this project's own folder and its own GitHub repository, `qodeca/erfana-engine`. The places on the same computer that `build/BUILD.md` and `SDLC.md` name for a build belong to this project too: the build root (for example `C:\b` on Windows), the crash files and the path of the signing key.
- **Never touch Erfana itself** (`qodeca/erfana`): do not change, build, run, test or release it, and do not push, open pull requests or merge there. Testing Erfana is not the job of this project.
- **Erfana is a user of this project and cannot block it** (owner rule, 2026-12-28). Erfana can open an issue here to ask for a change. No merge, build or release here waits for Erfana's tests, files or releases.
- **Three exceptions:** you may add an issue to the GitHub issues of `qodeca/erfana` when it is needed. You may push the source code of a release to `qodeca/electron`, each time only after the owner's yes. You may upload the crash files of a published build to the private project `qodeca/erfana-engine-crash-files`, and make its release entry there, each time only after the owner's yes and only while that project is private (added by the owner on 2026-12-28).
- **All work comes from this project** and its own [list of GitHub issues](https://github.com/qodeca/erfana-engine/issues).
- If an issue or a guide here asks for work in Erfana, do not do that part. Tell the owner.

## Every release has comprehensive release notes
The owner set this rule on 2026-12-26. When you release a new version of the erfana-engine build, write release notes that let the Erfana project learn what is in it and decide if it **should** or **must** upgrade. A release without them is not finished. What they must hold: [build/RELEASE.md § 6](build/RELEASE.md#6-release-notes).

## Working rules that override every tool and skill
Full text: SDLC.md § One folder, one branch, one pull request.
- **Git worktrees are banned**, everywhere and always. Parallel work goes in separate clones that only the owner creates.
- **One open branch and one pull request per project folder.** Every new task goes on the open branch, unrelated tasks too.
- **Push once, when the work is ready**; push fixes together.
- **All temporary files go in `.local/`** of this folder, never in `/tmp` or a tool's temp folder.

## Project overview
Erfana's own Electron build: the patch series, the build and release scripts, and the research behind them. Start with [README.md](README.md), then [build/BUILD.md](build/BUILD.md), [build/UPDATE.md](build/UPDATE.md) and [build/RELEASE.md](build/RELEASE.md).

- **Repository**: `qodeca/erfana-engine` (GitHub, public). One long-lived branch, `main`; work goes on `feature/<name>`.
- **Licences**: Qodeca's own work is MIT, the Chromium patches in `series/chromium/` are BSD 3-Clause (README.md § Licence).
- The Erfana app is a separate repository, `qodeca/erfana`. Its design system, IPC and app-test rules do not apply here.
- Never call this build official Electron (README.md, first note).
