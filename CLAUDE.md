# LacyLights Project Instructions

This file provides guidance to Claude Code when working with the LacyLights multi-repository project.

## Quick Reference

- **What to work on**: the [LacyLights project board](https://github.com/users/bbernstein/projects/2), see [Operating Model](#operating-model-the-lacylights-project-board)
- **Rules**: See [.claude/RULES.md](.claude/RULES.md) for coding standards and workflow rules
- **Architecture**: See [.claude/ARCHITECTURE.md](.claude/ARCHITECTURE.md) for system design
- **Multi-Repo**: See [.claude/CROSS_REPO.md](.claude/CROSS_REPO.md) for cross-repository workflows

## Operating Model: the LacyLights project board

The [LacyLights project](https://github.com/users/bbernstein/projects/2) is the only list of outstanding work for all repos. If work isn't on the board, it isn't planned. Plan and handoff files in `docs/` hold design and history, not the to-do list.

**What fills it:** an hourly workflow in `bbernstein/lacylights` (`scripts/sync-project-board.sh`) adds every open issue and Dependabot PR from each repo linked to the project. An item with no Priority hasn't been triaged yet.

| Field | Values |
|-------|--------|
| Status | `Todo`, `In Progress`, `Done` (set automatically when an item closes or merges) |
| Priority | `P0 Now`: could disrupt a live show, lose data, or block other work. `P1 Next`: wrong results or security gaps in normal use. `P2 Soon`: smaller bugs and unfinished parts of shipped features. `P3 Later`: CI, cleanup, migrations, features. `On hold`: waiting on something outside our control, or on the user |
| Area | What part of the product it touches. Use it to batch related work |

Position on the board is the rank within a priority. **The user owns priorities.** Suggest changes with a reason; don't re-rank triaged items without asking.

### Picking and doing work
1. At the start of a work session, read the board (`gh project item-list 2 --owner bbernstein --limit 500 --format json`). Triage new items first: check the problem still exists in the code, then set Priority, Area and position, and tell the user what you added.
2. Unless the user names something else, take the highest item that isn't blocked. Issues in the same Area and code can share a PR.
3. Set it to `In Progress` when work starts. Put it back to `Todo` with a comment if you stop.
4. The PR says `Fixes #N` (`Fixes bbernstein/<repo>#N` across repos), so merging closes the issue and moves it to `Done`.
5. File follow-ups as issues in the repo that has to change, before the session ends. Don't leave them only in a chat, plan or ledger. Search for an existing issue first.
6. Close issues that turn out to be fixed or unwanted, with the reason. Ask first if it's a judgment call.

These repos are mostly public: keep private details and unpatched exploit steps out of issues.

### Work that spans repos
- File one issue in **each** repo that has to change. Each one names the others as `bbernstein/<repo>#N`.
- When one must ship first, record it as a GitHub "blocked by" relationship, which shows on both issues:
  `gh api graphql -f query='mutation{addBlockedBy(input:{issueId:"<blocked>",blockingIssueId:"<blocker>"}){clientMutationId}}'`
- Use "blocked by" only for real ordering, not for "nice to do first". Write in the issue why the order matters, and whether the blocker must be **merged** or **released**.
- Usual order: go (schema) → release → mcp and fe → test. Reverse it when removing something: clients stop using it before the server drops it.

### Dependabot
Merge Dependabot PRs regularly, without asking, at the start of each work session. Merge when both Claude reviewers have finished, no review thread is open, every check passes, and:
- **Minor and patch:** any check the reviewers asked for has been done.
- **Major:** also read the breaking changes, and run build, lint, tests and code generation locally with the update applied.

A failing check needs a cause before anything else. If the update breaks something, close the PR with the reason and file a migration issue. If `main` fails the same way, fix that first. Never merge over a red check.

The local `/code-review` is not needed for PRs that change only dependency versions. If you have to add code to one, the normal PR rules apply, including asking before merging.

Don't push to a Dependabot branch or use "Update branch" just to refresh it. Comment `@dependabot rebase`: the reviewers then run with Dependabot's own token, and Dependabot keeps managing the PR.

## Repository Overview

### Application Components
| Repository | Purpose | Tech Stack |
|------------|---------|------------|
| [lacylights-go](lacylights-go/) | Backend API server | Go, GraphQL, SQLite, Art-Net |
| [lacylights-fe](lacylights-fe/) | Web frontend | Next.js, React, TypeScript |
| [lacylights-mcp](lacylights-mcp/) | AI integration server | TypeScript, MCP SDK, OpenAI |

### Production Deployment Platforms
| Repository | Purpose | Hosts |
|------------|---------|-------|
| [lacylights-mac](lacylights-mac/) | macOS production platform | Frontend + Backend + MCP |
| [lacylights-rpi](lacylights-rpi/) | Raspberry Pi production platform | Frontend + Backend |

Both platforms download releases from dist.lacylights.com and run the applications in production.

### Infrastructure & Testing
| Repository | Purpose | Tech Stack |
|------------|---------|------------|
| [lacylights-terraform](lacylights-terraform/) | Release distribution infrastructure | AWS S3, CloudFront, DynamoDB |
| [lacylights-test](lacylights-test/) | Integration & contract tests | Go |

Each repository has its own CLAUDE.md with specific guidance. Read the relevant one when working in a subdirectory.

## Current Implementation Project

**Raspberry Pi Hardware Product**: We are implementing LacyLights as a turnkey hardware product for Raspberry Pi. See the parent directory's `docs/RASPBERRY_PI_PRODUCT_PLAN.md` for the complete implementation plan, architecture, and progress tracking.

## Important Search Warning

**CRITICAL**: The `lacylights/lacylights/` subdirectory contains symlinks/copies to other repos. When searching recursively, **always exclude this directory** to avoid duplicate results:

```bash
# Correct approach
grep -r "pattern" lacylights-go/ lacylights-fe/

# Wrong - will find duplicates
grep -r "pattern" .
```

## Services and Ports

| Service | Port | Protocol |
|---------|------|----------|
| GraphQL API | 4000 (dev) / 4001 (test) | HTTP |
| WebSocket | 4000 | WS |
| Art-Net DMX | 6454 | UDP |
| Web Frontend | 3000 | HTTP |

## Integration Testing Hub: lacylights-test

The `lacylights-test` repository is **NOT a unit test repo**. It's the central integration testing hub that validates cross-repository behavior.

**When working in lacylights-test:**
1. Read `docs/TESTING_PLAN.md` first
2. Use Explore agent to read code from other repos
3. Tests here validate contracts between components, not internal logic

**Key Principle**: "Does this test cross repository boundaries?"
- **YES** → Belongs in lacylights-test
- **NO** → Belongs in the component's own repo

## GitHub Repositories

- https://github.com/bbernstein/lacylights (documentation)
- https://github.com/bbernstein/lacylights-go
- https://github.com/bbernstein/lacylights-fe
- https://github.com/bbernstein/lacylights-mcp
- https://github.com/bbernstein/lacylights-test
- https://github.com/bbernstein/lacylights-terraform
- https://github.com/bbernstein/lacylights-rpi
- https://github.com/bbernstein/lacylights-mac

## Key Documentation

These docs are located in the parent working directory (`../docs/`), not within this repository:

| Document | Location | Purpose |
|----------|----------|---------|
| RPi Product Plan | `../docs/RASPBERRY_PI_PRODUCT_PLAN.md` | Hardware product implementation |
| Testing Plan | `lacylights-test/docs/TESTING_PLAN.md` | Integration testing strategy |
| Go Distribution | `../docs/GO_DISTRIBUTION_PLAN.md` | Binary releases |

## Completed Features

### Channel Fade Behavior (2025-12-10)
Added per-channel control over DMX fade behavior during scene transitions.

### Mobile Scene Board Optimization (2025-11-22)
Converted Scene Board to pixel-based coordinates with touch gesture support.
