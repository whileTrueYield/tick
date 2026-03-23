# t — Task Tracker

A minimal task tracker for human-AI collaboration. Tasks are markdown files
organized by status in `tasks/`. One task is active at a time.

## Goals

1. **Never lose context between conversations.** The AI starts fresh every
   session. The task file (steps + log) is the handoff — it tells the next
   session exactly where things stand, what was tried, and why.

2. **Force single-task focus.** Only one task can be `active` at a time.
   This eliminates ambiguity about what's being worked on and prevents
   half-finished work from piling up silently.

3. **Capture the "how", not just the "what".** Done lists tell you what
   shipped. The log section captures decisions, dead ends, and reasoning —
   the stuff that's valuable when revisiting or debugging later.

4. **Work the same for humans and AI.** A human types `t list` in a
   terminal. An AI runs the same commands. The task files are plain markdown —
   readable and editable by both without special tooling.

5. **Ideas don't get lost.** Quick capture with `t add`, no friction.
   Ideas sit in `tasks/idea/` until someone elaborates them into workable
   tasks. The `idea → ready` transition is a deliberate act of planning.

6. **Zero infrastructure.** Markdown files in folders. No database, no
   server, no config. Grep works. Git tracks history. The filesystem is
   the state.

## Quick Start

```bash
t                          # what's active? shows steps + last log entry
t show <id>                # show any task by ID
t list                     # all tasks (except done)
t list billing             # tasks in the "billing" project only
t add "build deploy CLI"   # create a new idea (auto-generated slug)
t add "fix deploy" fx-dep  # create with explicit slug
t add "invoice API" inv --project billing  # assign to a project
```

## Task Identity

Each task has a short, stable ID — a human-readable slug. You can provide one
explicitly, or let the tool auto-generate from the title:

```bash
$ t add "Wire up server logs to bottom panel" srv-logs
Created [srv-logs] in tasks/idea/

$ t add "Wire up server logs to bottom panel"
Created [wire-server-logs] in tasks/idea/
```

The ID is used to address any task that isn't active:

```bash
t start srv-logs           # need the ID — which task to start?
t ready batch-select       # need the ID — which idea is ready?
```

Commands that target the active task don't need an ID:

```bash
t note "tried X"           # targets active task
t check 2                  # targets active task
t pause                    # targets active task
t review                   # targets active task
```

## Working on a Task

```bash
t start srv-logs           # pick up a task — becomes active
t step "set up CI"         # add a step to the active task
t check 2                  # check off step 2
t note "tried X, Y works"  # append to the work log
t review                   # work's done, move to review
t done srv-logs            # review passed, ship it
```

## Lifecycle

```
idea → ready → active → review → done
                 ↕
              on-hold
```

- **idea** — captured, needs elaboration
- **ready** — thought through, steps defined, can be picked up
- **active** — being worked on right now (only one at a time)
- **on-hold** — started but parked to work on something else
- **review** — work is done, needs verification
- **done** — shipped

```bash
t ready batch-select       # idea is fleshed out, mark as ready
t start srv-logs           # pick up a ready/on-hold task — becomes active
t pause                    # park active task as on-hold
t review                   # active task done, move to review
t done srv-logs            # review passed, mark as done
t reject srv-logs          # review failed, back to active
```

The `idea → ready` transition is where elaboration happens: flesh out the
description, define steps, list context files. An idea without steps isn't
ready.

## Directory Structure

The filesystem _is_ the state. Each status is a folder, with optional project
subdirectories:

```
tasks/
  active/                  # one file max
    billing/               # project subdirectory (optional)
  on-hold/
  ready/
  idea/
  review/
  done/                    # the archive
```

Status changes move the file between status folders, preserving the project
subdirectory. Empty project dirs are cleaned up automatically after moves.

Both status and project are derived from the path — no fields in frontmatter to
keep in sync.

```bash
# Grep works naturally — no tool needed
grep "websocket" tasks/active/*      # what am I doing?
grep "websocket" tasks/ready/**/*    # is this planned?
grep "deploy" tasks/**/*             # search everything
```

## Listing Tasks

```bash
t list                     # active, on-hold, ready, review, ideas
t list billing             # only tasks in the "billing" project
t recent                   # recently touched tasks (default: 10)
t recent 5                 # last 5 touched tasks
t history                  # done tasks (the archive)
t history --grep "deploy"  # search past work
```

`t list` never shows done tasks — they accumulate over time and would
bury the active work. Use `t history` to browse the archive.

## Projects

Tasks can optionally belong to a project — a subdirectory within each status
folder. The folder is the source of truth, same as status.

```bash
t add "invoice API" inv --project billing   # creates in idea/billing/
t list billing                              # show only billing tasks
t projects                                  # list all project names
```

Tasks without a project live directly in the status root. To move a task into
or out of a project, just `mv` the file — the tool handles both layouts.

## Task Files

Each task is a markdown file named `{date}-{id}.md`:

```
tasks/idea/2026-03-21-srv-logs.md             # no project
tasks/idea/billing/2026-03-21-inv.md          # in "billing" project
```

```markdown
---
id: srv-logs
title: Wire up server logs to bottom panel
context: []
created: 2026-03-21
---

## Steps
- [x] Add WebSocket endpoint in dev server
- [ ] Create serverLogSlice in Redux
- [ ] Build log viewer component

## Log

### 2026-03-21

Tried polling first, too slow. WebSocket streams fine.
The dev server already has a WS connection for live execution —
can multiplex on the same socket.
```

### Context

The `context` field lists files and/or task IDs that provide background for the
task. Entries can be:

- **File paths** — source files, skill files, or docs the AI should read before
  working on the task
- **Task IDs** — other tasks this one builds on or assumes are complete

Task ID references are documentation, not enforcement. They tell you what a task
sits on top of — the human decides when something is actually ready to start.

```markdown
context: [src/server/routes.ts, dashboard-core, redis-metrics]
```

### Log

The log is append-only. Each entry is timestamped. Write what you tried,
what worked, what didn't, and why. This is the memory that survives between
conversations.

## For AI

When starting a conversation about project work:

1. Run `t` to see what's active — it shows steps and the last log entry
2. Read the full task file if you need more context beyond what `t` showed
3. Read the `context` files listed in frontmatter
4. Work through unchecked steps
5. Use `t note` to record decisions, progress, and dead ends
6. Use `t check` as you complete each step
7. When all steps pass, `t review` to flag it for verification

When the user says "what's next" or "let's keep going" — run `t` and pick up
where the task left off. The log is your memory from previous conversations.

When an idea needs elaboration, help flesh it out: clarify the goal, break it
into steps, identify context files. Then `t ready` to mark it as workable.
