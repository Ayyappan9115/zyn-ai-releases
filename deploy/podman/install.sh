#!/bin/sh
# Installs Zyn AI's server as a rootless Podman service of the person running it:
#
#   curl -fsSL https://raw.githubusercontent.com/Ayyappan9115/zyn-ai-releases/main/deploy/podman/install.sh | sh
#   curl -fsSL https://raw.githubusercontent.com/Ayyappan9115/zyn-ai-releases/main/deploy/podman/install.sh | sh -s -- --lan
#
# It never runs sudo, refuses to run as root and sends no telemetry. It talks only
# to ghcr.io, to api.github.com for the release list, and to
# raw.githubusercontent.com for the project's published files.
#
# The server shares the host's network, so it is less isolated than the Docker
# install: a port a bot opens on 0.0.0.0 is open on every address, bots reach
# every loopback service, and every local account counts as the owner. Use it on
# a machine only you sign in to, behind a firewall.
set -eu

image_repo=ghcr.io/ayyappan9115/zyn-ai
feed=https://raw.githubusercontent.com/Ayyappan9115/zyn-ai-releases
latest_release=https://api.github.com/repos/Ayyappan9115/zyn-ai-releases/releases/latest
guide=https://github.com/Ayyappan9115/zyn-ai-releases/blob/main/docs/self-hosting.md#podman-rootless-as-a-service
health_marker=zynai

say() { printf '%s\n' "$*"; }
passed() { printf '  ok  %s\n' "$*"; }
die() {
  printf '\n%s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<'USAGE'
Usage: install.sh [options]

  --lan              also answer other devices on this network (private addresses only, plain http)
  --local            answer this machine only; the default, and what undoes --lan
  --port N           the server's port, 1024 to 65534; webhooks take N+1 (default 8799)
  --public-url URL   the https:// address the server is reached at
  --dir PATH         the folder for its settings and data
  --uninstall        stop and remove the service, keeping the data
  -h, --help         show this help
USAGE
}

parse_options() {
  lan='' port='' dir='' uninstall=no public_url=''
  while [ "$#" -gt 0 ]; do
    case $1 in
      --lan) lan=on ;;
      --local) lan=off ;;
      --uninstall) uninstall=yes ;;
      -h | --help)
        usage
        exit 0
        ;;
      --port | --public-url | --dir)
        [ "$#" -ge 2 ] || die "$1 needs a value"
        case $1 in
          --port) check_port "$2" ;;
          --public-url) check_url "$2" ;;
          --dir) check_folder "$2" ;;
        esac
        shift
        ;;
      *) die "Unknown option: $1. Run with --help to see the options." ;;
    esac
    shift
  done
}

check_port() {
  case $1 in
    '' | *[!0-9]*) die "--port takes a number from 1024 to 65534, not: $1" ;;
  esac
  # A leading zero would make the arithmetic below read it as octal.
  port=${1#"${1%%[!0]*}"}
  [ "${#port}" -le 5 ] && [ "${port:-0}" -ge 1024 ] && [ "${port:-0}" -le 65534 ] ||
    die "--port takes a number from 1024 to 65534, not: $1"
}

# These values are written into the unit as plain text, so their characters are limited.
check_url() {
  case $1 in
    '') ;;
    *[!A-Za-z0-9:/._-]*) die "--public-url holds a character it may not: $1" ;;
    https://*) ;;
    *) die "--public-url must start with https://" ;;
  esac
  public_url=$1
}

check_folder() {
  folder=$1
  while [ "${folder%/}" != "$folder" ]; do folder=${folder%/}; done
  case $folder in
    *[!A-Za-z0-9/._@-]*) die "The folder may hold only letters, digits and / . _ @ - in its path: $1" ;;
    /*) dir=$folder ;;
    *) die "The folder must be an absolute path other than /, not: $1" ;;
  esac
}

read_overrides() {
  given_source=${ZYNAI_INSTALL_SOURCE:-}
  given_image=${ZYNAI_INSTALL_IMAGE:-}
  given_quadlet=${ZYNAI_INSTALL_QUADLET:-}
  health_wait=${ZYNAI_INSTALL_HEALTH_WAIT_S:-240}
  case $health_wait in '' | *[!0-9]*) health_wait=240 ;; esac
}

locate_service() {
  unit_dir=${XDG_CONFIG_HOME:-$HOME/.config}/containers/systemd
  name=zynai
  unit=$unit_dir/$name.container
}

folder_of_unit() {
  [ -f "$unit" ] || return 0
  from_unit=$(sed -n 's|^EnvironmentFile=\(.*\)/server\.env$|\1|p' "$unit" | head -n 1)
  [ -n "$from_unit" ] || from_unit=$(sed -n 's|^Volume=\(.*\)/data:/data.*$|\1|p' "$unit" | head -n 1)
  say "$from_unit"
}

# One service per user, so an existing unit decides the folder.
choose_folder() {
  installed=$(folder_of_unit)
  if [ -z "$dir" ]; then
    if [ -n "$installed" ]; then
      say "Using the folder this service already has: $installed"
      check_folder "$installed"
    else
      check_folder "${XDG_DATA_HOME:-$HOME/.local/share}/$name"
    fi
  elif [ -n "$installed" ] && [ "$installed" != "$dir" ]; then
    die "The $name service already uses $installed. Run without --dir to keep it there, or run --uninstall, move the folder and install again. Nothing was changed."
  fi
}

refuse_docker_folder() {
  for compose_file in compose.yaml docker-compose.yml; do
    [ ! -e "$dir/$compose_file" ] ||
      die "$dir holds a Docker install ($compose_file). Name another folder with --dir."
  done
}

# update.sh keeps its lock and journal here while it swaps versions.
refuse_during_update() {
  holder=$(cat "$dir/.update/lock/pid" 2>/dev/null || true)
  case $holder in
    '' | *[!0-9]*) ;;
    *) ! kill -0 "$holder" 2>/dev/null || die "An update is running (process $holder). Run this again once it has finished." ;;
  esac
  [ ! -e "$dir/.update/journal" ] || die "An update did not finish. Run $dir/update.sh first, then this."
}

reach_user_systemd() {
  if [ -z "${XDG_RUNTIME_DIR:-}" ] && [ -d "/run/user/$(id -u)" ]; then
    XDG_RUNTIME_DIR=/run/user/$(id -u)
    export XDG_RUNTIME_DIR
  fi
  systemctl --user show-environment >/dev/null 2>&1 ||
    die "Your user's systemd cannot be reached. Log in to this account directly (not through su or sudo), or run: sudo loginctl enable-linger $(id -un)"
}

check_podman_version() {
  version=$(podman version --format '{{.Client.Version}}' 2>/dev/null) || version=''
  [ -n "$version" ] || version=$(podman --version 2>/dev/null | sed -n 's/^podman version \([^ ]*\).*/\1/p')
  major=${version%%.*}
  minor=${version#*.}
  minor=${minor%%.*}
  case "$major:$minor" in
    *[!0-9:]* | :* | *:) die "Cannot tell which version of Podman this is; 4.9 or newer is needed." ;;
  esac
  [ "$major" -gt 4 ] || { [ "$major" -eq 4 ] && [ "$minor" -ge 9 ]; } ||
    die "Podman $version is too old: 4.9 or newer is needed."
  passed "Podman $version"
}

find_quadlet() {
  for quadlet in "$given_quadlet" /usr/libexec/podman/quadlet /usr/lib/podman/quadlet /usr/local/libexec/podman/quadlet; do
    if [ -n "$quadlet" ] && [ -x "$quadlet" ]; then
      passed "quadlet at $quadlet"
      return 0
    fi
  done
  die "Podman's quadlet generator was not found. Install your distribution's full podman package."
}

check_machine() {
  say "Checking this machine"
  [ "$(uname -s)" = Linux ] || die "This installer is for Linux."
  passed Linux
  [ "$(id -u)" != 0 ] || die "Run this as your own user, not as root: the service is rootless."
  passed "not root"
  command -v podman >/dev/null 2>&1 || die "Install Podman 4.9 or newer first."
  check_podman_version
  [ "$(podman info --format '{{.Host.Security.Rootless}}' 2>/dev/null)" = true ] ||
    die "Podman is not rootless for this user. Give it subordinate ids with
  sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 $(id -un)
then run podman system migrate, and this again."
  passed "rootless Podman"
  find_quadlet
  reach_user_systemd
  passed "your user's systemd"
}

read_env() {
  sed -n "s/^$2=//p" "$1" 2>/dev/null | tail -n 1
}

# Sets a key in place, or removes it when no value is given. Other lines stay as they are.
edit_env() {
  edited=$(mktemp "${1%/*}/.new.XXXXXX")
  awk -v key="$2=" -v line="${3+$2=$3}" '
    index($0, key) == 1 { if (line != "" && !done) print line; done = 1; next }
    { print }
    END { if (line != "" && !done) print line }
  ' "$1" >"$edited" || {
    rm -f "$edited"
    die "$1 could not be read, so it was left as it is."
  }
  chmod 600 "$edited"
  mv -f "$edited" "$1"
}

# Writes stdin beside the target and renames it over, so a reader never sees half a file.
put_file() {
  pending=$(mktemp "${2%/*}/.new.XXXXXX")
  cat >"$pending"
  chmod "$1" "$pending"
  mv -f "$pending" "$2"
}

is_reference() {
  case $1 in
    '' | *[!A-Za-z0-9/:._@-]*) return 1 ;;
  esac
}

repo_digest() {
  podman image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$1" 2>/dev/null |
    grep "^$2@sha256:" | head -n 1
}

# Prints the HTTP status, or 000 when there was no answer.
http_read() {
  status=$(curl -sSL --max-time 20 -o "$2" -w '%{http_code}' "$1" 2>/dev/null) || status=000
  say "$status"
}

json_text() {
  tr -d '\n' <"$2" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p"
}

published_image() {
  name_one="Try again later, or name a version: ZYNAI_INSTALL_IMAGE=$image_repo:vX.Y.Z"
  case $(http_read "$feed/main/channels/stable.json" "$work/stable.json") in
    200)
      image=$(json_text image "$work/stable.json")
      say "$image" | grep -Eq "^$image_repo@sha256:[0-9a-f]{64}\$" ||
        die "The stable channel names no usable image. $name_one"
      ;;
    404)
      # No version is marked stable yet.
      [ "$(http_read "$latest_release" "$work/release.json")" = 200 ] ||
        die "The newest release could not be read. $name_one"
      release=$(json_text tag_name "$work/release.json")
      say "$release" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' || die "The newest release has no version tag. $name_one"
      image=$image_repo:$release
      ;;
    *) die "The stable channel could not be read. $name_one" ;;
  esac
}

choose_image() {
  pull=yes
  if [ -n "$given_image" ]; then
    if is_reference "$given_image" &&
      say "${given_image##*/}" | grep -Eq '(@sha256:[0-9a-f]{64}$|^[^:@]+:v?[0-9]+\.[0-9]+\.[0-9]+([.-][A-Za-z0-9.-]+)?$)'; then
      image=$given_image
    else
      die "ZYNAI_INSTALL_IMAGE must name a release tag or a digest, never latest: $given_image"
    fi
  else
    image=$(read_env "$dir/.env" ZYNAI_IMAGE)
    if [ -n "$image" ]; then
      is_reference "$image" || die "$dir/.env names an image that cannot be used: $image"
      say "Keeping the image $image, the one already installed."
      reuse_local_image
    else
      published_image
    fi
  fi
  [ "$pull" = no ] || pull_image
}

reuse_local_image() {
  case $image in "$image_repo"*@sha256:*) return 0 ;; esac
  podman image exists "$image" 2>/dev/null || return 0
  digest=$(repo_digest "$image" "$image_repo")
  if [ -n "$digest" ]; then image=$digest; else pull=no; fi
}

pull_image() {
  say "Downloading $image"
  podman pull -q "$image" >/dev/null || die "Could not download $image. Check the network and the name, then run this again."
  case $image in
    *@sha256:*) ;;
    *)
      # A tag moves. Pinned by digest, a restart never brings a version nobody chose.
      digest=$(repo_digest "$image" "${image%:*}")
      [ -n "$digest" ] || die "Podman reports no digest for $image, so it cannot be pinned."
      image=$digest
      ;;
  esac
}

image_user() {
  image_uid=$(podman run --rm --network none --entrypoint id "$image" -u) || die "Could not run $image."
  image_gid=$(podman run --rm --network none --entrypoint id "$image" -g) || die "Could not run $image."
  case "$image_uid:$image_gid" in
    *[!0-9:]* | :* | *:) die "$image did not say which user it runs as." ;;
  esac
}

render_unit() {
  relabel=''
  if command -v selinuxenabled >/dev/null 2>&1 && selinuxenabled; then relabel=:Z; fi
  shown=$dir
  case $dir in "$HOME"/*) shown="~/${dir#"$HOME"/}" ;; esac
  cat <<UNIT
# Written by Zyn AI's Podman installer, and written again each time it runs.
#
# Network=host gives the server and its bots this machine's network: a port a bot
# opens on 0.0.0.0 is open on every address, bots reach every loopback service,
# and every local account counts as the owner.
[Unit]
Description=Zyn AI server, rootless Podman
Documentation=$guide

[Container]
ContainerName=$name
Image=$image
# 127.0.0.1 only, or private addresses as well with ZYNAI_LAN=1. No port is forwarded.
Network=host
UserNS=keep-id:uid=$image_uid,gid=$image_gid
Volume=$dir/data:/data$relabel
EnvironmentFile=$dir/server.env
Environment=ZYNAI_PODMAN_SERVICE=$shown
ShmSize=512m
# The port is read inside the container when the check runs. Podman 4.9 does not
# end a check against a server that accepts and never answers, hence --max-time.
HealthCmd=curl -sf --max-time 4 http://127.0.0.1:\$\${ZYNAI_PORT:-8799}/api/health | grep -q $health_marker
HealthInterval=30s
HealthTimeout=5s
HealthRetries=3
HealthStartPeriod=120s
HealthOnFailure=kill

[Service]
Restart=on-failure
RestartSec=5
# Room to download the image again, and for a slow first start.
TimeoutStartSec=900
TimeoutStopSec=70

[Install]
WantedBy=default.target
UNIT
}

# Asks quadlet itself before anything is written.
check_unit() {
  mkdir "$work/quadlet"
  render_unit >"$work/quadlet/$name.container"
  generated=$(QUADLET_UNIT_DIRS=$work/quadlet "$quadlet" -dryrun -user 2>&1) || generated="quadlet failed:
$generated"
  case $generated in
    *"---$name.service---"*) ;;
    *) die "This Podman cannot make a service from the unit, so nothing was changed.
$generated" ;;
  esac
}

write_settings() {
  refuse_during_update
  mkdir -p "$dir"
  chmod 700 "$dir"
  if [ ! -d "$dir/data" ]; then
    mkdir "$dir/data"
    chmod 700 "$dir/data"
  fi

  settings=$dir/server.env
  settings_before=$(cat "$settings" 2>/dev/null || true)
  if [ ! -f "$settings" ]; then
    put_file 600 "$settings" <<SETTINGS
# Settings of the $name service. Apply a change with: systemctl --user restart $name
ZYNAI_PORT=8799
ZYNAI_WEBHOOK_PORT=8800
ZYNAI_SERVER_NAME=zynai-podman
# How the app writes the commands it asks you to run.
ZYNAI_CLI_PREFIX=podman exec -it $name zynai
SETTINGS
  fi
  if [ -n "$port" ]; then
    edit_env "$settings" ZYNAI_PORT "$port"
    edit_env "$settings" ZYNAI_WEBHOOK_PORT "$((port + 1))"
  fi
  case $lan in
    on) edit_env "$settings" ZYNAI_LAN 1 ;;
    off) edit_env "$settings" ZYNAI_LAN ;;
  esac
  if [ -n "$public_url" ]; then
    edit_env "$settings" ZYNAI_PUBLIC_URL "$public_url"
    edit_env "$settings" ZYNAI_WEBHOOK_PUBLIC_URL "$public_url"
  fi

  server_port=$(read_env "$settings" ZYNAI_PORT)
  case $server_port in '' | *[!0-9]*) server_port=8799 ;; esac
  [ -e "$dir/.env" ] || put_file 600 "$dir/.env" </dev/null
  edit_env "$dir/.env" ZYNAI_IMAGE "$image"
  say "$unit" | put_file 600 "$dir/podman.unit"
}

write_unit() {
  mkdir -p "$unit_dir"
  wanted=$(render_unit)
  changed=no
  [ -f "$unit" ] && [ "$wanted" = "$(cat "$unit")" ] || changed=yes
  [ "$settings_before" = "$(cat "$settings")" ] || changed=yes
  say "$wanted" | put_file 644 "$unit"
  systemctl --user daemon-reload || die "systemd could not load the unit $unit."
}

fetch() {
  curl -fsSL --max-time 60 -o "$2" "$1" 2>/dev/null
}

# Only an update.sh that knows Podman installs will do: one that reads podman.unit.
place_updater() {
  label=$(podman image inspect --format '{{index .Config.Labels "org.opencontainers.image.version"}}' "$image" 2>/dev/null) || label=''
  tag=''
  if say "$label" | grep -Eq '^v?[0-9]+\.[0-9]+\.[0-9]+$'; then tag=v${label#v}; fi
  if [ -n "$given_source" ]; then
    set -- "$given_source"
  elif [ -n "$tag" ]; then
    set -- "$feed/$tag" "$feed/main"
  else
    set -- "$feed/main"
  fi
  for source; do
    rm -f "$work/update.sh"
    if fetch "$source/deploy/update.sh" "$work/update.sh" && [ -s "$work/update.sh" ] && grep -q 'podman\.unit' "$work/update.sh"; then
      put_file 755 "$dir/update.sh" <"$work/update.sh"
      return 0
    fi
  done
  say "update.sh could not be downloaded. Run this installer again later to add it."
}

start_service() {
  running=no
  if systemctl --user is-active --quiet "$name"; then running=yes; fi
  if [ "$running" = no ] && [ -n "$(ss -ltnH "( sport = :$server_port )" 2>/dev/null)" ]; then
    die "Something else already listens on port $server_port. If another server runs there, choose another port with --port."
  fi
  if [ "$changed" = yes ] || [ "$running" = no ]; then
    refuse_during_update
    say "Starting Zyn AI..."
    systemctl --user restart "$name" || die "Zyn AI did not start. See: journalctl --user -u $name -n 50"
  fi

  waited=0
  until curl -sf --max-time 5 "http://127.0.0.1:$server_port/api/health" 2>/dev/null | grep -q "$health_marker"; do
    [ "$waited" -lt "$health_wait" ] ||
      die "Zyn AI did not answer within $health_wait seconds. See: journalctl --user -u $name -n 50"
    sleep 3
    waited=$((waited + 3))
  done
}

report() {
  say ""
  say "Zyn AI is running as your user's service ($name), on http://127.0.0.1:$server_port."
  if [ "$(read_env "$settings" ZYNAI_LAN)" = 1 ]; then
    say "The port also answers other devices on this network, from private addresses only, over plain http. Each device pairs."
  fi
  cat <<REPORT

Pair a device:  podman exec -it $name zynai pair
Log:            journalctl --user -u $name -f
Update:         $dir/update.sh
Data:           $dir/data

The server shares this machine's network:
  - a port a bot opens on 0.0.0.0 is open on every address of this machine
  - bots reach every loopback service, and every local account counts as the owner
  - use it only on a machine you alone sign in to, behind a firewall (--local keeps the port to this machine)
$guide

REPORT
  account=$(id -un)
  if [ "$(loginctl show-user "$account" -p Linger --value 2>/dev/null)" = yes ]; then
    say "It starts at boot, without anyone logged in."
  else
    say "It stops when you log out, and does not start at boot until your user may run services alone:"
    say "  sudo loginctl enable-linger $account"
  fi
}

remove_service() {
  choose_folder
  refuse_during_update
  reach_user_systemd
  systemctl --user stop "$name" >/dev/null 2>&1 || true
  rm -f "$unit"
  systemctl --user daemon-reload >/dev/null 2>&1 || true
  rm -f "$dir/podman.unit"
  cat <<REMOVED
The $name service is stopped and removed. Your data stays in $dir/data.

To delete the data (some files belong to the container's other user ids):
  podman unshare rm -rf $dir
Data copies that update.sh kept:
  podman volume ls --filter label=com.zynai.role=update-backup
Downloaded images:
  podman image ls $image_repo
REMOVED
}

main() {
  parse_options "$@"
  read_overrides
  locate_service
  if [ "$uninstall" = yes ]; then
    remove_service
    return 0
  fi

  check_machine
  choose_folder
  refuse_docker_folder
  refuse_during_update
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT

  choose_image
  image_user
  check_unit
  write_settings
  write_unit
  place_updater
  start_service
  report
}

main "$@"
