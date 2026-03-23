---
name: t
description: >
  Task tracker for human-AI collaboration. Use when the user mentions tasks,
  asks "what's next", "let's keep going", wants to track work, or when starting
  a new conversation about project work. Also use when you need to record
  decisions, progress, or dead ends during implementation.
allowed-tools: Bash(t *)
---

# t — Task Tracker

A CLI tool at `t` that manages tasks as markdown files in `tasks/`.
See `MANUAL.md` for the full reference.

## Starting a Conversation

Always begin project work sessions by checking the current state:

```bash
t                # what's active? shows steps + last log entry
```

If there's an active task:
1. The output already shows step progress and the last log entry — use that
   to orient yourself before reading the full file
2. Read any files or related task IDs listed in the `context` frontmatter field
3. Work through unchecked steps in order
4. Log your progress as you go

If there's no active task:
```bash
t list           # what's available?
```

## Commands

```bash
# See what's happening
t                          # show active task, steps + last log entry
t show <id>                # show any task by ID
t list                     # all tasks by status (except done)
t list billing             # tasks in the "billing" project only
t projects                 # list all project names
t recent                   # recently touched tasks (default: 10)
t recent 5                 # last 5 touched tasks
t history                  # completed tasks
t history --grep "deploy"  # search completed tasks

# Create and plan
t add "title" <id>                  # always provide a short, descriptive slug
t add "title" <id> --project name   # assign to a project
t ready <id>               # mark idea as ready (has steps defined)

# Work
t start <id>               # pick up a ready/on-hold task
t step "description"       # add a step to active task
t check <n>                # mark step n as complete
t note "text"              # append to the work log
t pause                    # park active task as on-hold

# Finish
t review                   # active task → review
t done <id>                # review passed → done
t reject <id>              # review failed → back to active
```

## During Implementation

As you work through steps:

- **`t check <n>`** after completing each step — keeps progress visible
- **`t note "text"`** to record decisions, dead ends, and reasoning — this
  is the memory that survives between conversations
- **`t step "desc"`** if you discover work not captured in the original steps

Write notes for your future self. The next session starts fresh with no memory
beyond what's in the task file.

## Elaborating Ideas

When an idea needs to become a workable task:

1. Read the idea file in `tasks/idea/`
2. Clarify the goal in the description
3. Break it into concrete steps with `t start` then `t step`
4. Identify context files and add them to the `context` frontmatter field
5. Move to ready with `t ready <id>`

An idea without steps isn't ready.

## Rules

- **One active task at a time.** Pause the current task before starting another.
- **Log everything non-obvious.** If you tried something and it didn't work,
  or made a decision that wasn't straightforward, write a note.
- **Steps are ordered.** Work through them top to bottom.
- **The file is the truth.** Don't track state in your head — read the file.
