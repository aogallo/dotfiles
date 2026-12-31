#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$(cd "${BASH_SOURCE[0]%/*}" && pwd)"
SOURCE="$ROOT_DIR/lazygit/config.yml"
TARGET="$HOME/Library/Application Support/lazygit/config.yml"
BACKUP_DIR="$HOME/.dotfiles_backup/lazygit"
MARKER='# managed by dotfiles-installer'
DRY_RUN=1
APPLY=0
BACKUP=0
REMOVE=0
changed=0
skipped=0
failed=0
backup_paths=()

usage() {
  cat <<'EOF'
Usage: setup/link-lazygit-config.sh [--dry-run] [--apply] [--backup] [--remove]

Safely manages Lazygit's active config by generating it from lazygit/config.yml
and resolving os.editPreset with setup/resolve-editor.sh. Default mode is --dry-run.
Use --apply --backup to protect and replace an unmanaged active config.
Use --remove to remove only a config marked as managed by this repository.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --apply) APPLY=1; DRY_RUN=0 ;;
    --backup) BACKUP=1 ;;
    --remove) REMOVE=1; DRY_RUN=0 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if [[ "$REMOVE" -eq 1 && "$APPLY" -eq 1 ]]; then
  printf 'Use either --apply or --remove, not both.\n' >&2
  exit 2
fi

if [[ ! -f "$SOURCE" ]]; then
  printf 'Missing source config: %s\n' "$SOURCE" >&2
  exit 2
fi

RESOLVED_EDITOR="$("$SCRIPT_DIR/resolve-editor.sh")"

print_action() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf 'dry-run  %s\n' "$*"
  else
    printf 'run      %s\n' "$*"
  fi
}

record_skip() {
  skipped=$((skipped + 1))
  printf 'skip     %s\n' "$*"
}

record_failure() {
  failed=$((failed + 1))
  printf 'failed   %s\n' "$*" >&2
}

is_managed_target() {
  [[ -f "$TARGET" && ! -L "$TARGET" ]] && [[ "$(< "$TARGET")" == *"$MARKER"* ]]
}

target_state() {
  if is_managed_target; then
    printf 'repo-managed'
  elif [[ -e "$TARGET" || -L "$TARGET" ]]; then
    printf 'unmanaged'
  else
    printf 'missing'
  fi
}

print_summary() {
  local path
  printf '\nSummary: %d changed, %d skipped, %d failed\n' "$changed" "$skipped" "$failed"
  if [[ "${#backup_paths[@]}" -gt 0 ]]; then
    for path in "${backup_paths[@]}"; do
      printf 'Summary: backup %s\n' "$path"
    done
  fi
}

generate_content() {
  local line replaced=0
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" =~ ^[[:space:]]*editPreset:[[:space:]]*nvim[[:space:]]*$ ]]; then
      printf '%s\n' "${line/nvim/$RESOLVED_EDITOR}"
      replaced=$((replaced + 1))
    else
      printf '%s\n' "$line"
    fi
  done <"$SOURCE"
  [[ "$replaced" -eq 1 ]] || return 1
}

backup_target() {
  local timestamp backup_path
  timestamp="$(date +%Y%m%d-%H%M%S)"
  backup_path="$BACKUP_DIR/config.yml-$timestamp"

  print_action mkdir -p "$BACKUP_DIR"
  print_action mv "$TARGET" "$backup_path"

  if [[ "$DRY_RUN" -eq 0 ]]; then
    mkdir -p "$BACKUP_DIR"
    mv "$TARGET" "$backup_path"
  fi

  backup_paths+=("$backup_path")
  changed=$((changed + 1))
  printf 'backup   %s\n' "$backup_path"
}

printf 'Lazygit config linker\n'
printf 'Mode: %s\n' "$([[ "$REMOVE" -eq 1 ]] && printf remove || ([[ "$DRY_RUN" -eq 1 ]] && printf dry-run || printf apply))"
printf 'Source: %s\n' "${SOURCE#$ROOT_DIR/}"
printf 'Target: %s\n' "$TARGET"
printf 'Editor: %s\n' "$RESOLVED_EDITOR"
printf 'State: %s\n\n' "$(target_state)"

if [[ "$REMOVE" -eq 1 ]]; then
  if is_managed_target; then
    print_action rm "$TARGET"
    if [[ "$DRY_RUN" -eq 0 ]]; then
      rm "$TARGET"
    fi
    changed=$((changed + 1))
    print_summary
    exit 0
  fi

  if [[ -e "$TARGET" || -L "$TARGET" ]]; then
    record_failure "refusing to remove config not managed by this repository: $TARGET"
    print_summary
    exit 1
  fi

  record_skip 'nothing to remove'
  print_summary
  exit 0
fi

GENERATED="$(generate_content)" || {
  record_failure "source config must contain exactly one canonical editPreset: nvim entry: ${SOURCE#$ROOT_DIR/}"
  print_summary
  exit 1
}

if is_managed_target; then
  if [[ "$(< "$TARGET")" == "$GENERATED" ]]; then
    record_skip 'generated target already up to date'
    print_summary
    exit 0
  fi
elif [[ -e "$TARGET" || -L "$TARGET" ]]; then
  printf 'conflict target exists and is not managed by this repository: %s\n' "$TARGET" >&2
  if [[ "$BACKUP" -ne 1 ]]; then
    if [[ "$APPLY" -eq 1 ]]; then
      record_failure "rerun with --apply --backup to move it to $BACKUP_DIR before generating"
      print_summary
      exit 1
    fi
    record_skip 'backup required before apply; rerun with --apply --backup'
    print_summary
    exit 0
  fi
  backup_target
fi

if [[ "$APPLY" -ne 1 ]]; then
  print_action generate "$TARGET" "(editor=$RESOLVED_EDITOR)"
  record_skip 'dry-run only; no files changed'
  print_summary
  exit 0
fi

print_action generate "$TARGET" "(editor=$RESOLVED_EDITOR)"
mkdir -p "$(dirname "$TARGET")"
printf '%s\n' "$GENERATED" >"$TARGET.tmp.$$"
mv "$TARGET.tmp.$$" "$TARGET"
changed=$((changed + 1))

print_summary
exit 0
