#!/usr/bin/env bash
# ---------------------------------------------------------------
# t — minimal task tracker for human-AI collaboration
#
# Tasks are markdown files organized by status in tasks/{status}/.
# Projects are subdirectories within each status folder.
# The filesystem is the state — no database, no config, no server.
# One task is active at a time.
#
# Commands:
#   t                    Show active task and progress
#   t show <id>          Show any task by ID
#   t list [project]     All tasks grouped by status (except done)
#   t projects           List all project names
#   t add "title" [id] [--project name]   Create a new idea
#   t start <id>         Move ready/on-hold task to active
#   t step "desc"        Add a step to the active task
#   t check <n>          Mark step n as complete
#   t note "text"        Append to the active task's work log
#   t pause              Park active task as on-hold
#   t review             Move active task to review
#   t done <id>          Move reviewed task to done
#   t reject <id>        Move reviewed task back to active
#   t ready <id>         Move idea to ready
#   t recent [n]         Recently touched tasks (default: 10)
#   t history [--grep p] Browse or search completed tasks
#
# Assumes:
#   - Run from the project root (where tasks/ lives)
#   - bash 3.2+ (macOS default is fine)
#   - Only standard unix tools: awk, grep, mv, mkdir
# ---------------------------------------------------------------

set -euo pipefail

TASKS_DIR="./tasks"
TODAY=$(date -u +%Y-%m-%d)
NOW=$(date -u +"%Y-%m-%d %H:%MZ")

die() { printf "error: %s\n" "$*" >&2; exit 1; }

# --- Helpers ---

# Create status directories on every run so the tool is self-bootstrapping.
ensure_dirs() {
  for s in active on-hold review ready idea done; do
    mkdir -p "$TASKS_DIR/$s"
  done
}

# Generate a readable slug from a title.
# Drops stop words, keeps first 3 meaningful words, joins with hyphens.
slugify() {
  echo "$1" \
    | tr '[:upper:]' '[:lower:]' \
    | sed 's/[^a-z0-9 ]//g' \
    | tr -s ' ' \
    | sed -E 's/(^| )(a|an|the|to|up|in|on|of|for|and|or|but|is|it|by|at|from|with)( |$)/ /g' \
    | tr -s ' ' \
    | sed 's/^ //;s/ $//' \
    | cut -d' ' -f1-3 \
    | tr ' ' '-'
}

# Find a task file by ID in a specific status directory.
# Searches both the status root and project subdirectories.
find_task_in() {
  local status="$1" id="$2"
  for f in "$TASKS_DIR/$status/"????-??-??-"${id}.md"; do
    [[ -e "$f" ]] && echo "$f" && return 0
  done
  for f in "$TASKS_DIR/$status/"*/????-??-??-"${id}.md"; do
    [[ -e "$f" ]] && echo "$f" && return 0
  done
  return 1
}

# Find a task file by ID across all status directories.
find_task() {
  local id="$1"
  for s in active on-hold review ready idea done; do
    find_task_in "$s" "$id" && return 0
  done
  return 1
}

# Get the single active task file path. Returns 1 if none.
get_active() {
  for f in "$TASKS_DIR/active/"*.md "$TASKS_DIR/active/"*/*.md; do
    [[ -e "$f" ]] && echo "$f" && return 0
  done
  return 1
}

# Extract a scalar frontmatter field (e.g. id, title, created).
get_field() {
  local file="$1" field="$2"
  awk -F': ' -v field="$field" '
    /^---$/ { fm++; next }
    fm == 1 && $1 == field { print substr($0, length(field) + 3); exit }
  ' "$file"
}

# Convert a UTC timestamp (trailing Z) to local time for display.
# Timestamps without a Z are assumed local and passed through unchanged.
to_local() {
  local ts="$1"
  [[ "$ts" != *Z ]] && echo "$ts" && return
  local utc="${ts%Z}"
  if date -d "" &>/dev/null; then
    # GNU/Linux: -d understands the Z suffix directly.
    date -d "${utc}Z" +"%Y-%m-%d %H:%M" 2>/dev/null || echo "$utc"
  else
    # macOS: parse input as UTC (TZ=UTC), then output in the real local timezone.
    TZ=UTC date -jf "%Y-%m-%d %H:%M" "$utc" +%s 2>/dev/null \
      | xargs -I{} date -jf %s {} +"%Y-%m-%d %H:%M" 2>/dev/null \
      || echo "$utc"
  fi
}

# Derive the project name from a task's file path.
# tasks/active/billing/task.md → "billing"
# tasks/active/task.md → ""
get_project() {
  local dir
  dir=$(basename "$(dirname "$1")")
  case "$dir" in
    active|on-hold|review|ready|idea|done) echo "" ;;
    *) echo "$dir" ;;
  esac
}

# Derive the status from a task's file path.
# Handles both root tasks and project-nested tasks.
get_status() {
  local project
  project=$(get_project "$1")
  if [[ -n "$project" ]]; then
    basename "$(dirname "$(dirname "$1")")"
  else
    basename "$(dirname "$1")"
  fi
}

# Die with a helpful error when a task isn't in the expected status.
# Looks up where the task actually is and suggests the right next command.
die_wrong_status() {
  local id="$1" expected="$2"
  local found
  if found=$(find_task "$id"); then
    local status
    status=$(get_status "$found")
    case "$status" in
      idea)    die "task [$id] is an idea — run 't ready $id' to make it ready" ;;
      ready)   die "task [$id] is in ready — run 't start $id' to begin work" ;;
      active)  die "task [$id] is active — run 't review' to move it to review" ;;
      on-hold) die "task [$id] is on hold — run 't start $id' to resume" ;;
      review)  die "task [$id] is in review — run 't done $id' or 't reject $id'" ;;
      done)    die "task [$id] is already done" ;;
    esac
  fi
  die "no task [$id] found"
}

# Append a timestamped entry to a task's log section.
# Log is always the last section so appending to EOF is safe.
log_event() {
  local file="$1" text="$2"
  printf "\n### %s\n\n%s\n" "$NOW" "$text" >> "$file"
}

# Stamp the updated field in frontmatter with current date and time.
# Replaces an existing updated line or inserts one before the closing ---.
touch_task() {
  local file="$1"
  if grep -q '^updated:' "$file"; then
    sed "s/^updated: .*/updated: $NOW/" "$file" > "$file.tmp" && mv "$file.tmp" "$file"
  else
    awk -v stamp="$NOW" '
      /^---$/ && fm++ == 1 { print "updated: " stamp }
      { print }
    ' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
  fi
}

# Move a task file between status directories.
# Preserves project subdirectory and cleans up empty source dirs.
move_task() {
  local file="$1" target_status="$2"
  local project
  project=$(get_project "$file")
  local target_dir="$TASKS_DIR/$target_status${project:+/$project}"
  touch_task "$file"
  mkdir -p "$target_dir"
  mv "$file" "$target_dir/$(basename "$file")"
  # Remove the source project dir if it's now empty.
  # rmdir only removes empty dirs, so this is always safe.
  local source_dir
  source_dir=$(dirname "$file")
  if [[ -n "$project" ]]; then
    rmdir "$source_dir" 2>/dev/null || true
  fi
}

# --- Commands ---

# t / t show <id> — display a task's steps and last log entry
# With no argument, shows the active task. With an ID, shows that task
# regardless of its status.
cmd_show() {
  local file

  if [[ -n "${1:-}" ]]; then
    file=$(find_task "$1") || die "no task [$1] found"
  elif ! file=$(get_active); then
    echo "No active task."
    echo "Run 't list' to see what's available."
    return
  fi

  local id title status project
  id=$(get_field "$file" "id")
  title=$(get_field "$file" "title")
  status=$(get_status "$file")
  project=$(get_project "$file")

  local label="$status"
  [[ -n "$project" ]] && label="$status/$project"
  echo "$label: [$id] $title"
  echo

  awk '
    /^## Steps/ { in_steps=1; next }
    /^## / && in_steps { exit }
    in_steps && /^- \[[ x]\]/ {
      n++
      printf "  %d. %s\n", n, $0
    }
  ' "$file"

  # Show the last log entry for quick context on resume.
  local last_entry
  last_entry=$(awk '
    /^## Log/ { in_log=1; next }
    in_log && /^### / { date=$0; buf=""; next }
    in_log && date && NF { buf=buf sep $0; sep="\n" }
    END { if (buf) print date "\n" buf }
  ' "$file")

  if [[ -n "$last_entry" ]]; then
    echo
    echo "last:"
    echo "$last_entry" | sed 's/^/  /'
  fi
}

# t list [project] — all tasks grouped by status (done excluded)
# When a project name is given, only tasks in that project subdir are shown.
cmd_list() {
  local filter="${1:-}"
  local found=false
  for status in active on-hold review ready idea; do
    local has_header=false
    for f in "$TASKS_DIR/$status/"*.md "$TASKS_DIR/$status/"*/*.md; do
      [[ -e "$f" ]] || continue

      local proj
      proj=$(get_project "$f")

      if [[ -n "$filter" && "$proj" != "$filter" ]]; then
        continue
      fi

      if ! $has_header; then
        echo "$status"
        has_header=true
        found=true
      fi

      local prefix=""
      [[ -n "$proj" ]] && prefix="$proj/"
      echo "  ${prefix}[$(get_field "$f" "id")] $(get_field "$f" "title")"
    done
    $has_header && echo
  done

  if ! $found; then
    if [[ -n "$filter" ]]; then
      echo "No tasks in project \"$filter\"."
    else
      echo "No tasks. Create one with: t add \"title\""
    fi
  fi
}

# t projects — list all distinct project names across every status
# Derived from the filesystem: any subdirectory of a status dir is a project.
cmd_projects() {
  local projects=()
  for s in active on-hold review ready idea done; do
    for d in "$TASKS_DIR/$s/"*/; do
      [[ -d "$d" ]] || continue
      projects+=("$(basename "$d")")
    done
  done

  if [[ ${#projects[@]} -eq 0 ]]; then
    echo "No projects yet. Add one with: t add \"title\" --project name"
    return
  fi

  printf '%s\n' "${projects[@]}" | sort -u
}

# t add "title" [id] [--project name] — create a new idea
# If id is provided, use it as the slug. Otherwise auto-generate from title.
# When --project is given, the task is created in idea/{project}/.
cmd_add() {
  [[ -z "${1:-}" ]] && die "usage: t add \"title\" [id] [--project name]"
  local title="$1"
  shift

  local slug="" project=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project) project="${2:-}"; [[ -z "$project" ]] && die "--project requires a name"; shift 2 ;;
      *)
        if [[ -z "$slug" ]]; then
          slug="$1"; shift
        else
          die "unexpected argument: $1"
        fi
        ;;
    esac
  done

  if [[ -z "$slug" ]]; then
    slug=$(slugify "$title")
  fi
  [[ -z "$slug" ]] && die "couldn't generate ID from: $title"

  find_task "$slug" &>/dev/null && die "task [$slug] already exists"

  local target_dir="$TASKS_DIR/idea${project:+/$project}"
  mkdir -p "$target_dir"

  cat > "$target_dir/${TODAY}-${slug}.md" <<EOF
---
id: $slug
title: $title
context: []
created: $TODAY
---

## Steps

## Log
EOF

  echo "Created $target_dir/${TODAY}-${slug}.md"
}

# t start <id> — move ready/on-hold task to active
cmd_start() {
  [[ -z "${1:-}" ]] && die "usage: t start <id>"
  local id="$1"

  get_active &>/dev/null && die "a task is already active — pause or finish it first"

  local file
  if file=$(find_task_in "ready" "$id"); then
    log_event "$file" "Started"
    move_task "$file" "active"
  elif file=$(find_task_in "on-hold" "$id"); then
    log_event "$file" "Resumed"
    move_task "$file" "active"
  else
    die_wrong_status "$id" "ready"
  fi

  echo "Started [$id]"
}

# t step "desc" — add a step to the active task
cmd_step() {
  [[ -z "${1:-}" ]] && die "usage: t step \"description\""
  local desc="$1"

  local file
  file=$(get_active) || die "no active task"

  # Two-pass approach: find where to insert, then insert.
  # The step goes after the last "- [" line in the Steps section,
  # or right after "## Steps" if no steps exist yet.
  local insert_after
  insert_after=$(awk '
    /^## Steps/ { in_steps=1; header=NR; next }
    in_steps && /^## / { exit }
    in_steps && /^- \[/ { last=NR }
    END { print (last ? last : header) }
  ' "$file")

  awk -v line="$insert_after" -v step="- [ ] $desc" '
    { print }
    NR == line { print step }
  ' "$file" > "$file.tmp" && mv "$file.tmp" "$file"

  touch_task "$file"
  local n
  n=$(grep -c '^- \[' "$file" 2>/dev/null || echo 0)
  echo "Added step $n: $desc"
}

# t check <n> — mark step n as complete
cmd_check() {
  [[ -z "${1:-}" ]] && die "usage: t check <step-number>"
  local n="$1"
  [[ "$n" =~ ^[0-9]+$ ]] || die "step number must be a positive integer"

  local file
  file=$(get_active) || die "no active task"

  # Walk through checkbox lines, replace [ ] with [x] on the nth match.
  awk -v target="$n" '
    /^- \[[ x]\]/ {
      count++
      if (count == target) sub(/\[ \]/, "[x]")
    }
    { print }
  ' "$file" > "$file.tmp" && mv "$file.tmp" "$file"

  touch_task "$file"
  echo "Checked step $n"
}

# t note "text" — append to the active task's work log
cmd_note() {
  [[ -z "${1:-}" ]] && die "usage: t note \"text\""
  local text="$1"

  local file
  file=$(get_active) || die "no active task"

  log_event "$file" "$text"

  touch_task "$file"
  echo "Noted."
}

# t pause — park active task as on-hold
cmd_pause() {
  local file
  file=$(get_active) || die "no active task"

  local id
  id=$(get_field "$file" "id")
  log_event "$file" "Paused"
  move_task "$file" "on-hold"
  echo "Paused [$id] — moved to on-hold"
}

# t review — move active task to review
cmd_review() {
  local file
  file=$(get_active) || die "no active task"

  local id
  id=$(get_field "$file" "id")
  log_event "$file" "Moved to review"
  move_task "$file" "review"
  echo "[$id] moved to review"
}

# t done <id> — move reviewed task to done
cmd_done() {
  [[ -z "${1:-}" ]] && die "usage: t done <id>"
  local id="$1"

  local file
  file=$(find_task_in "review" "$id") || die_wrong_status "$id" "review"
  log_event "$file" "Done"
  move_task "$file" "done"
  echo "[$id] done"
}

# t reject <id> — send reviewed task back to active
cmd_reject() {
  [[ -z "${1:-}" ]] && die "usage: t reject <id>"
  local id="$1"

  get_active &>/dev/null && die "a task is already active — pause or finish it first"

  local file
  file=$(find_task_in "review" "$id") || die_wrong_status "$id" "review"
  log_event "$file" "Rejected — back to active"
  move_task "$file" "active"
  echo "[$id] rejected — back to active"
}

# t ready <id> — mark idea as ready to work on
cmd_ready() {
  [[ -z "${1:-}" ]] && die "usage: t ready <id>"
  local id="$1"

  local file
  file=$(find_task_in "idea" "$id") || die_wrong_status "$id" "idea"
  move_task "$file" "ready"
  echo "[$id] marked as ready"
}

# t history [--grep pattern] — browse or search completed tasks
cmd_history() {
  local pattern=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --grep) pattern="${2:-}"; shift 2 ;;
      *) die "unknown option: $1" ;;
    esac
  done

  local found=false
  for f in "$TASKS_DIR/done/"*.md "$TASKS_DIR/done/"*/*.md; do
    [[ -e "$f" ]] || continue

    if [[ -n "$pattern" ]]; then
      grep -qi "$pattern" "$f" 2>/dev/null || continue
    fi

    found=true
    local proj
    proj=$(get_project "$f")
    local prefix=""
    [[ -n "$proj" ]] && prefix="$proj/"
    echo "  ${prefix}[$(get_field "$f" "id")] $(get_field "$f" "title")"
  done

  $found || echo "No completed tasks${pattern:+ matching \"$pattern\"}."
}

# t recent [n] — show recent log entries across all tasks, sorted by
# timestamp (most recent first). Defaults to 10 entries.
# Parses "### timestamp" headers and the text that follows them from
# every task's Log section, producing a unified timeline.
cmd_recent() {
  local limit="${1:-10}"

  # Collect all log entries into a temp file: "timestamp\t[id] text"
  # Using awk per file with the task ID injected, then merging.
  local tmpfile
  tmpfile=$(mktemp)

  for s in active on-hold review ready idea done; do
    for f in "$TASKS_DIR/$s/"*.md "$TASKS_DIR/$s/"*/*.md; do
      [[ -e "$f" ]] || continue

      local id
      id=$(get_field "$f" "id")

      # Extract "timestamp\t[id] text" lines from the Log section.
      awk -v id="$id" '
        /^## Log/ { in_log=1; next }
        /^## / && in_log { exit }
        in_log && /^### / {
          ts = substr($0, 5)
          text = ""
          next
        }
        in_log && ts && NF && !text {
          text = $0
          if (length(text) > 60) text = substr(text, 1, 57) "..."
          printf "%s\t[%s] %s\n", ts, id, text
          ts = ""
        }
      ' "$f" >> "$tmpfile"

    done
  done

  if [[ ! -s "$tmpfile" ]]; then
    echo "No recent activity."
    rm -f "$tmpfile"
    return
  fi

  sort -r "$tmpfile" | head -n "$limit" | while IFS='	' read -r ts desc; do
    printf "  %-16s %s\n" "$(to_local "$ts")" "$desc"
  done

  rm -f "$tmpfile"
}

# --- Main ---

ensure_dirs

case "${1:-}" in
  "")       cmd_show ;;
  show)     cmd_show "${2:-}" ;;
  list)     cmd_list "${2:-}" ;;
  projects) cmd_projects ;;
  add)      shift; cmd_add "$@" ;;
  start)    cmd_start "${2:-}" ;;
  step)     cmd_step "${2:-}" ;;
  check)    cmd_check "${2:-}" ;;
  note)     cmd_note "${2:-}" ;;
  pause)    cmd_pause ;;
  review)   cmd_review ;;
  done)     cmd_done "${2:-}" ;;
  reject)   cmd_reject "${2:-}" ;;
  ready)    cmd_ready "${2:-}" ;;
  recent)   cmd_recent "${2:-}" ;;
  history)  shift; cmd_history "$@" ;;
  help)     head -30 "$0" | tail -27 ;;
  *)        die "unknown command: $1" ;;
esac
