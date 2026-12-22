# erfana-engine – instructions for agents

Erfana's own Electron build: the patch series, the build and release scripts, and the research behind them. Start with [README.md](README.md), then [build/BUILD.md](build/BUILD.md), [build/UPDATE.md](build/UPDATE.md) and [build/COORDINATOR.md](build/COORDINATOR.md).

## Working rules that override every tool and skill

One owner and AI agents build this project. The owner must see all work in the folders they opened.

- **Git worktrees are banned.** Never create or use one, in any location, for any reason, with any tool: `git worktree add`, `claude --worktree`, `EnterWorktree`, an agent with worktree isolation, or a skill that makes one. If a tool cannot work without a worktree, do not use the tool. If you find a worktree, report it to the owner and do not delete it.
- **The owner manages the clones of this repository.** Parallel work goes in a separate full clone. Only the owner creates, assigns and deletes clones; ask if you need one. The throw-away Electron clone that `tools/port-check.sh` makes under `.local/` is allowed: nobody edits code there, except to work out a conflict as build/UPDATE.md § 2 says.
- **One open branch per folder.** All work in the folder goes on it, subagents' work included. Start a session with `git status` and stay on the open branch. Create a new one only when the last is merged or the owner drops it. A `reports/…` branch follows the same rule: finish it, then go back to `main`.
- **One pull request per folder.** A new task, related or not, goes on the same branch and into the same pull request, as its own commits. Never split or stack pull requests unless the owner asks. Size is not a reason to split.
- **Push when the work is ready.** Commit locally as you go, run `bash build/tests/run.sh`, then push once and open the pull request. Push all fixes together. The pushes to `main` that build/COORDINATOR.md gives to the coordinator stay as they are.
- **Temporary files live in `.local/`** of this folder (git-ignored): scratch files, logs, downloads, clones, build roots. Never use `/tmp`, the home folder, a sibling folder or a tool's own temp folder.

`.claude/settings.json` blocks worktree creation in Claude Code. For other agents, and for a command inside a script, only this text applies.

## Before you commit

Regenerate `MANIFEST.sha256` with the command in its header when a tracked file changed.
