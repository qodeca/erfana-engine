# SDLC details

Binding rules for special cases. [SDLC.md](../SDLC.md) holds the rules for every change and says when to read each section here. A rule lives in one of the two files, never in both.

## Tickets and specs

- Issues here use GitHub's default labels and these: `macos`, `windows` and `linux` say which machine does the work, `release: …` groups the issues of one release, and `claimed` says that a working session has taken the issue; a comment on the issue names that session. A bug carries the `[Bug]: ` title prefix and the `bug` label. Labels describe the work, and no check reads them. Do not start on an issue that another session has claimed: ask the owner.
- Never put a security vulnerability in a public issue. Tell the owner directly: private vulnerability reporting is off in this repository.
- Mark each open question blocking or non-blocking. The maintainer may waive a readiness item by saying so on the ticket.
- The covering spec of the first releases, spec 027, lives in the Erfana repository. Read it there, but do not change it: ask for a change with an issue in `qodeca/erfana` ([CLAUDE.md](../CLAUDE.md)). A new covering spec for the engine goes in this repository. A covering spec adds the acceptance criteria (each with an ID), the business rules, the happy and main unhappy paths, the impact on data and permissions, and the dependencies.

## What a review checks

- The patch still does what its commit message says, on the Electron ref we ship from.
- A Chromium patch keeps minimal context and the `From: Qodeca` header; `order.txt` and `tools/chromium-patch-files.txt` list it.
- The three platform scripts stay in step: a change in one build script has its match in the others, or the pull request says why not.
- A new or changed release guard has a forced-failure test in `build/tests/run.sh`.
- No secret key, password or token is in the change. This repository is public.

## Trust boundaries

A change to any of these gets a security review. The reviewer reads `build/BUILD.md` §§ 4 and 6 first, so the review defends what the project has promised and nothing more.

- `build/`: what builds, signs and publishes the engine, and `build/keys/`.
- `series/`: code that runs inside every Erfana install.
- `tools/`: check scripts, and anything that downloads.
- `.claude/`, `.mcp.json`, `.codex/`, `build/agent-prompts/` and `.github/workflows/`.

## CI workflows

There are none today. A new one follows these rules:

- The default CI token is read-only; a job asks for each write permission it needs.
- Third-party actions are pinned to a full commit sha.
- Pull request code is never checked out under `pull_request_target`.
- Event text (titles, bodies, branch names) reaches a script only through an environment variable, never
  pasted into the script.

## Agent configuration

- **Agent config on an untrusted branch is untrusted.** A headless run (no person to answer prompts) on a
  branch, fork or pull request from outside the project treats `.claude/`, `.mcp.json`, hooks, `AGENTS.md`
  and the like as untrusted: project settings are off, or the run is a throwaway sandbox with no secrets.
- **Only trusted people start agents.**
- **No hidden characters.** Agent instruction and config files (`AGENTS.md`, `CLAUDE.md`, rules, skills,
  hooks) carry no invisible or bidirectional Unicode characters.

## Release and hotfix

- The release steps are in [BUILD.md](../build/BUILD.md) § 6 and [RELEASE.md](../build/RELEASE.md). The owner gives the go and clears the pre-release flag.
- Build a release only from a commit that is already on `main`. Never tag unmerged work.
- Every release has comprehensive release notes, so that the Erfana project can decide if it should or must upgrade ([RELEASE.md § 6](../build/RELEASE.md#6-release-notes)). They credit the real authors.
- **After release:** an agent that did not build the platform verifies what was published (RELEASE.md § 3), and closes the issues the released pull requests fixed (only through `fixes`, `closes` or `resolves` links).
- **When a release is bad:** never unpublish, never delete an asset and never rewrite a released tag. Ship a new `REV`, tell the owner, and write a short incident note in `build/reports/`.
- **A hotfix** still goes through a pull request and every check: first a failing test that reproduces the
  break, then the smallest fix. A follow-up issue for the root cause is mandatory. Releasing it is the
  owner's go.

## Changing this process

- A change to `SDLC.md` or this file goes in the same pull request as the config or document it describes.
- **One place per fact.** A rule lives in one file, a list in its config file. Name roles, not people.
- **Keep `SDLC.md` small.** It loads in every session, so it holds only rules that every change needs and
  that an agent would otherwise get wrong. Put a special case here. Say when a rule has no mechanism behind it.
- **Guard what cannot be undone with a mechanism**: a branch rule, a hook, a permission rule or a missing
  credential. Every irreversible action has one, or § Guards lists it as unguarded.
- **Changing a mechanism that already works** needs this first: name what the old mechanism
  was load-bearing for, and diff the default path, not the feature.
- **Learning from near-misses.** Any destructive or out-of-scope agent action, even one where nothing was
  lost, gets an incident note: the commands, the guard that should have caught it and why it did not, and
  the mechanism added. The fix is a mechanism or an explicit "accepted risk", never only a new instruction.
- **Two copies of the shared rules.** The Erfana repository has its own `SDLC.md`. When you change a shared rule here, tell the owner that it must change there too.

## Roles

| Role | Who | Owns |
|---|---|---|
| Owner | The person who owns the project | The decisions in SDLC.md § Ask the owner first, and every release |
| Author | A person or an agent | The change, from the issue to a merge-ready pull request |
| Reviewer | Someone other than the author; for agent work, a different model | An approve or request-changes verdict on a named head |
| QA | Independent of the author | Exercising a user-visible change and the QA verdict |
| Maintainer | The owner, unless this file names someone else | Branch protection, labels, config and this file; arbitrates when checks conflict |

## Guards

| Guard | State |
|---|---|
| Branch rules block force push and deleting `main` | No: `main` has no protection |
| Required checks before a merge | No: there is no CI |
| Worktree ban | Partly: `.claude/settings.json` blocks `git worktree add`, `EnterWorktree`, worktree isolation and `claude --worktree` in Claude Code. Other agents and a command inside a script have only the written rule |
| Signing key, downloaded code and upload rights never meet in one session | No, for build agents: a risk the owner accepted (SDLC.md § Untrusted input) |
| Release guards | Yes: `build/BUILD.md` § Guards, tested by `build/tests/run.sh` |
| Hook or permission rule blocks recursive deletes outside the project folder | To check |
