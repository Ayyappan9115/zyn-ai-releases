#!/usr/bin/env bash
# Updates a Zyn AI server that runs under Docker Compose, or as a rootless Podman service, and can take it back. A
# server cannot replace its own container, so this runs on the host, beside the Compose file:
#
#   ./update.sh                        to the stable version
#   ./update.sh --version X.Y.Z        to that version
#   ./update.sh --check                say what a run would do; change nothing
#   ./update.sh --rollback             back to the version and data from before the last update (asks first; --yes)
#   ./update.sh --allow-older          also to an older version, with the data copied first
#   ./update.sh --replace-local-build  also over an image that was built on this server
#   ./update.sh --dir PATH             an install somewhere else
#
# The data is copied into a new volume and checked file by file before the new version starts, and put back with the
# old version when the new one does not work.
set -uo pipefail

REPOSITORY=ghcr.io/ayyappan9115/zyn-ai
KEEP_TAG=zynai-before-update:local
JOURNAL_KEYS="phase target target_id version previous previous_id previous_version data backup engine caddy running started project"

# ZYNAI_<name>, else the second argument.
setting() {
  local name=ZYNAI_$1
  printf '%s' "${!name:-${2-}}"
}

seconds_setting() {
  local value
  value=$(setting "$1" "$2")
  [[ $value =~ ^[0-9]+$ ]] || value=$2
  printf '%s' "$value"
}

# ---- output ----------------------------------------------------------------------------------------------------------

# Set once this run holds the lock; only then is anything written under .update.
locked=''

log_file() {
  if [ -n "$locked" ] && [ -d .update ] && [ ! -L .update ] && [ ! -L .update/update.log ]; then
    printf '.update/update.log'
  else
    printf '/dev/null'
  fi
}

say() {
  local file
  printf '%s\n' "$*" 2>/dev/null
  file=$(log_file)
  [ "$file" = /dev/null ] || printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >>"$file" 2>/dev/null
  return 0
}

# Runs a command with its output in the log only.
logged() { "$@" >>"$(log_file)" 2>&1; }

refuse() {
  say "$*"
  exit 4
}

usage() {
  cat <<'EOF'
Usage: ./update.sh [options]
  (no option)            update to the stable version
  --version X.Y.Z        update to that version
  --image REF            update to that exact image
  --check                say what a run would do; change nothing
  --rollback             go back to before the last update (asks first)
  --yes, -y              with --rollback: do not ask
  --allow-older          also to an older version, with the data copied first
  --replace-local-build  also replace an image built on this server
  --dir PATH             the install folder
  --print-target         print the image and version a run would take
  -h, --help             show this help
EOF
}

bad_usage() {
  printf '%s\n' "$1" >&2
  usage >&2
  exit 4
}

# ---- arguments -------------------------------------------------------------------------------------------------------

opt_version=''
opt_image=''
opt_dir=''
opt_check=''
opt_rollback=''
opt_allow_older=''
opt_replace_local=''
opt_yes=''
opt_print=''

value_option() {
  local ref_pattern='^[A-Za-z0-9._:/@-]+$' version_pattern='^[0-9]+\.[0-9]+\.[0-9]+$'
  case $1 in
    --version)
      opt_version=${2#v}
      [[ $opt_version =~ $version_pattern ]] || bad_usage "--version takes a released version, like 1.2.3"
      ;;
    --image)
      opt_image=$2
      [[ $opt_image =~ $ref_pattern ]] || bad_usage "--image takes an image reference"
      ;;
    --dir) opt_dir=$2 ;;
  esac
}

parse_args() {
  while [ $# -gt 0 ]; do
    case $1 in
      --version | --image | --dir)
        { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "$1 needs a value"
        value_option "$1" "$2"
        shift
        ;;
      --check) opt_check=1 ;;
      --rollback) opt_rollback=1 ;;
      --allow-older) opt_allow_older=1 ;;
      --replace-local-build) opt_replace_local=1 ;;
      --yes | -y) opt_yes=1 ;;
      --print-target) opt_print=1 ;;
      -h | --help)
        usage
        exit 0
        ;;
      *) bad_usage "unknown option: $1" ;;
    esac
    shift
  done
}

# ---- the install folder ----------------------------------------------------------------------------------------------

holds_install() { [ -f "$1/docker-compose.yml" ] || [ -f "$1/compose.yaml" ] || [ -f "$1/podman.unit" ]; }

default_dir() {
  local own
  own=$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd) || own=$PWD
  if holds_install "$own"; then
    printf '%s' "$own"
  elif [ -f /opt/zynai/compose.yaml ]; then
    printf /opt/zynai
  else
    printf '%s' "$own"
  fi
}

enter_install() {
  [ -n "$opt_dir" ] || opt_dir=$(setting INSTALL_DIR)
  [ -n "$opt_dir" ] || opt_dir=$(default_dir)
  if ! cd -- "$opt_dir" 2>/dev/null; then
    say "There is no install folder $opt_dir. Nothing was changed."
    exit 4
  fi
  install_dir=$PWD
}

owner_of() { ls -nd -- "$1" 2>/dev/null | awk '{ print $3 }'; }

# A run the app asked for: the server can write into this folder, so nothing in it may lead elsewhere.
refuse_links() {
  local path owner
  for path in .update .update/journal .update/journal.tmp .update/last .update/last.tmp .update/lock .update/update.log \
    .update/env.before .update/env.absent .env .env.update.tmp; do
    [ ! -L "$path" ] || refuse "$install_dir/$path is a link, so an update asked for by the app will not touch it. Nothing was changed."
  done
  [ -e .update ] || return 0
  owner=$(owner_of .update)
  [ "$owner" = "$(id -u)" ] || [ "$owner" = "$(owner_of .)" ] ||
    refuse "$install_dir/.update belongs to another user. Nothing was changed."
}

# ---- .env ------------------------------------------------------------------------------------------------------------

env_value() {
  local value
  [ -r .env ] || return 0
  value=$(sed -n "s/^$1=//p" .env | tail -n 1 | tr -d '\r')
  value=${value#\"}
  printf '%s' "${value%\"}"
}

pinned_image() { env_value ZYNAI_IMAGE; }

# Puts line $2 (empty: nothing) in place of the lines matching the awk pattern $1, keeping the rest and the mode.
env_replace() {
  if [ -f .env ]; then
    cp -p .env .env.update.tmp &&
      awk -v pattern="$1" -v line="$2" '
        $0 ~ pattern { if (line != "" && !put) { print line; put = 1 } next }
        { print }
        END { if (line != "" && !put) print line }
      ' .env >.env.update.tmp &&
      mv -f .env.update.tmp .env
  elif [ -n "$2" ]; then
    (umask 077 && printf '%s\n' "$2" >.env.update.tmp) && mv -f .env.update.tmp .env
  fi
}

set_image() { env_replace '^ZYNAI_IMAGE=' "ZYNAI_IMAGE=$1"; }

compose_files() { printf '%s' "${COMPOSE_FILE:-$(env_value COMPOSE_FILE)}"; }

sandboxed() { [[ $(compose_files) == *compose.box.yaml* ]]; }

drop_box_file() {
  local rest
  rest=$(compose_files | tr ':' '\n' | grep -v 'compose\.box\.yaml$' | paste -s -d : -)
  [ -z "${COMPOSE_FILE:-}" ] || export COMPOSE_FILE="$rest"
  [ -n "${COMPOSE_FILE:-}" ] || unset COMPOSE_FILE
  env_replace '^COMPOSE_FILE=' "${rest:+COMPOSE_FILE=$rest}"
}

# ---- Docker or Podman ------------------------------------------------------------------------------------------------

by_runner=0
runtime=docker
runtime_name=Docker
unit=''
unit_file=''
service=zynai

detect_runtime() {
  [ -f podman.unit ] || return 0
  runtime=podman
  runtime_name=Podman
  IFS= read -r unit_file <podman.unit || true
  unit=${unit_file##*/}
  unit=${unit%.container}
}

podman_ready() {
  local uid
  uid=$(id -u)
  [ "$uid" != 0 ] || refuse "This server runs under Podman, which belongs to the user who installed it: run without sudo, as that user."
  if [ -z "${XDG_RUNTIME_DIR:-}" ] && [ -d "/run/user/$uid" ]; then export XDG_RUNTIME_DIR="/run/user/$uid"; fi
  command -v podman >/dev/null 2>&1 || refuse "Podman is not installed for this user. Nothing was changed."
  systemctl --user show-environment >/dev/null 2>&1 || refuse "This user's systemd is not running (log in as that user directly). Nothing was changed."
  [ -f "$unit_file" ] || refuse "The service file $unit_file is missing. Nothing was changed."
  if command -v loginctl >/dev/null 2>&1 && [ "$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)" = no ]; then
    say "Note: linger is off, so the server stops when you log out (sudo loginctl enable-linger $(id -un))."
  fi
}

requirements() {
  if [ "$runtime" = podman ]; then
    podman_ready
    return 0
  fi
  docker compose version >/dev/null 2>&1 || refuse "Docker Compose is needed and did not answer. Nothing was changed."
  [ -f docker-compose.yml ] || [ -f compose.yaml ] || [ -n "${COMPOSE_FILE:-}" ] ||
    refuse "There is no Compose file in $install_dir. Nothing was changed."
}

choose_service() {
  [ "$runtime" = docker ] || return 0
  service=$(setting UPDATE_SERVICE)
  [ -z "$service" ] || return 0
  service=zynai
}

run_helper() {
  local label=(--rm --network none --user 0:0 --label com.zynai.role=update-helper --entrypoint sh)
  if [ "$runtime" = podman ]; then
    # The data folder's SELinux label is the server's alone.
    podman run --security-opt label=disable "${label[@]}" "$@"
  else
    docker run "${label[@]}" "$@"
  fi
}

server_id() {
  if [ "$runtime" = podman ]; then
    podman ps -aq --filter "name=^$unit\$" 2>/dev/null | head -n 1
  else
    docker compose ps -aq "$service" 2>/dev/null | head -n 1
  fi
}

inside() {
  if [ "$runtime" = podman ]; then
    podman exec "$unit" "$@"
  else
    docker compose exec -T "$service" "$@"
  fi
}

stop_server() {
  if [ "$runtime" = podman ]; then
    systemctl --user stop "$unit.service"
  else
    docker compose stop
  fi
}

# Writes the image .env names into the Quadlet file, the only place the service reads it from.
write_unit_image() {
  local image pattern='^[A-Za-z0-9/:._@-]+$'
  image=$(pinned_image)
  [[ $image =~ $pattern ]] && grep -q '^Image=' "$unit_file" &&
    cp -p "$unit_file" "$unit_file.tmp" && sed "s|^Image=.*|Image=$image|" "$unit_file" >"$unit_file.tmp" &&
    mv -f "$unit_file.tmp" "$unit_file"
}

# start_server [force]: force makes new containers, so a restart count from a failed start is not carried over.
start_server() {
  if [ "$runtime" = podman ]; then
    write_unit_image && systemctl --user daemon-reload && systemctl --user restart "$unit.service"
  else
    docker compose up -d --no-build ${1:+--force-recreate}
  fi
}

stop_command() {
  if [ "$runtime" = podman ]; then printf 'systemctl --user stop %s.service' "$unit"; else printf 'docker compose stop'; fi
}

start_command() {
  if [ "$runtime" = podman ]; then printf 'systemctl --user start %s.service' "$unit"; else printf 'docker compose up -d'; fi
}

log_command() {
  if [ "$runtime" = podman ]; then printf 'journalctl --user -t %s' "$unit"; else printf 'docker compose logs %s' "$service"; fi
}

last_log_line() {
  if [ "$runtime" = podman ]; then
    journalctl --user -t "$unit" -n 40 -o cat 2>/dev/null | grep -Ev '^[0-9a-f]{64}$'
  else
    docker compose logs --no-log-prefix --tail 40 "$service" 2>/dev/null
  fi | grep -v '^[[:space:]]*$' | tail -n 1 | cut -c 1-300
}

# Verified: the server's container is gone or not running.
stop_and_check() {
  local id
  logged stop_server || return 1
  id=$(server_id)
  [ -z "$id" ] || [ "$("$runtime" inspect -f '{{.State.Running}}' "$id" 2>/dev/null)" = false ]
}

inspect_container() { "$runtime" inspect -f "$1" "$2" 2>/dev/null; }

image_id() { "$runtime" image inspect -f '{{.Id}}' "$1" 2>/dev/null; }

# The version an image was released as, or nothing (a build of main is labelled with its branch).
label_version() {
  local label pattern='^v?[0-9]+\.[0-9]+\.[0-9]+$'
  label=$("$runtime" image inspect -f '{{index .Config.Labels "org.opencontainers.image.version"}}' "$1" 2>/dev/null) || return 0
  [[ $label =~ $pattern ]] && printf '%s' "${label#v}"
  return 0
}

published_ref() {
  "$runtime" image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$1" 2>/dev/null |
    grep "^$REPOSITORY@sha256:" | head -n 1
}

has_sandbox() {
  "$runtime" image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$1" 2>/dev/null |
    grep -x ZYNAI_SERVER_IMAGE=1 >/dev/null
}

# ---- asking the server -----------------------------------------------------------------------------------------------

# Prints the string under a top-level key of the JSON on standard input, only when that key occurs exactly once there.
top_string() {
  awk -v wanted="$1" '
    { doc = doc $0 " " }
    END {
      length_ = length(doc)
      for (i = 1; i <= length_; i++) {
        c = substr(doc, i, 1)
        if (quoted) {
          if (c == "\\") { text = text substr(doc, i, 2); i++ }
          else if (c != "\"") text = text c
          else {
            quoted = 0
            if (depth != 1) continue
            if (expect) { if (key == wanted) { found = text; strings++ } expect = 0; continue }
            rest = substr(doc, i + 1)
            if (match(rest, /^[ \t\r]*:/)) { key = text; if (key == wanted) seen++; expect = 1; i += RLENGTH }
          }
          continue
        }
        if (c == "\"") { quoted = 1; text = "" }
        else if (c == "{" || c == "[") { depth++; expect = 0 }
        else if (c == "}" || c == "]") depth--
        else if (c !~ /[ \t\r]/) expect = 0
      }
      if (seen == 1 && strings == 1) print found
    }
  '
}

# Asks the server from inside its container, so the answer is its own and its port its own.
ask_server() {
  inside sh -c "curl -sf --max-time $2 \"http://127.0.0.1:\${ZYNAI_PORT:-8799}$1\"" 2>/dev/null
}

server_version() { ask_server /.well-known/zynai/environment 5 | top_string version; }

answers() { [[ $(ask_server /api/health 5) == *zynai* ]]; }

CLI='exec zynai'

engine_ready() {
  local count
  count=$(ask_server /api/health/engines 10 | sed -n 's/.*"engines"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p')
  if [ -n "$count" ]; then
    [ "$count" -gt 0 ]
    return
  fi
  inside sh -c "$CLI doctor" >/dev/null 2>&1
}

caddy_running() { [ -n "$(docker compose ps -q --status running caddy 2>/dev/null)" ]; }

# ---- waiting for a version -------------------------------------------------------------------------------------------

poll_s=5
wait_s=120
engine_wait_s=120
why=''

# await_healthy IMAGE_ID VERSION SECONDS: three good answers in a row from one container of that image.
await_healthy() {
  local deadline=$((SECONDS + $3)) good=0 last_id='' id state status restarts image said
  while :; do
    id=$(server_id)
    if [ -z "$id" ]; then
      why="it stopped as it started"
      return 1
    fi
    [ "$id" = "$last_id" ] || good=0
    last_id=$id
    if state=$(inspect_container '{{.State.Status}} {{.RestartCount}} {{.Image}}' "$id"); then
      read -r status restarts image <<<"$state"
      if [ "$image" != "$1" ]; then
        why="it is not running the image it should"
        return 1
      fi
      if [ "$status" = exited ] || [ "$status" = dead ]; then
        why="it stopped: $(last_log_line)"
        return 1
      fi
      if [ "${restarts:-0}" -ge 3 ]; then
        why="it kept stopping"
        return 1
      fi
      if [ "$status" = running ] && answers; then good=$((good + 1)); else good=0; fi
      if [ "$good" -ge 3 ]; then
        [ -n "$2" ] || return 0
        said=$(server_version)
        [ "$said" = "$2" ] && return 0
        why="it says it is version ${said:-unknown}, not $2"
        return 1
      fi
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      why="it did not answer within $3 seconds"
      return 1
    fi
    sleep "$poll_s"
  done
}

# Engines and Caddy, when they worked before the update.
await_whole() {
  local deadline=$((SECONDS + $1)) check
  if [ "$j_engine" = ready ]; then
    until engine_ready; do
      if [ "$SECONDS" -ge "$deadline" ]; then
        why="no engine can start a bot on it, and one could before"
        return 1
      fi
      sleep "$poll_s"
    done
  fi
  [ "$j_caddy" = running ] || return 0
  for check in 1 2 3 4 5 6 7 8 9 10 11 12; do
    caddy_running && return 0
    [ "$check" = 12 ] || sleep "$poll_s"
  done
  why="Caddy, which serves HTTPS, did not start again"
  return 1
}

await_new() { await_healthy "$j_target_id" "$j_version" "$wait_s" && await_whole "$engine_wait_s"; }

doctor_repair() {
  local output command="$CLI doctor --data --fix --json" fixed='"fixed"[[:space:]]*:[[:space:]]*[1-9]' id
  say "Running the new version's doctor on the data..."
  id=$(server_id)
  if [ -n "$id" ] && [ "$(inspect_container '{{.State.Running}}' "$id")" = true ]; then
    output=$(inside sh -c "$command" 2>&1)
  elif [ "$runtime" = docker ]; then
    logged stop_server
    output=$(docker compose run --rm --no-deps -T "$service" sh -c "$command" 2>&1)
  else
    return 1
  fi
  logged printf '%s\n' "$output"
  [[ $output =~ $fixed ]] || return 1
  say "The doctor repaired the data. Starting again..."
  logged start_server force
}

# ---- the journal -----------------------------------------------------------------------------------------------------

journal_clear() {
  local key
  for key in $JOURNAL_KEYS; do printf -v "j_$key" '%s' ''; done
}

journal_write() {
  local key name
  for key in $JOURNAL_KEYS; do
    name=j_$key
    printf '%s=%s\n' "$key" "${!name}"
  done >.update/journal.tmp && mv -f .update/journal.tmp .update/journal
}

journal_read() {
  local line key pattern='^[a-z_]+$'
  journal_clear
  while IFS= read -r line || [ -n "$line" ]; do
    key=${line%%=*}
    [[ $key =~ $pattern ]] && [[ " $JOURNAL_KEYS " == *" $key "* ]] && printf -v "j_$key" '%s' "${line#*=}"
  done <"$1"
}

phase() {
  j_phase=$1
  journal_write || say "Could not record the update's progress in .update/journal."
}

# Set while this run has a journal of its own, which an interrupt undoes.
own_journal=''

journal_drop() {
  rm -f .update/journal .update/journal.tmp
  own_journal=''
}

journal_finish() {
  mv -f .update/journal .update/last
  own_journal=''
}

# A version's name for people: its number, or the start of its digest.
name_of() {
  local digest=${2##*sha256:}
  if [ -n "$1" ]; then printf '%s' "$1"; else printf 'image %s' "${digest:0:12}"; fi
}

new_name() { name_of "$j_version" "$j_target_id"; }
old_name() { name_of "$j_previous_version" "$j_previous_id"; }

# ---- the lock --------------------------------------------------------------------------------------------------------

take_lock() {
  local pid=''
  local denied="$install_dir cannot be written by this user, so nothing was changed. Run this as the folder's owner or with sudo."
  [ -w . ] || refuse "$denied"
  [ -d .update ] || mkdir -m 700 .update 2>/dev/null || refuse "$denied"
  chmod 700 .update 2>/dev/null ||
    refuse "$install_dir/.update cannot be closed to other accounts (chmod 700 failed), so nothing was changed. Run this as its owner or with sudo."
  [ -w .update ] || refuse "$denied"
  if ! mkdir .update/lock 2>/dev/null; then
    IFS= read -r pid 2>/dev/null <.update/lock/pid
    if [[ $pid =~ ^[0-9]+$ ]] && { kill -0 "$pid" 2>/dev/null || [ -d "/proc/$pid" ]; }; then
      say "Another update is running (process $pid). Wait for it to finish."
      exit 3
    fi
    rm -rf .update/lock
    if ! mkdir .update/lock 2>/dev/null; then
      say "Another update has just started. Wait for it to finish."
      exit 3
    fi
  fi
  printf '%s\n' "$$" >.update/lock/pid
  trap 'rm -rf .update/lock' EXIT
  locked=1
}

# A person's run lets the app's button try a stable version it had given up on.
unblock_button() {
  local state states
  states=$(setting UPDATE_STATE_DIR)
  for state in ${states:-/var/lib/zynai-update}; do
    if grep -qxF "dir=$install_dir" "$state/status/runner" 2>/dev/null; then rm -f "$state/blocked" 2>/dev/null; fi
  done
}

# ---- the version to run ----------------------------------------------------------------------------------------------

fetched=''

# 0 with the body in fetched, 1 when there is no such file, 2 when it could not be asked.
http_get() {
  local answer status headers
  fetched=''
  case $1 in
    file://*)
      [ -e "${1#file://}" ] || return 1
      fetched=$(cat -- "${1#file://}") || return 2
      return 0
      ;;
  esac
  if command -v curl >/dev/null 2>&1; then
    answer=$(curl -sS -L --max-time 20 -w '\n%{http_code}' "$1" 2>/dev/null) || return 2
    status=${answer##*$'\n'}
    fetched=${answer%$'\n'*}
  else
    headers=$(mktemp) || return 2
    fetched=$(wget -T 20 -S -O - "$1" 2>"$headers")
    status=$(awk '$1 ~ /^HTTP\// { code = $2 } END { print code }' "$headers")
    rm -f "$headers"
  fi
  case $status in
    200) return 0 ;;
    404) return 1 ;;
  esac
  return 2
}

target=''
target_version=''
channel=''

stable_target() {
  local url newest got tag
  local digest_pattern="^ghcr\.io/ayyappan9115/zyn-ai@sha256:[0-9a-f]{64}\$" version_pattern='^[0-9]+\.[0-9]+\.[0-9]+$'
  url=$(setting STABLE_URL https://raw.githubusercontent.com/Ayyappan9115/zyn-ai-releases/main/channels/stable.json)
  http_get "$url"
  got=$?
  if [ "$got" = 0 ]; then
    target=$(printf '%s\n' "$fetched" | top_string image)
    target_version=$(printf '%s\n' "$fetched" | top_string version)
    [[ $target =~ $digest_pattern && $target_version =~ $version_pattern ]] ||
      refuse "The stable channel at $url names no image this script accepts. Nothing was changed."
    channel=stable
    return 0
  fi
  [ "$got" = 1 ] || refuse "Could not ask $url for the stable version. Try again, or name one with --version X.Y.Z. Nothing was changed."
  newest=$(setting NEWEST_URL https://api.github.com/repos/Ayyappan9115/zyn-ai-releases/releases/latest)
  http_get "$newest" || refuse "Could not ask $newest for the newest release. Try again, or name one with --version X.Y.Z. Nothing was changed."
  tag=$(printf '%s\n' "$fetched" | top_string tag_name)
  target_version=${tag#v}
  [[ $target_version =~ $version_pattern ]] || refuse "$newest names no release. Name one with --version X.Y.Z. Nothing was changed."
  target=$REPOSITORY:v$target_version
  channel=newest
}

resolve_target() {
  if [ -n "$opt_image" ]; then
    target=$opt_image
    target_version=''
    channel=image
  elif [ -n "$opt_version" ]; then
    target=$REPOSITORY:v$opt_version
    target_version=$opt_version
    channel=version
  else
    stable_target
  fi
}

# True when X.Y.Z $1 is older than $2.
older_than() {
  local IFS=. left right part
  read -r -a left <<<"$1"
  read -r -a right <<<"$2"
  for part in 0 1 2; do
    ((10#${left[part]} < 10#${right[part]})) && return 0
    ((10#${left[part]} > 10#${right[part]})) && return 1
  done
  return 1
}

# older_reason TARGET RUNNING RUNNING_LABEL: prints why moving there counts as going back.
older_reason() {
  if [ -z "$1" ]; then
    printf 'The version of %s cannot be told.' "$target"
  elif [ -z "$2" ]; then
    printf 'The version the server runs cannot be told.'
  elif older_than "$1" "$2"; then
    printf '%s is older than %s, and an older version may not read what a newer one wrote.' "$1" "$2"
  elif [ "$1" = "$2" ] && [ -z "$3" ]; then
    printf 'This server runs a build made after release %s, which may hold changes that release does not. It moves to stable by itself once a newer version is stable.' "$2"
  else
    return 1
  fi
}

# ---- what runs now ---------------------------------------------------------------------------------------------------

id=''
said=''
running_version=''

inspect_server() {
  id=$(server_id)
  [ -n "$id" ] || refuse "There is no server yet; start it once first ($(start_command)). Nothing was changed."
  journal_clear
  j_previous_id=$(inspect_container '{{.Image}}' "$id")
  [ -n "$j_previous_id" ] || refuse "The server's container could not be read. Nothing was changed."
  j_previous=$(published_ref "$j_previous_id")
  j_previous_version=$(label_version "$j_previous_id")
  j_data=$(inspect_container '{{range .Mounts}}{{if eq .Destination "/data"}}{{if .Name}}{{.Name}}{{else}}{{.Source}}{{end}}{{end}}{{end}}' "$id")
  [ -n "$j_data" ] || refuse "The server has no /data volume. Nothing was changed."
  if [ "$runtime" = podman ]; then
    j_project=$unit
  else
    j_project=$(inspect_container '{{index .Config.Labels "com.docker.compose.project"}}' "$id")
  fi
  j_running=no
  [ "$(inspect_container '{{.State.Running}}' "$id")" != true ] || j_running=yes
}

find_running_version() {
  local pattern='^[0-9]+\.[0-9]+\.[0-9]+$'
  said=''
  [ "$j_running" != yes ] || said=$(server_version)
  if [ "$by_runner" = 1 ]; then
    # The server must not be able to make itself look older than its image.
    [ -z "$said" ] || [ "$said" = "$j_previous_version" ] ||
      refuse "The server says it is version $said and its image says ${j_previous_version:-nothing}. Nothing was changed."
    running_version=$j_previous_version
  elif [[ $said =~ $pattern ]]; then
    running_version=$said
  else
    running_version=$j_previous_version
  fi
}

# --check
report() {
  local reason
  say "The server runs $(name_of "$j_previous_version" "$j_previous_id")."
  if [ -n "$said" ] && [ "$said" != "$j_previous_version" ]; then
    say "It says it is version $said; its image says ${j_previous_version:-no release}."
  fi
  [ "$channel" != newest ] || say "No version has been made stable yet, so this takes the newest release."
  [ ! -f .update/journal ] || say "An earlier update did not finish; a run asks about it first."
  [ -n "$target_version" ] || target_version=$(label_version "$target")
  if [ -n "$j_previous" ] && [ "$j_previous" = "$target" ]; then
    say "That is the version asked for. Nothing to do."
  elif [ -z "$opt_allow_older" ] && reason=$(older_reason "$target_version" "$running_version" "$j_previous_version"); then
    say "$reason A run would change nothing without --allow-older."
  else
    say "A run would update it to ${target_version:-$target}."
  fi
}

# ---- the data copy ---------------------------------------------------------------------------------------------------

# Run by the old image's sh: same A B fails unless both trees hold the same entries with the same contents.
SAME='set -eu
listing() {
  ( cd "$1" && find . -mindepth 1 -printf "%y %m %U:%G %P %l\0" >"/tmp/$2.all" && find . -type f -print0 >"/tmp/$2.files" )
  sort -z "/tmp/$2.all" >"/tmp/$2.list"
  sort -z "/tmp/$2.files" >"/tmp/$2.names"
  ( cd "$1" && xargs -0 -r sha256sum <"/tmp/$2.names" ) >"/tmp/$2.sums"
}
same() {
  listing "$1" one
  listing "$2" two
  cmp /tmp/one.list /tmp/two.list
  cmp /tmp/one.sums /tmp/two.sums
}
'
COPY="$SAME"'cp -a /from/. /to/
same /from /to'
# Renames on one filesystem only, after the staged copy is checked: a failure before them leaves the data as it was.
RESTORE="$SAME"'rm -rf /to/.zynai-restore /to/.zynai-replaced
mkdir /to/.zynai-restore
cp -a /from/. /to/.zynai-restore/
same /from /to/.zynai-restore
mkdir /to/.zynai-replaced
find /to -mindepth 1 -maxdepth 1 ! -name .zynai-restore ! -name .zynai-replaced -exec mv -t /to/.zynai-replaced {} +
rm -rf /to/.zynai-restore/.zynai-restore /to/.zynai-restore/.zynai-replaced
find /to/.zynai-restore -mindepth 1 -maxdepth 1 -exec mv -t /to {} +
rm -rf /to/.zynai-restore /to/.zynai-replaced'

new_backup_name() {
  local base name n=1
  base=${j_project:-deploy}_data-before-update-$(date -u +%Y%m%dT%H%M%SZ)
  name=$base
  while "$runtime" volume inspect "$name" >/dev/null 2>&1; do
    n=$((n + 1))
    name=$base-$n
  done
  printf '%s' "$name"
}

remove_backup() { [ -z "$j_backup" ] || logged "$runtime" volume rm "$j_backup"; }

no_copy() {
  remove_backup
  journal_drop
  say "$1 Nothing was changed."
  if [ "$by_runner" = 1 ]; then exit 6; fi
  exit 4
}

create_backup() {
  local labels sizes used free need
  labels=(--label com.zynai.role=update-backup --label "com.zynai.project=$j_project" --label "com.zynai.data=$j_data"
    --label "com.zynai.image=$j_previous_id")
  [ "$by_runner" != 1 ] || labels+=(--label com.zynai.by=runner)
  logged "$runtime" volume create "${labels[@]}" "$j_backup" || no_copy "The volume for the data copy could not be created (see .update/update.log)."
  sizes=$(run_helper -v "$j_data:/from:ro" -v "$j_backup:/to" "$j_previous_id" -c \
    'du -sk /from | cut -f 1; df -Pk /to | tail -n 1 | tr -s " " | cut -d " " -f 4' 2>>"$(log_file)") || return 0
  { read -r used && read -r free; } <<<"$sizes" || return 0
  [[ $used =~ ^[0-9]+$ && $free =~ ^[0-9]+$ ]] || return 0
  # The data, a tenth more, and a gigabyte.
  need=$(((used + used / 10) / 1024 + 1024))
  [ $((free / 1024)) -ge "$need" ] ||
    no_copy "There is not enough room for a copy of the data: $need MB are needed and $((free / 1024)) MB are free."
}

resume_server() { [ "$j_running" != yes ] || logged start_server || say "The server could not be started again; try: $(start_command)"; }

copy_failed() {
  remove_backup
  resume_server
  journal_drop
  refuse "$1 Nothing was changed, and the server was started again."
}

copy_data() {
  phase backup
  say "Stopping the server and copying its data aside..."
  stop_and_check || copy_failed "The server could not be stopped (see .update/update.log), so its data was not copied."
  logged run_helper -v "$j_data:/from:ro" -v "$j_backup:/to" "$j_previous_id" -c "$COPY" ||
    copy_failed "Copying the data failed or the copy did not match it."
}

keep_settings() {
  rm -f .update/env.before .update/env.absent
  if [ -f .env ]; then
    (umask 077 && cat .env >.update/env.before) || copy_failed "The settings could not be saved."
    chmod 600 .update/env.before
  else
    : >.update/env.absent
  fi
  logged "$runtime" tag "$j_previous_id" "$KEEP_TAG"
}

# A run by the app removes only copies the app made, and keeps the one before this; a person's run removes them all.
drop_older_copies() {
  local filters names name
  filters=(--filter label=com.zynai.role=update-backup --filter "label=com.zynai.data=$j_data")
  [ "$by_runner" != 1 ] || filters+=(--filter label=com.zynai.by=runner)
  # Oldest first by the time in the name, whatever the project before it.
  names=$("$runtime" volume ls -q "${filters[@]}" 2>/dev/null | grep -vxF "$j_backup" |
    awk '{ when = $0; sub(/^.*_data-before-update-/, "", when); print when, $0 }' | sort | awk '{ print $2 }')
  [ "$by_runner" != 1 ] || names=$(printf '%s\n' "$names" | sed '$d')
  for name in $names; do logged "$runtime" volume rm "$name"; done
}

# ---- rolling back ----------------------------------------------------------------------------------------------------

restore_settings() {
  if [ -f .update/env.absent ]; then
    rm -f .env
  elif [ -f .update/env.before ]; then
    # Over a copy of the present file, so its mode and owner stay.
    if [ -f .env ]; then cp -p .env .env.update.tmp; else (umask 077 && : >.env.update.tmp); fi
    cat .update/env.before >.env.update.tmp && mv -f .env.update.tmp .env
  fi
}

keep_bots_inside() {
  if sandboxed && ! has_sandbox "$j_previous_id"; then
    drop_box_file
    say "$(old_name) has no bots' sandbox, so its bots run beside the server, as before. Run the installer again after updating to a version with the sandbox."
  fi
}

# A moving tag would bring the failed version back at the next start.
pin_previous() {
  local image tag release='^v?[0-9]+\.[0-9]+\.[0-9]+$'
  [[ $j_previous == "$REPOSITORY@sha256:"* ]] || return 0
  image=$(pinned_image)
  [[ $image != *@* ]] || return 0
  tag=${image##*/}
  if [[ $tag == *:* ]]; then tag=${tag##*:}; else tag=''; fi
  [[ $tag =~ $release ]] || set_image "$j_previous"
}

start_previous() {
  local current
  logged start_server
  current=$(server_id)
  [ -z "$current" ] || [ "$(inspect_container '{{.Image}}' "$current")" = "$j_previous_id" ] || {
    logged "$runtime" tag "$j_previous_id" "$KEEP_TAG"
    set_image "$KEEP_TAG"
    logged start_server
  }
}

settle_previous() {
  restore_settings
  keep_bots_inside
  pin_previous
  start_previous
}

# roll_back REASON EXIT_CODE
roll_back() {
  trap '' INT TERM
  phase rollback
  [ -z "$1" ] || say "$1"
  say "Putting back the version and the data from before the update..."
  if ! stop_and_check; then
    say "The server could not be stopped (see .update/update.log), so nothing was put back. Run ./update.sh --rollback again once '$(stop_command)' works."
    exit 2
  fi
  if ! "$runtime" volume inspect "$j_backup" >/dev/null 2>&1; then
    settle_previous
    journal_drop
    rm -f .update/last
    say "The copy of the data ($j_backup) is missing, so the data was left as it is; $(old_name) runs again."
    exit 2
  fi
  if ! logged run_helper -v "$j_backup:/from:ro" -v "$j_data:/to" "$j_previous_id" -c "$RESTORE"; then
    say "The data could not be put back. Neither the data nor its copy was changed: the data is as the new version left it, the volume $j_backup still holds the copy, and the server stays stopped."
    say "Once the cause (often a full disk) is fixed, ./update.sh --rollback tries again. To start the server with the data as it is: $(start_command)"
    exit 2
  fi
  settle_previous
  if await_healthy "$j_previous_id" '' "$wait_s"; then
    journal_drop
    rm -f .update/last
    say "Your server runs $(old_name) again, with its data as it was before the update."
    exit "$2"
  fi
  journal_drop
  rm -f .update/last
  say "The old version and the data are back, but it did not become healthy either ($why). See: $(log_command)"
  exit 2
}

# ---- an earlier run that did not finish -------------------------------------------------------------------------------

answer=''

ask() {
  say "$1"
  answer=''
  IFS= read -r answer <&3 || true
  [ -t 3 ] || printf '\n' 2>/dev/null
}

# recover signal|earlier: handles the journal in the j_ variables.
recover() {
  local limit
  case $j_phase in
    pull)
      remove_backup
      journal_drop
      [ "$1" != signal ] || say "Stopped before anything was changed."
      ;;
    backup)
      remove_backup
      resume_server
      journal_drop
      say "The update stopped while the data was being copied. Nothing was changed, and the server was started again."
      ;;
    swap | wait | rollback)
      [ "$1" != signal ] || roll_back '' 1
      limit=$wait_s
      [ "$limit" -le 60 ] || limit=60
      why=''
      if [ "$j_phase" != rollback ] && [ -z "$opt_rollback" ] &&
        await_healthy "$j_target_id" "$j_version" "$limit" && await_whole "$limit"; then
        say "An interrupted update left $(new_name) running and healthy."
        journal_finish
        return 0
      fi
      ask_about_update
      ;;
    *) journal_drop ;;
  esac
}

ask_about_update() {
  if [ "$j_phase" = rollback ]; then
    say "Putting back the data from before the update to $(new_name), started $j_started, was not finished."
  else
    say "The update to $(new_name), started $j_started, did not finish.${why:+ The new version is not healthy: $why.}"
  fi
  say "Going back puts $(old_name) and the data as they were when that update started back from the volume $j_backup. Everything made on the server since then (chats, files, settings) is LOST."
  if [ -n "$opt_rollback" ]; then
    if [ -n "$opt_yes" ]; then answer=yes; else ask "Type yes to go back."; fi
    [ "$answer" != yes ] || roll_back '' 0
  else
    ask "Type yes to go back, or keep to leave the server as it is and forget that update."
    [ "$answer" != yes ] || roll_back '' 1
    if [ "$answer" = keep ]; then
      journal_finish
      say "Left as it is. The copy stays in $j_backup for ./update.sh --rollback."
      return 0
    fi
  fi
  say "Nothing was changed; the next run asks again."
  exit 4
}

interrupted() {
  trap '' INT TERM
  say "Interrupted."
  if [ -n "$own_journal" ]; then recover signal; else say "Nothing was changed."; fi
  exit 130
}

earlier_run() {
  [ -f .update/journal ] || return 0
  journal_read .update/journal
  recover earlier
}

# ---- the three jobs ---------------------------------------------------------------------------------------------------

rollback_last() {
  [ -f .update/last ] || refuse "There is no earlier update to go back from. Nothing was changed."
  journal_read .update/last
  [ -n "$j_previous_id" ] && [ -n "$j_backup" ] || refuse "The record of the last update cannot be read. Nothing was changed."
  if [ -z "$opt_yes" ]; then
    say "This puts back $(old_name) and the data from the copy taken at $j_started."
    ask "Everything made since then (chats, files, settings) is lost. Type yes to go on."
    [ "$answer" = yes ] || refuse "Nothing was changed."
  fi
  own_journal=1
  roll_back '' 0
}

pull_target() {
  local digest
  say "Downloading $target..."
  if ! logged "$runtime" pull -q "$target" && [ -z "$(image_id "$target")" ]; then
    journal_drop
    refuse "$target could not be downloaded (see .update/update.log). Nothing was changed."
  fi
  j_target_id=$(image_id "$target")
  if [ -z "$j_target_id" ]; then
    journal_drop
    refuse "$target could not be read after the download. Nothing was changed."
  fi
  if [[ $target != *@sha256:* ]]; then
    digest=$(published_ref "$j_target_id")
    [ -z "$digest" ] || target=$digest
  fi
  j_target=$target
  [ -n "$j_version" ] || j_version=$(label_version "$j_target_id")
}

guard_target() {
  local reason again=''
  if [ "$j_target_id" = "$j_previous_id" ]; then
    journal_drop
    say "The server already runs $(new_name). Nothing to do."
    exit 0
  fi
  if sandboxed && ! has_sandbox "$j_target_id"; then
    journal_drop
    refuse "$target has no bots' sandbox, and this server's bots run in one: it would run every bot unconfined. Nothing was changed. To move to it anyway, first turn the sandbox off by running the installer with --no-sandbox."
  fi
  if [ -z "$opt_allow_older" ] && reason=$(older_reason "$j_version" "$running_version" "$j_previous_version"); then
    journal_drop
    [ -z "$opt_version" ] || again=" --version $opt_version"
    [ -z "$opt_image" ] || again=" --image $opt_image"
    say "$reason"
    say "Nothing was changed. To go ahead anyway, with the data copied first: ./update.sh --allow-older$again"
    exit 5
  fi
  if [ "$runtime" = docker ] &&
    ! ZYNAI_IMAGE=$target docker compose config 2>/dev/null | tr -d "\"'" | awk -v ref="$target" '$1 == "image:" && $2 == ref { found = 1 } END { exit !found }'; then
    journal_drop
    refuse "The Compose file does not take the server's image from ZYNAI_IMAGE; get the current one (git pull, or run the installer again). Nothing was changed."
  fi
}

swap_versions() {
  local current
  phase swap
  rm -f .update/last
  drop_older_copies
  say "Starting $(new_name)..."
  set_image "$target" || roll_back "The new version could not be written to .env." 1
  if ! logged start_server; then
    current=$(server_id)
    [ -n "$current" ] && [ "$(inspect_container '{{.Image}}' "$current")" = "$j_target_id" ] ||
      roll_back "The update to $(new_name) did not work: it did not start." 1
  fi
  phase wait
  say "Waiting for it to answer and to be able to start bots..."
  if ! await_new; then
    { doctor_repair && await_new; } || roll_back "The update to $(new_name) did not work: $why." 1
  fi
}

update() {
  inspect_server
  find_running_version
  resolve_target
  [ "$channel" != newest ] || say "No version has been made stable yet, so this takes the newest release."
  [ -n "$j_previous" ] || [ -n "$opt_replace_local" ] ||
    refuse "This server's image was built here. To stay on it, run docker compose up -d --build; to move to a published version, add --replace-local-build. Nothing was changed."
  j_version=$target_version
  j_target=$target
  j_backup=$(new_backup_name)
  own_journal=1
  phase pull
  pull_target
  guard_target
  create_backup
  if [ "$j_running" = yes ] && engine_ready; then j_engine=ready; else j_engine=unknown; fi
  if [ "$runtime" = docker ] && caddy_running; then j_caddy=running; else j_caddy=stopped; fi
  j_started=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  copy_data
  keep_settings
  swap_versions
  journal_finish
  say "Updated from $(old_name) to $(new_name)."
  say "The data from before is kept in the $runtime_name volume $j_backup until the next update."
  say "To go back to it: ./update.sh --rollback"
}

main() {
  # A dropped SSH session or a dead pipe must not stop an update halfway; update.log keeps what was printed.
  trap '' HUP PIPE
  # Answers come from the original standard input; no command this starts may read it.
  { exec 3<&0; } 2>/dev/null || exec 3</dev/null
  exec </dev/null
  parse_args "$@"
  # The image to run is only ever read from the install's .env.
  unset ZYNAI_IMAGE
  poll_s=$(seconds_setting UPDATE_POLL_S "$poll_s")
  wait_s=$(seconds_setting UPDATE_WAIT_S "$wait_s")
  engine_wait_s=$(seconds_setting UPDATE_ENGINE_WAIT_S "$engine_wait_s")
  by_runner=0
  [ "$(setting UPDATE_BY_RUNNER)" != 1 ] || by_runner=1
  enter_install
  [ "$by_runner" != 1 ] || refuse_links
  detect_runtime
  journal_clear
  if [ -n "$opt_print" ]; then
    resolve_target
    printf '%s %s\n' "$target" "$target_version"
    exit 0
  fi
  requirements
  choose_service
  if [ -n "$opt_check" ]; then
    inspect_server
    find_running_version
    resolve_target
    report
    exit 0
  fi
  take_lock
  trap interrupted INT TERM
  [ "$by_runner" = 1 ] || unblock_button
  earlier_run
  if [ -n "$opt_rollback" ]; then rollback_last; else update; fi
  exit 0
}

main "$@"
