#!/bin/sh
# The host side of the app's "Update server" button. A server cannot replace its own image, so it leaves a request
# file in a folder it was given; systemd sees it and runs this as root, outside every container, which runs root's own
# copy of update.sh and writes down how that ended.
#
# Security: whoever can write as the server's user (a bot included, where the sandbox is off) can ask. A request is a
# file that exists and nothing else: it is never read or followed, and nothing from it reaches a command, path, image
# or version. The most it can cause is root's update.sh for the stable version, never an older one, with a data copy
# and a way back.
set -u

MARKER="# Written by Zyn AI's installer (deploy/install.sh)"
OVERRIDE_MARKER="# Written by update-runner.sh --install"

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<'EOF'
Usage:
  sudo sh update-runner.sh --install [--dir PATH] [--user UID:GID] [--no-restart] [--trust-folder-owner]
  sudo sh update-runner.sh --remove [--dir PATH]
  -h, --help   show this help
With no --install or --remove it is the run that systemd starts.
EOF
}

# ZYNAI_<name>, else the second argument.
setting() { eval "printf '%s' \"\${ZYNAI_$1:-\${2-}}\""; }

seconds_setting() {
  value=$(setting "$1" "$2")
  case $value in '' | *[!0-9]*) value=$2 ;; esac
  printf '%s' "$value"
}

# True when every character of $1 is in the bracket set $2.
only() {
  case $1 in
    *[!$2]*) return 1 ;;
  esac
}

# ---- settings --------------------------------------------------------------------------------------------------------

load_settings() {
  sbin=$(setting SBIN_DIR /usr/local/sbin)
  systemd_dir=$(setting SYSTEMD_DIR /etc/systemd/system)
  state=$(setting UPDATE_STATE_DIR /var/lib/zynai-update)
  state=${state%/}
  case $state in
    /?*) ;;
    *) fail "The runner's state folder must be an absolute path below /." ;;
  esac
  status=$state/status
  requests=$state/request
  policy=$(setting UPDATE_POLICY /etc/zynai/policy.json)
  gap_s=$(seconds_setting RUNNER_GAP_S 240)
  quiet_s=$(seconds_setting RUNNER_QUIET_S 30)
  idle_s=$(seconds_setting RUNNER_IDLE_S 300)
}

parse_args() {
  mode=run
  dir=''
  owner=''
  restart=1
  trust=''
  while [ $# -gt 0 ]; do
    case $1 in
      --install) mode=install ;;
      --remove) mode=remove ;;
      --no-restart) restart='' ;;
      --trust-folder-owner) trust=1 ;;
      --dir | --user)
        { [ $# -ge 2 ] && [ -n "$2" ]; } || fail "$1 needs a value"
        if [ "$1" = --dir ]; then dir=$2; else owner=$2; fi
        shift
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *) fail "unknown option: $1" ;;
    esac
    shift
  done
}

holds_compose() { [ -f "$1/compose.yaml" ] || [ -f "$1/docker-compose.yml" ]; }

choose_dir() {
  [ -n "$dir" ] || dir=$(setting INSTALL_DIR)
  if [ -z "$dir" ]; then
    own=$(cd "$(dirname "$0")" 2>/dev/null && pwd) || own=''
    if [ -n "$own" ] && holds_compose "$own"; then
      dir=$own
    else
      dir=/opt/zynai
    fi
  fi
  case $dir in
    /) fail "The install folder cannot be /." ;;
    /*) ;;
    *) fail "--dir must be an absolute path" ;;
  esac
  only "$dir" 'A-Za-z0-9/._-' || fail "--dir may only hold letters, digits, / . _ and -"
  dir=${dir%/}
}

require_root() { [ "$(id -u)" = 0 ] || fail "Run this as root (with sudo)."; }

# ---- the install -----------------------------------------------------------------------------------------------------

layout() {
  if grep -qF "$MARKER" "$dir/compose.yaml" 2>/dev/null; then printf installer; else printf compose; fi
}

compose() { (cd "$dir" && docker compose "$@"); }

service_name() { printf zynai; }

server_container() { compose ps -aq "$(service_name)" 2>/dev/null | head -n 1; }

running_image() {
  container=$(server_container)
  [ -z "$container" ] || docker inspect -f '{{.Image}}' "$container" 2>/dev/null
}

# Which container runs and since when: it differs after a run that stopped the server.
server_identity() {
  container=$(server_container)
  [ -z "$container" ] || docker inspect -f '{{.Id}} {{.State.StartedAt}}' "$container" 2>/dev/null
}

is_release() {
  number=${1#v}
  case $number in
    '' | *[!0-9.]* | .* | *. | *..* | *.*.*.*) return 1 ;;
    *.*.*) return 0 ;;
  esac
  return 1
}

released_image() {
  [ -n "$1" ] || return 1
  is_release "$(docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.version"}}' "$1" 2>/dev/null)"
}

held() { [ -f "$policy" ] && tr -d ' \t\r\n' <"$policy" | grep -qF '"updates":"hold"'; }

# ---- files in root's state folder ------------------------------------------------------------------------------------

# record FILE MODE: standard input replaces the file in one rename.
record() {
  part=$(mktemp "$state/.new.XXXXXX") || fail "Cannot write in $state."
  { cat >"$part" && chmod "$2" "$part"; } || {
    rm -f "$part"
    fail "Cannot write $1."
  }
  if [ -L "$1" ] || [ -d "$1" ]; then
    rm -f "$part"
    fail "$1 is a link or a folder; refusing to write it."
  fi
  mv -f "$part" "$1" || {
    rm -f "$part"
    fail "Cannot write $1."
  }
}

field() { [ ! -f "$1" ] || sed -n "s/^$2=//p" "$1" | tail -n 1; }

number_field() {
  value=$(field "$1" "$2")
  case $value in '' | *[!0-9]*) value=0 ;; esac
  printf '%s' "$value"
}

write_runner_status() {
  if held; then on_hold=yes; else on_hold=no; fi
  if released_image "$(running_image)"; then released=yes; else released=no; fi
  printf 'layout=%s\ndir=%s\nservice=%s\nheld=%s\nrelease=%s\n' "$(layout)" "$dir" "$(service_name)" "$on_hold" "$released" |
    record "$status/runner" 644
}

# write_last STATE RESULT [VERSION] [DETAIL]
write_last() {
  {
    printf 'run=%s\nstate=%s\nresult=%s\nat=%s\nran=%s\n' "$run" "$1" "$2" "$(date +%s)" "$ran"
    [ -z "${3:-}" ] || printf 'version=%s\n' "$3"
    [ -z "${4:-}" ] || printf 'detail=%s\n' "$4"
  } | record "$status/last" 644
}

finish() {
  write_last done "$1" "${2:-}" "${3:-}"
  exit 0
}

# ---- who can change what root runs -----------------------------------------------------------------------------------

stat_of() { stat -L -c "$1" "$2" 2>/dev/null; }

user_name() { getent passwd "$1" 2>/dev/null | cut -d : -f 1; }

# A group that holds the folder's owner and nobody else.
private_group() {
  name=$(user_name "$2")
  [ -n "$name" ] || return 1
  entry=$(getent group "$1" 2>/dev/null) || return 1
  [ "$(printf '%s' "$entry" | cut -d : -f 1)" = "$name" ] || return 1
  members=$(printf '%s' "$entry" | cut -d : -f 4)
  [ -z "$members" ] || [ "$members" = "$name" ] || return 1
  accounts=$(getent passwd 2>/dev/null) || return 1
  [ -n "$accounts" ] || return 1
  others=$(printf '%s\n' "$accounts" | awk -F : -v gid="$1" -v name="$name" '$4 == gid && $1 != name')
  [ -z "$others" ]
}

# open_to_others PATH OWNER_UID
open_to_others() {
  bits=$(stat_of %a "$1")
  group=$(stat_of %g "$1")
  [ -n "$bits" ] && [ -n "$group" ] || return 0
  bits=$((0$bits))
  [ $((bits & 01000)) = 0 ] || return 1
  [ $((bits & 2)) = 0 ] || return 0
  [ $((bits & 020)) != 0 ] || return 1
  [ "$group" != 0 ] || return 1
  ! private_group "$group" "$2"
}

owner_trusted() {
  [ -n "$trust" ] && return 0
  [ "$mode" = run ] && [ "$(field "$state/trust" dir)" = "$dir" ]
}

in_docker_group() {
  name=$(user_name "$1")
  [ -n "$name" ] && id -nG "$name" 2>/dev/null | tr ' ' '\n' | grep -qx docker
}

describe_folder() { printf '%s %s' "$1" "$(stat_of '%U:%G %a' "$1")"; }

# 0 when only trusted accounts can change what runs; else sets problem and unsafe.
folder_is_safe() {
  problem=''
  unsafe=''
  folder_owner=$(stat_of %u "$dir")
  if [ "$folder_owner" != 0 ] && ! in_docker_group "$folder_owner" && ! owner_trusted; then
    problem=owner
    unsafe=$(describe_folder "$dir")
    return 1
  fi
  path=$dir
  while :; do
    bad=''
    if open_to_others "$path" "$folder_owner"; then bad=1; fi
    if [ "$path" != "$dir" ]; then
      above=$(stat_of %u "$path")
      [ "$above" = 0 ] || [ "$above" = "$folder_owner" ] || bad=1
    fi
    if [ -n "$bad" ]; then
      problem=writable
      unsafe=$(describe_folder "$path")
      return 1
    fi
    [ "$path" != / ] || return 0
    path=$(dirname "$path")
  done
}

# ---- run: what systemd starts ----------------------------------------------------------------------------------------

# update.sh with the folder and nothing else from anyone but root.
root_update() { ZYNAI_UPDATE_BY_RUNNER=1 bash "$state/update.sh" --dir "$dir" "$@" </dev/null; }

same_file() {
  if command -v timeout >/dev/null 2>&1; then timeout 10 cmp -s "$1" "$2"; else cmp -s "$1" "$2"; fi
}

result_of() {
  case $1 in
    0) printf updated ;;
    1) printf rolled-back ;;
    2) printf rollback-failed ;;
    3) printf busy ;;
    4) printf refused ;;
    5) printf older ;;
    6) printf no-room ;;
    *) printf failed ;;
  esac
}

# Sets target and version from root's update.sh.
ask_target() {
  answer=$(root_update --print-target) || return 1
  target=${answer%% *}
  version=''
  case $answer in *' '*) version=${answer#* } ;; esac
  is_release "$version" || version=''
  [ -n "$target" ]
}

check_updater() {
  [ -f "$state/update.sh" ] || finish no-updater
  [ -f "$dir/update.sh" ] && [ ! -L "$dir/update.sh" ] || finish no-updater
  same_file "$dir/update.sh" "$state/update.sh" || finish stale
}

# Nothing to do a moment ago on this same image: answer without running update.sh again.
check_idle() {
  [ "$(field "$state/idle" image)" = "$image" ] || return 0
  [ $((now - $(number_field "$state/idle" at))) -lt "$idle_s" ] || return 0
  if [ -n "$fresh" ]; then
    ask_target || finish refused
    [ "$target" = "$(field "$state/idle" target)" ] || return 0
  fi
  finish updated "$(field "$state/idle" version)"
}

run_update() {
  write_last running updated "$version"
  before=$(server_identity)
  code=0
  root_update || code=$?
  after=$(server_identity)
  stopped=''
  if [ -z "$before" ] || [ "$before" != "$after" ]; then
    stopped=1
    ran=$(date +%s)
  fi
  rm -f "$state/idle"
  if [ "$code" = 0 ] && [ -z "$stopped" ]; then
    printf 'image=%s\nat=%s\ntarget=%s\nversion=%s\n' "$image" "$(date +%s)" "$target" "$version" | record "$state/idle" 600
  elif [ "$code" = 1 ]; then
    printf 'image=%s\ntarget=%s\n' "$image" "$target" | record "$state/blocked" 600
  elif [ "$code" = 0 ]; then
    rm -f "$state/blocked"
  fi
  finish "$(result_of "$code")" "$version"
}

run_request() {
  [ -d "$status" ] || exit 0
  [ -z "$(field "$status/runner" layout)" ] || write_runner_status
  [ -e "$requests/request" ] || [ -L "$requests/request" ] || exit 0

  fresh=''
  if [ -e "$requests/fresh" ] || [ -L "$requests/fresh" ]; then fresh=1; fi
  # Without following links: the server owns this folder.
  rm -rf "${requests:?}/request" "${requests:?}/fresh" || fail "Cannot remove the request."

  run=$(($(number_field "$status/last" run) + 1))
  ran=$(number_field "$status/last" ran)
  since=$(($(date +%s) - $(number_field "$status/last" at)))
  if [ "$since" -ge 0 ] && [ "$since" -lt "$quiet_s" ]; then sleep $((quiet_s - since)); fi

  ! held || finish held
  folder_is_safe || finish unsafe '' "$unsafe"
  image=$(running_image)
  released_image "$image" || finish unreleased
  check_updater
  now=$(date +%s)
  check_idle
  [ $((now - ran)) -ge "$gap_s" ] || finish too-soon
  ask_target || finish refused
  # A version that did not work here is not tried again until a person runs update.sh or another one is stable.
  if [ "$(field "$state/blocked" image)" = "$image" ] && [ "$(field "$state/blocked" target)" = "$target" ]; then
    finish not-retried "$version"
  fi
  run_update
}

# ---- --install -------------------------------------------------------------------------------------------------------

volume_lines() {
  printf '      - %s/request:/run/zynai-update/request\n' "$state"
  printf '      - %s/status:/run/zynai-update/status:ro\n' "$state"
}

override_name() {
  if [ -f "$dir/compose.yaml" ]; then printf compose.override.yaml; else printf docker-compose.override.yml; fi
}

ours() { [ ! -L "$1" ] && grep -qF "$OVERRIDE_MARKER" "$1" 2>/dev/null; }

check_override() {
  for name in compose.override.yaml compose.override.yml docker-compose.override.yml docker-compose.override.yaml; do
    file=$dir/$name
    [ -e "$file" ] || [ -L "$file" ] || continue
    ours "$file" || fail "$file is yours, so it is not touched. Add these volumes to the server's service there, or remove it:
$(volume_lines)"
  done
  if grep -q '^COMPOSE_FILE=' "$dir/.env" 2>/dev/null; then
    fail "$dir/.env sets COMPOSE_FILE, so Compose would ignore an override file. Remove that line, then run this again."
  fi
}

explain_unsafe() {
  if [ "$problem" = owner ]; then
    fail "The button would let the owner of $unsafe run commands as root. Give the folder to root, add that user to the docker group, or run again with --trust-folder-owner."
  fi
  fail "Others can change what root would run: $unsafe. Move the install, or close it (chmod go-w), then run this again."
}

check_one_install() {
  other=$(field "$status/runner" dir)
  [ -z "$other" ] || [ "$other" = "$dir" ] ||
    fail "The button already serves $other. First: sudo sh update-runner.sh --remove --dir $other"
}

data_owner() {
  [ -z "$owner" ] || return 0
  container=$(server_container)
  source=''
  [ -z "$container" ] ||
    source=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Source}}{{end}}{{end}}' "$container" 2>/dev/null)
  [ -z "$source" ] || owner=$(stat_of %u:%g "$source")
  [ -n "$owner" ] || fail "Cannot tell which user the server runs as; give --user UID:GID."
}

check_owner() {
  case $owner in
    *[!0-9:]* | *:*:* | :* | *:) fail "--user takes UID:GID, two numbers" ;;
    *:*) ;;
    *) fail "--user takes UID:GID, two numbers" ;;
  esac
}

# install_copy SOURCE TARGET
install_copy() {
  [ ! -d "$2" ] || fail "$2 is a folder."
  part=$(mktemp "$2.XXXXXX") || fail "Cannot write $2."
  { cat "$1" >"$part" && chmod 755 "$part" && mv -f "$part" "$2"; } || {
    rm -f "$part"
    fail "Cannot write $2."
  }
}

# unit_file NAME: standard input becomes the systemd unit.
unit_file() {
  part=$(mktemp "$systemd_dir/$1.XXXXXX") || fail "Cannot write in $systemd_dir."
  { cat >"$part" && chmod 644 "$part" && mv -f "$part" "$systemd_dir/$1"; } || fail "Cannot write $1."
}

frozen_settings() {
  for name in STABLE_URL NEWEST_URL UPDATE_WAIT_S RUNNER_GAP_S RUNNER_QUIET_S RUNNER_IDLE_S; do
    value=$(setting "$name")
    if [ -n "$value" ] && only "$value" 'A-Za-z0-9:/._-'; then printf ' ZYNAI_%s=%s' "$name" "$value"; fi
  done
}

write_units() {
  unit_file zynai-update.path <<EOF
[Unit]
Description=Watch for Zyn AI's Update server button

[Path]
PathExists=$requests/request
PathChanged=$policy
PathChanged=$dir/.env

[Install]
WantedBy=multi-user.target
EOF
  unit_file zynai-update.service <<EOF
[Unit]
Description=Run Zyn AI's Update server button

[Service]
Type=oneshot
Environment=HOME=/root ZYNAI_INSTALL_DIR=$dir$(frozen_settings)
ExecStart=$sbin/zynai-update-button
TimeoutStartSec=4h
EOF
}

root_folder() {
  { chown root:root "$1" && chmod 755 "$1"; } || fail "Cannot give $1 to root."
}

install_button() {
  require_root
  command -v systemctl >/dev/null 2>&1 && [ -d "$systemd_dir" ] ||
    fail "The button needs systemd. Update by hand with: sudo $dir/update.sh"
  [ -f "$dir/update.sh" ] || fail "There is no update.sh in $dir."
  holds_compose "$dir" || fail "There is no Compose file in $dir."
  kind=$(layout)
  [ "$kind" = installer ] || check_override
  folder_is_safe || explain_unsafe
  [ ! -L "$state" ] || fail "$state is a link; refusing to use it."
  check_one_install
  data_owner
  check_owner

  mkdir -p "$state" "$sbin" || fail "Cannot create $state."
  # Security: root runs update.sh from here, so root takes the folder before trusting anything in it.
  root_folder "$state"
  [ ! -L "$status" ] && [ ! -L "$requests" ] || fail "$state holds a link where a folder belongs."
  mkdir -p "$status" "$requests" || fail "Cannot create the folders in $state."
  root_folder "$status"
  chmod 700 "$requests" || fail "Cannot close $requests to other accounts."
  chown "$owner" "$requests" || fail "Cannot give $requests to $owner."
  install_copy "$dir/update.sh" "$state/update.sh"
  install_copy "$0" "$sbin/zynai-update-button"
  write_units
  systemctl daemon-reload || fail "systemd did not reload."
  systemctl enable --now zynai-update.path || fail "systemd did not start zynai-update.path."

  if [ "$kind" != installer ]; then
    name=$(override_name)
    {
      printf '%s\nservices:\n  %s:\n    volumes:\n' "$OVERRIDE_MARKER" "$(service_name)"
      volume_lines
    } | record "$dir/$name" 644 || exit 1
  fi
  [ -f "$status/last" ] || printf 'run=0\nstate=done\nresult=updated\nat=0\nran=0\n' | record "$status/last" 644
  rm -f "$state/blocked" "$state/idle" "$state/trust"
  [ -z "$trust" ] || printf 'dir=%s\n' "$dir" | record "$state/trust" 600
  write_runner_status
  if [ -n "$restart" ]; then
    compose up -d --no-build || fail "The server did not restart with the button's folders."
  fi
  printf '%s\n' "The app can now update this server: Settings, Updates, Update server." \
    "After a git pull, run this again. To remove it: sudo sh update-runner.sh --remove --dir $dir"
}

# ---- --remove --------------------------------------------------------------------------------------------------------

remove_button() {
  require_root
  other=$(field "$status/runner" dir)
  [ -z "$other" ] || [ "$other" = "$dir" ] || fail "The button serves $other, not $dir: use --dir $other"
  if command -v systemctl >/dev/null 2>&1; then
    systemctl disable --now zynai-update.path >/dev/null 2>&1 || true
  fi
  rm -f "$systemd_dir/zynai-update.path" "$systemd_dir/zynai-update.service" "$sbin/zynai-update-button"
  ! command -v systemctl >/dev/null 2>&1 || systemctl daemon-reload >/dev/null 2>&1 || true
  for name in compose.override.yaml docker-compose.override.yml; do
    if ours "$dir/$name"; then rm -f "$dir/$name"; fi
  done
  [ -L "$state" ] || rm -rf "${state:?}"
  printf '%s\n' "The app no longer updates this server. To update by hand: sudo $dir/update.sh"
}

main() {
  umask 022
  load_settings
  parse_args "$@"
  choose_dir
  case $mode in
    install) install_button ;;
    remove) remove_button ;;
    *) run_request ;;
  esac
}

main "$@"
