# tick

A minimal task tracker for human-AI collaboration.

Tasks are markdown files. The filesystem is the database. One task is active at a time.

## Why

AI assistants start fresh every conversation. **tick** gives them (and you) a shared memory — a task file with steps, decisions, and dead ends that survives between sessions. No context is lost, no work is repeated.

## Install

Copy `t` somewhere on your `PATH` and make it executable:

```bash
cp t /usr/local/bin/t
chmod +x /usr/local/bin/t
```

Run it from any directory that has (or should have) a `tasks/` folder. Directories are created automatically on first use.

## Quick start

```bash
t add "build deploy CLI"       # capture an idea
t ready build-deploy-cli       # flesh it out, mark as ready
t start build-deploy-cli       # pick it up — now it's active

t step "set up CI"             # plan the work
t step "write deploy script"
t check 1                      # mark step 1 done
t note "tried rsync, too slow" # log what you learned

t review                       # done — move to review
t done build-deploy-cli        # ship it
```

## Lifecycle

```
idea → ready → active → review → done
                 ↕
              on-hold
```

| Status    | Meaning                                        |
|-----------|------------------------------------------------|
| `idea`    | Captured, needs elaboration                    |
| `ready`   | Steps defined, can be picked up                |
| `active`  | Being worked on right now (only one at a time) |
| `on-hold` | Started but parked                             |
| `review`  | Work done, needs verification                  |
| `done`    | Shipped                                        |

## Commands

```bash
t                              # show active task + progress
t show <id>                    # show any task by ID
t list                         # all tasks by status (except done)
t list billing                 # filter by project
t projects                     # list project names
t add "title" [id] [--project name]  # create an idea
t start <id>                   # begin work on a ready/on-hold task
t step "description"           # add a step to the active task
t check <n>                    # mark step n complete
t note "text"                  # append to the work log
t pause                        # park active task as on-hold
t review                       # move active task to review
t done <id>                    # mark reviewed task as done
t reject <id>                  # send reviewed task back to active
t ready <id>                   # promote idea to ready
t recent [n]                   # recently touched tasks (default: 10)
t history [--grep pattern]     # browse completed tasks
```

## Task files

Each task is a markdown file in `tasks/{status}/`:

```
tasks/
  active/               # one file max
  on-hold/
  ready/
  idea/
  review/
  done/
```

Tasks can optionally live in project subdirectories (`tasks/active/billing/`). Status changes move the file between folders — the path *is* the state.

A task file looks like this:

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

The **Steps** section is the plan. The **Log** section is append-only memory — decisions, dead ends, and reasoning that survives between sessions.

## Requirements

- Bash 3.2+ (macOS default works)
- Standard unix tools: `awk`, `grep`, `mv`, `mkdir`
- No dependencies, no config, no server
