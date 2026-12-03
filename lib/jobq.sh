# shellcheck shell=bash
# File-backed job queue primitives.

jobq_die() {
  printf 'jobq: %s\n' "$*" >&2
  return 1
}

jobq_usage() {
  cat <<'USAGE'
usage: jobq [-C DIR] COMMAND [ARGS]

Commands:
  init
  enqueue NAME [PAYLOAD]
  claim [WORKER]
  done ID
  fail ID
  list [queue|claimed|done|failed]

Environment:
  JOBQ_HOME   Queue home directory (default: .jobq)
USAGE
}

jobq_now() {
  date +%s
}

jobq_valid_id() {
  [[ $1 =~ ^[a-z0-9][a-z0-9-]{0,63}$ ]]
}

jobq_field() {
  local file=$1
  local key=$2
  [[ -f $file ]] || return 1
  sed -n "s/^${key}=//p" "$file" | head -n 1
}

jobq_init() {
  local home=$1
  [[ -n $home ]] || {
    jobq_die 'queue home is empty'
    return 2
  }
  mkdir -p "$home/queue" "$home/claimed" "$home/done" "$home/failed"
}

jobq_new_id() {
  local home=$1
  local id
  while :; do
    id="j-$(jobq_now)-${RANDOM}"
    if [[ ! -e "$home/queue/$id.job" &&
          ! -e "$home/claimed/$id.claim" &&
          ! -e "$home/done/$id.done" &&
          ! -e "$home/failed/$id.fail" ]]; then
      printf '%s\n' "$id"
      return 0
    fi
  done
}

jobq_enqueue() {
  local home=$1
  local name=$2
  local payload=${3:-}
  [[ -n $name ]] || {
    jobq_die 'job name is required'
    return 2
  }
  [[ $name =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] || {
    jobq_die "invalid job name: $name"
    return 2
  }
  [[ $payload != *$'\n'* ]] || {
    jobq_die 'payload must be a single line'
    return 2
  }
  jobq_init "$home" || return 1
  local id
  id=$(jobq_new_id "$home") || return 1
  local file="$home/queue/$id.job"
  {
    printf 'id=%s\n' "$id"
    printf 'name=%s\n' "$name"
    printf 'payload=%s\n' "$payload"
    printf 'created=%s\n' "$(jobq_now)"
  } > "$file" || return 1
  printf '%s\n' "$id"
}

jobq_claim() {
  local home=$1
  local worker=${2:-worker}
  jobq_init "$home" || return 1
  local file
  local id
  local dest
  while IFS= read -r file; do
    id=${file##*/}
    id=${id%.job}
    dest="$home/claimed/$id.claim"
    if mv "$file" "$dest" 2>/dev/null; then
      printf 'worker=%s\nclaimed=%s\n' "$worker" "$(jobq_now)" >> "$dest"
      printf '%s\n' "$id"
      return 0
    fi
  done < <(find "$home/queue" -maxdepth 1 -type f -name '*.job' -print | sort)
  return 1
}

jobq_done() {
  local home=$1
  local id=$2
  jobq_valid_id "$id" || {
    jobq_die "invalid job id: $id"
    return 1
  }
  local src="$home/claimed/$id.claim"
  local dst="$home/done/$id.done"
  [[ -f $src ]] || {
    jobq_die "job not claimed: $id"
    return 1
  }
  mv "$src" "$dst" || return 1
  printf 'done=%s\n' "$(jobq_now)" >> "$dst"
}

jobq_fail() {
  local home=$1
  local id=$2
  jobq_valid_id "$id" || {
    jobq_die "invalid job id: $id"
    return 1
  }
  local src="$home/claimed/$id.claim"
  local dst="$home/failed/$id.fail"
  [[ -f $src ]] || {
    jobq_die "job not claimed: $id"
    return 1
  }
  mv "$src" "$dst" || return 1
  printf 'failed=%s\n' "$(jobq_now)" >> "$dst"
}

jobq_list() {
  local home=$1
  local state=${2:-queue}
  case $state in
    queue|claimed|done|failed) ;;
    *)
      jobq_die "unknown state: $state"
      return 1
      ;;
  esac
  local dir="$home/$state"
  [[ -d $dir ]] || return 0
  local file
  local base
  local id
  while IFS= read -r file; do
    base=${file##*/}
    id=${base%%.*}
    printf '%s\t%s\n' "$id" "$(jobq_field "$file" name)"
  done < <(find "$dir" -maxdepth 1 -type f -print | sort)
}

jobq_main() {
  local home=${JOBQ_HOME:-$PWD/.jobq}
  local cmd=
  while (($# > 0)); do
    case $1 in
      -C|--home)
        if (($# < 2)); then
          jobq_usage >&2
          return 2
        fi
        home=$2
        shift 2
        ;;
      -h|--help)
        jobq_usage
        return 0
        ;;
      --)
        shift
        break
        ;;
      -*)
        jobq_die "unknown option: $1"
        return 2
        ;;
      *)
        cmd=$1
        shift
        break
        ;;
    esac
  done
  if [[ -z $cmd ]]; then
    jobq_usage >&2
    return 2
  fi
  case $cmd in
    init)
      jobq_init "$home"
      ;;
    enqueue)
      if (($# < 1 || $# > 2)); then
        jobq_usage >&2
        return 2
      fi
      jobq_enqueue "$home" "$@"
      ;;
    claim)
      if (($# > 1)); then
        jobq_usage >&2
        return 2
      fi
      jobq_claim "$home" "${1:-worker}"
      ;;
    done)
      if (($# != 1)); then
        jobq_usage >&2
        return 2
      fi
      jobq_done "$home" "$1"
      ;;
    fail)
      if (($# != 1)); then
        jobq_usage >&2
        return 2
      fi
      jobq_fail "$home" "$1"
      ;;
    list)
      if (($# > 1)); then
        jobq_usage >&2
        return 2
      fi
      jobq_list "$home" "${1:-queue}"
      ;;
    *)
      jobq_die "unknown command: $cmd"
      return 2
      ;;
  esac
}
