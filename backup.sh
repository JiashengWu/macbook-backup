#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# ==== CONFIG ====
SRC_ROOT="${SRC_ROOT:-$HOME}"
SRC_PATHS=()
DST_ROOT="${DST_ROOT:-$PWD}"
EXTRA_RSYNC_OPTS=()
# ===============

usage() {
    cat <<EOF
Prerequisites:
  \$ brew install coreutils rsync

Usage:
  \$ ${0} help
  \$ ${0} create-runner
  \$ ${0} run

Alternative:
  \$ bash <(curl -fsSL https://raw.githubusercontent.com/JiashengWu/macbook-backup/refs/heads/main/backup.sh)

EOF
}

# Log utilities
BOLD_RED=$'\033[1;31m'
BOLD_YELLOW=$'\033[1;33m'
BOLD=$'\033[1m'
RESET=$'\033[0m'
_timestamp() { gdate -u +"%Y-%m-%dT%H:%M:%S.%3NZ"; }
_timestamp_safe() { printf '%s' "$(_timestamp)" | tr -c 'A-Za-z0-9_-' '-'; }
echo_info() { printf '%s %s %s%s\n' "${BOLD}$(_timestamp)" '[INFO_]' "$*" "${RESET}"; }
echo_warn() { printf '%s %s %s%s\n' "${BOLD_YELLOW}$(_timestamp)" '[WARN_]' "$*" "${RESET}"; }
echo_error() { printf '%s %s %s%s\n' "${BOLD_RED}$(_timestamp)" '[ERROR]' "$*" "${RESET}" >&2; }
echo_fatal() { printf '%s %s %s%s\n' "${BOLD_RED}$(_timestamp)" '[FATAL]' "$*" "${RESET}" >&2 && exit 1; }
echo_banner() { tput smso && echo '################################################################################' && echo "# $*" && tput rmso; }

# Prerequisites
_check() { command -v "$1" >/dev/null 2>&1 || echo_fatal "'$1' not found, run with '--help' to see usage."; }
check_gdate() { _check gdate; }
check_rsync() {
    _check rsync
    local ver
    ver="$(LC_ALL=C rsync --version 2>/dev/null | awk 'BEGIN{IGNORECASE=1} /^[[:space:]]*rsync[[:space:]]+version[[:space:]]/ {print $3; exit}' || true)"
    [[ -n "$ver" ]] || echo_fatal 'Could not parse rsync version.'
    [[ "${ver%%.*}" -ge 3 ]] || echo_fatal "rsync >= 3 required, found $ver"
}

create_runner() {
    local runner_file
    runner_file="backup-runner-$(_timestamp_safe).sh"
    [[ ! -e "$runner_file" ]] || echo_fatal "'${runner_file}' already exists"
    cat >"$runner_file" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

tmp=$(mktemp)
curl -fsSL https://raw.githubusercontent.com/JiashengWu/macbook-backup/refs/heads/main/backup.sh >"$tmp"
source "$tmp"
rm -f "$tmp"

# Backup from...
SRC_ROOT="${SRC_ROOT:-$HOME}"
SRC_PATHS=(
    Foo
    Bar
)

# Backup to...
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)"
DST_ROOT="${DST_ROOT:-$SCRIPT_DIR}"

# Extra options for 'rsync'
EXTRA_RSYNC_OPTS=(
    --delete # Enable this option to mirror rather than incremental backup
    --exclude=.DS_Store
)

# Run!
main "$@"
EOF
    chmod +x "$runner_file"
    echo_info "Created runner at '${runner_file}' with the content below."
    cat "$runner_file"
    echo_info 'Optionally can rename it if preferred.'
    echo "  \$ mv ${runner_file} backup-runner.sh"
    echo_info 'Then start with its usage.'
    echo "  \$ ./backup-runner.sh --help"
}

run_rsync() {
    local rel src dst
    for rel in "${SRC_PATHS[@]}"; do
        # Bad case (absolute path)
        [[ "$rel" = /* ]] && { echo_warn "Skip '${rel}' (absolute path)" && continue; }
        # Bad case (missing at source)
        src="${SRC_ROOT%/}/${rel}"
        dst="${DST_ROOT%/}/${rel}"
        [[ -e "$src" ]] || { echo_warn "Skip '${rel}' (missing at source)" && continue; }
        # Good case
        echo_info "Sync '${src}' -> '${dst}'"
        mkdir -p -- "$(dirname "$dst")"
        local -a cmd=(rsync "$@")
        set -x
        LC_ALL="${LC_ALL:-en_US.UTF-8}" LANG="${LANG:-en_US.UTF-8}" "${cmd[@]}" -- "$src"/ "$dst"/ || true
        set +x
        echo
    done
}

run_backup() {
    echo_banner 'Metadata'
    echo_info "SRC_ROOT=${SRC_ROOT}"
    echo_info "DST_ROOT=${DST_ROOT}"
    case "$DST_ROOT" in
    "$SRC_ROOT" | "$SRC_ROOT"/*) echo_fatal 'DST_ROOT cannot be inside SRC_ROOT' ;;
    esac
    mkdir -p -- "$DST_ROOT"

    local -a RSYNC_OPTS=(
        '-a'
        '--human-readable'
        '--info=progress2,stats'
        '--itemize-changes'
        '--protect-args'
        "${EXTRA_RSYNC_OPTS[@]}"
    )
    echo_info "RSYNC_OPTS=$(printf '%s ' "${RSYNC_OPTS[@]}")"

    echo_banner 'Backup (Dry-Run)'
    run_rsync "${RSYNC_OPTS[@]}" --dry-run

    echo_banner 'Backup (Real Run)'
    read -r -p 'Proceed with REAL RUN and apply these changes? [y/N]: ' ans || true
    [[ $ans == [Yy] ]] || { echo_info 'Aborted.' && exit 0; }
    run_rsync "${RSYNC_OPTS[@]}"
    echo_info 'Done.'
}

main() {
    check_gdate
    check_rsync

    local action="${1:-help}"
    [[ $# -gt 0 ]] && shift
    case "$action" in
    help | -h | --help) usage ;;
    create-runner) create_runner "$@" ;;
    run) run_backup "$@" ;;
    *) echo_fatal "Unknown action '$action', run with '--help' to see usage." ;;
    esac
}

if [[ "${BASH_SOURCE[0]:-}" == "$0" ]]; then
    main "$@"
fi
