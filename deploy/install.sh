#!/bin/sh
# Installs, repairs or removes a Zyn AI server on Ubuntu: the server's image and Caddy (automatic HTTPS) under Docker
# Compose, the bots' sandbox, update.sh and the app's "Update server" button. It deletes no data and sends no telemetry.
#
# Every step is a function and only the last line calls main, so a download cut off part-way runs nothing: the last
# argument of that line is what main looks for before it does anything.
set -eu

SCRIPT_URL=https://raw.githubusercontent.com/Ayyappan9115/zyn-ai-releases/main/deploy/install.sh
RAW=https://raw.githubusercontent.com/Ayyappan9115/zyn-ai-releases
RELEASES_API=https://api.github.com/repos/Ayyappan9115/zyn-ai-releases/releases/latest
REPOSITORY=ghcr.io/ayyappan9115/zyn-ai
REGISTRY_API=https://ghcr.io/v2/ayyappan9115/zyn-ai
MANIFEST_TYPES="application/vnd.oci.image.index.v1+json,application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.list.v2+json,application/vnd.docker.distribution.manifest.v2+json"
# The same list as BOX_WARN_ONLY_CHECKS in shared/bot-sandbox.ts.
SANDBOX_WARN_ONLY="keyring-denied hostname-private cpu-list-readable fly-api-hidden egress-public-allowed nested-userns-blocked"

box_file_names() {
  SECCOMP=seccomp-zynai-home.json
  APPARMOR_PROFILE=zynai-home-narrow
}

# ---- printing --------------------------------------------------------------------------------------------------------

say() { printf '%s\n' "$*"; }
ok() { printf '  ok    %s\n' "$*"; }
note() { printf '  note  %s\n' "$*"; }
fix() {
  printf '  FIX   %s\n' "$*"
  fails=$((fails + 1))
}
die() {
  printf '%s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<EOF
Installs or repairs a Zyn AI server on Ubuntu 22.04 or 24.04.

  curl -fsSL $SCRIPT_URL | sudo sh -s -- --domain zynai.example.com
  curl -fsSL $SCRIPT_URL | sudo sh -s -- --check --domain zynai.example.com
  curl -fsSL $SCRIPT_URL | sudo sh -s -- --uninstall

Options:
  --check            only check this server; change nothing
  --uninstall        stop the server and remove its containers; data is kept
  --domain NAME      the public name Caddy gets a certificate for
  --email ADDRESS    may also sign in with an emailed code
  --dir PATH         install folder (default /opt/zynai)
  --install-docker   install Docker with get.docker.com if it is missing
  --no-sandbox       run bots without the sandbox (only for a server you alone use)
  -h, --help         show this help

A licence goes in after sudo, so it is not on the installer's command line:
  curl -fsSL $SCRIPT_URL | sudo ZYNAI_LICENSE_KEY="\$(cat licence.txt)" sh -s -- --domain zynai.example.com
EOF
}

bad_usage() {
  printf '%s\n\n' "$1" >&2
  usage >&2
  exit 1
}

# ---- settings and arguments ------------------------------------------------------------------------------------------

# ZYNAI_<name>, else the second argument.
setting() { eval "printf '%s' \"\${ZYNAI_$1:-\${2-}}\""; }

number_setting() {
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

parse_args() {
  mode=install
  domain=''
  email=''
  dir=''
  code=''
  sandbox=on
  install_docker=''
  complete=''
  shown=''
  while [ $# -gt 0 ]; do
    case $1 in
      --script-complete) complete=1 ;;
      --check) mode=check ;;
      --uninstall) mode=uninstall ;;
      --install-docker) install_docker=1 ;;
      --no-sandbox) sandbox=off ;;
      --domain | --email | --dir)
        { [ $# -ge 3 ] && [ -n "$2" ]; } || bad_usage "$1 needs a value"
        option_value "$1" "$2"
        shown="$shown $1 $2"
        shift 2
        continue
        ;;
      --domain=?* | --email=?* | --dir=?*) option_value "${1%%=*}" "${1#*=}" ;;
      --domain= | --email= | --dir=) bad_usage "${1%=} needs a value" ;;
      -h | --help)
        usage
        exit 0
        ;;
      -*) bad_usage "unknown option: $1" ;;
      *)
        code=$1
        shown="$shown <your-code>"
        shift
        continue
        ;;
    esac
    [ "$1" = --script-complete ] || shown="$shown $1"
    shift
  done
  [ -n "$complete" ] || die "This installer did not download completely. Nothing was run; try again."
}

option_value() {
  case $1 in
    --domain) domain=$2 ;;
    --email) email=$2 ;;
    --dir) dir=$2 ;;
  esac
}

check_domain() {
  [ -n "$domain" ] || return 0
  domain=$(printf '%s' "$domain" | tr '[:upper:]' '[:lower:]')
  case $domain in
    *://* | */*) die "Give the name alone (zynai.example.com), without https:// or a path." ;;
  esac
  only "$domain" 'a-z0-9.-' || die "The domain may only hold letters, digits, dots and dashes."
  case $domain in
    .* | -* | *. | *..*) die "\"$domain\" is not a domain name." ;;
    *.*) ;;
    *) die "\"$domain\" is not a full domain name (like zynai.example.com)." ;;
  esac
}

check_email() {
  [ -n "$email" ] || return 0
  only "$email" 'A-Za-z0-9@._+-' || die "That email address has characters this installer does not accept."
  case $email in
    *@*@*) die "That is not one email address." ;;
    ?*@?*.?*) ;;
    *) die "That is not an email address (like you@example.com)." ;;
  esac
}

check_licence() {
  [ -n "$licence" ] || return 0
  bad="ZYNAI_LICENSE_KEY is not a Zyn AI licence; check that the whole text was copied."
  only "$licence" 'A-Za-z0-9._-' || die "$bad"
  case $licence in
    *.*.*.*) die "$bad" ;;
    zynai1.?*.?*) ;;
    *) die "$bad" ;;
  esac
}

choose_dir() {
  [ -n "$dir" ] || dir=$(setting INSTALL_DIR)
  if [ -z "$dir" ]; then
    dir=/opt/zynai
  fi
  case $dir in
    /) die "The install folder cannot be /." ;;
    /*) ;;
    *) die "The install folder must be an absolute path." ;;
  esac
  only "$dir" 'A-Za-z0-9/._-' || die "The install folder may only hold letters, digits, / . _ and -."
  dir=${dir%/}
}

validate() {
  if [ -n "$code" ] && [ -z "$admin_url" ]; then
    die "No hosted Zyn AI service is running: run again without the code."
  fi
  check_domain
  check_email
  only "$code" 'A-Za-z0-9-' || die "A connection code holds only letters, digits and dashes."
  licence=$(setting LICENSE_KEY)
  check_licence
  choose_dir
}

# ---- the install's .env ----------------------------------------------------------------------------------------------

env_line() { sed -n "s/^$1=//p" "$dir/.env" | tail -n 1; }

# The last NAME= line's value.
env_get() {
  [ -r "$dir/.env" ] || return 0
  value=$(env_line "$1")
  value=$(printf '%s' "$value" | tr -d '\r')
  value=${value#\"}
  printf '%s' "${value%\"}"
}

# Drops every line of the name $1 and puts line $2 (when not empty) where the first one was. The line travels in the
# environment so it is never on a command line and awk reads no escapes in it.
env_rewrite() {
  next=$(mktemp "$dir/.env.XXXXXX")
  if [ -f "$dir/.env" ]; then
    LINE="$2" awk -v a="$1=" '
      index($0, a) == 1 { if (ENVIRON["LINE"] != "" && !put) { print ENVIRON["LINE"]; put = 1 } next }
      { print }
      END { if (ENVIRON["LINE"] != "" && !put) print ENVIRON["LINE"] }
    ' "$dir/.env" >"$next"
  else
    printf '# Settings of this Zyn AI server. The installer keeps the lines you add here.\n' >"$next"
    [ -z "$2" ] || printf '%s\n' "$2" >>"$next"
  fi
  chmod 600 "$next"
  mv -f "$next" "$dir/.env"
}

env_set() { env_rewrite "$1" "$1=$2"; }

env_unset() { env_rewrite "$1" ''; }

sandbox_in_use() {
  case $(env_get COMPOSE_FILE) in *compose.box.yaml*) return 0 ;; esac
  return 1
}

write_env() {
  env_set DOMAIN "$domain"
  env_set ZYNAI_IMAGE "$image"
  [ -z "$licence" ] || env_set ZYNAI_LICENSE_KEY "$licence"
  [ -n "$email" ] || return 0
  list=$(env_get ZYNAI_SIGNIN_EMAILS)
  case ",$(printf '%s' "$list" | tr -d ' ')," in
    *",$email,"*) ;;
    *) env_set ZYNAI_SIGNIN_EMAILS "${list:+$list,}$email" ;;
  esac
}

# ---- preflight ---------------------------------------------------------------------------------------------------------

os_field() { sed -n "s/^$1=//p" "$sysroot/etc/os-release" | head -n 1 | tr -d "\"'"; }

check_os() {
  if [ ! -r "$sysroot/etc/os-release" ]; then
    fix "cannot read /etc/os-release; Zyn AI installs on Ubuntu 22.04 or 24.04"
    return 0
  fi
  os_id=$(os_field ID)
  os_version=$(os_field VERSION_ID)
  case $os_id:$os_version in
    ubuntu:22.04 | ubuntu:24.04) ok "operating system: Ubuntu $os_version" ;;
    *)
      if [ "$(setting INSTALL_ALLOW_UNTESTED_OS)" = 1 ]; then
        note "operating system: $os_id $os_version is not tested; going on as asked"
      else
        fix "this is $os_id $os_version; Zyn AI installs on Ubuntu 22.04 or 24.04"
      fi
      ;;
  esac
}

check_machine() {
  arch=$(uname -m 2>/dev/null) || arch=unknown
  if [ "$arch" = x86_64 ]; then ok "processor: x86-64"; else fix "this processor is $arch; Zyn AI needs Intel or AMD (x86-64) for now"; fi
  cores=$(nproc 2>/dev/null) || cores=0
  case $cores in '' | *[!0-9]*) cores=0 ;; esac
  if [ "$cores" -ge 2 ]; then ok "processor cores: $cores"; else fix "Zyn AI needs at least 2 processor cores; this server has $cores"; fi
  kilobytes=$(awk '$1 == "MemTotal:" { print $2 }' "$sysroot/proc/meminfo" 2>/dev/null) || kilobytes=''
  case $kilobytes in '' | *[!0-9]*) kilobytes=0 ;; esac
  megabytes=$((kilobytes / 1024))
  tenths=$((megabytes * 10 / 1024))
  if [ "$megabytes" -lt 3500 ]; then
    fix "Zyn AI needs at least 4 GB of memory; this server has $((tenths / 10)).$((tenths % 10)) GB"
    return 0
  fi
  ok "memory: $((tenths / 10)).$((tenths % 10)) GB"
  [ "$megabytes" -ge 7500 ] || note "8 GB of memory is recommended"
}

check_docker() {
  security=''
  if ! command -v docker >/dev/null 2>&1; then
    docker_state=missing
    return 0
  fi
  docker_state=broken
  engine=$(docker version --format '{{.Server.Version}}' 2>/dev/null) || engine=''
  if [ -z "$engine" ]; then
    if [ "$(id -u)" = 0 ]; then
      fix "Docker is installed but not running: sudo systemctl enable --now docker"
    else
      fix "Docker did not answer: run this with sudo (or start it: sudo systemctl enable --now docker)"
    fi
    return 0
  fi
  major=${engine%%.*}
  case $major in '' | *[!0-9]*) major=0 ;; esac
  if [ "$major" -lt 24 ]; then
    fix "Docker $engine is too old; install Docker 24 or newer (curl -fsSL https://get.docker.com | sh)"
    return 0
  fi
  security=$(docker info --format '{{json .SecurityOptions}}' 2>/dev/null) || security=''
  case $security in
    *rootless*)
      fix "Docker is running rootless; the server needs the standard Docker service"
      return 0
      ;;
  esac
  if ! docker compose version >/dev/null 2>&1; then
    fix "Docker Compose is missing: sudo apt-get install -y docker-compose-plugin"
    return 0
  fi
  docker_state=ready
  ok "Docker: $engine, with Compose"
}

missing_docker() {
  fix "Docker is not installed: run again with --install-docker, or install it with curl -fsSL https://get.docker.com | sh"
}

existing_parent() {
  path=$1
  while [ ! -d "$path" ] && [ "$path" != / ] && [ "$path" != . ]; do path=$(dirname "$path"); done
  printf '%s' "$path"
}

free_gigabytes() { df -Pk "$1" 2>/dev/null | awk 'NR == 2 { print int($4 / 1048576) }'; }

check_disk() {
  docker_root=''
  if [ "$docker_state" = ready ]; then docker_root=$(docker info --format '{{.DockerRootDir}}' 2>/dev/null) || docker_root=''; fi
  least=''
  where=''
  for place in "$dir" "$docker_root"; do
    [ -n "$place" ] || continue
    place=$(existing_parent "$place")
    free=$(free_gigabytes "$place") || free=''
    case $free in
      '' | *[!0-9]*)
        fix "the free disk where $place is could not be read, and Zyn AI needs 20 GB; make df -Pk $place work"
        return 0
        ;;
    esac
    if [ -z "$least" ] || [ "$free" -lt "$least" ]; then
      least=$free
      where=$place
    fi
  done
  if [ "$least" -lt 20 ]; then
    fix "only $least GB free where $where is; free $((20 - least)) GB more (Zyn AI needs 20 GB)"
  else
    ok "free disk: $least GB"
  fi
}

our_container_publishes() {
  [ "$docker_state" = ready ] || return 1
  [ -n "$(docker ps -q --filter "label=com.docker.compose.project.working_dir=$dir" --filter "publish=$1" 2>/dev/null)" ]
}

check_ports() {
  if ! command -v ss >/dev/null 2>&1; then
    note "ports 80 and 443: not checked (there is no ss tool)"
    return 0
  fi
  ours=''
  taken=''
  for port in 80 443; do
    listener=$(ss -Hltnp "sport = :$port" 2>/dev/null) || listener=''
    [ -n "$listener" ] || continue
    if our_container_publishes "$port"; then
      ours=1
      continue
    fi
    taken=1
    owner=$(printf '%s\n' "$listener" | sed -n 's/.*users:(("\([^"]*\)".*/\1/p' | head -n 1)
    case $owner in
      docker-proxy) fix "port $port is published by another Docker container; stop that container (docker ps shows it)" ;;
      '') fix "port $port is in use; stop what listens on it (sudo ss -ltnp shows it)" ;;
      *) fix "port $port is in use by $owner; stop and disable it: sudo systemctl disable --now $owner" ;;
    esac
  done
  [ -z "$taken" ] || return 0
  if [ -n "$ours" ]; then ok "ports 80 and 443: held by this install"; else ok "ports 80 and 443: free"; fi
}

check_namespaces() {
  [ "$sandbox" = on ] || return 0
  most=$(cat "$sysroot/proc/sys/user/max_user_namespaces" 2>/dev/null) || most=''
  clone=$(cat "$sysroot/proc/sys/kernel/unprivileged_userns_clone" 2>/dev/null) || clone=''
  if [ "$most" = 0 ] || { [ -n "$clone" ] && [ "$clone" != 1 ]; }; then
    fix "user namespaces are off and the bots' sandbox needs them: printf 'user.max_user_namespaces=63000\nkernel.unprivileged_userns_clone=1\n' | sudo tee /etc/sysctl.d/90-zynai.conf && sudo sysctl --system (or run with --no-sandbox)"
    return 0
  fi
  ok "user namespaces: on"
}

check_apparmor() {
  if [ "$sandbox" = off ]; then
    note "the bots' sandbox will not be prepared, as asked; only for a server you alone sign in to"
    return 0
  fi
  enabled=$(cat "$sysroot/sys/module/apparmor/parameters/enabled" 2>/dev/null) || enabled=''
  if [ "$enabled" != Y ] || ! command -v apparmor_parser >/dev/null 2>&1; then
    fix "AppArmor is off or apparmor_parser is missing, so the bots' sandbox cannot be prepared: sudo apt-get install -y apparmor, then restart (or run with --no-sandbox)"
    return 0
  fi
  if [ "$docker_state" = ready ]; then
    lacks=''
    case $security in *name=apparmor*) ;; *) lacks=1 ;; esac
    case $security in *name=seccomp*) ;; *) lacks=1 ;; esac
    if [ -n "$lacks" ]; then
      fix "this Docker does not use AppArmor and seccomp; install a current Docker (or run with --no-sandbox)"
      return 0
    fi
  fi
  ok "bots' sandbox: AppArmor is on, so this server can be prepared for it"
}

public_address() {
  curl -4 -fsS --max-time 10 https://cloudflare.com/cdn-cgi/trace 2>/dev/null | sed -n 's/^ip=//p' | head -n 1
}

check_dns() {
  if [ -z "$domain" ]; then
    note "domain: not checked (give --domain to check it)"
    return 0
  fi
  if [ "$(setting INSTALL_SKIP_DNS)" = 1 ]; then
    note "domain: not checked, as asked"
    return 0
  fi
  public=$(public_address) || public=''
  resolved=$(getent ahostsv4 "$domain" 2>/dev/null | awk '{ print $1 }' | sort -u) || resolved=''
  if [ -z "$resolved" ]; then
    fix "$domain does not resolve yet. Add an A record for it that points at ${public:-the public address of this server}"
    return 0
  fi
  local_addresses=$(ip -o -4 addr show scope global 2>/dev/null | awk '{ sub(/\/.*/, "", $4); print $4 }') || local_addresses=''
  for address in $resolved; do
    for mine in $public $local_addresses; do
      if [ "$address" = "$mine" ]; then
        ok "DNS: $domain points at this server ($address)"
        return 0
      fi
    done
  done
  fix "$domain points at $(printf '%s' "$resolved" | tr '\n' ' '), not at this server: set its A record to ${public:-the public address of this server} (at Cloudflare choose \"DNS only\"; behind a load balancer set ZYNAI_INSTALL_SKIP_DNS=1)"
}

check_outbound() {
  set -- https://ghcr.io/v2/ https://pkg-containers.githubusercontent.com/ https://registry-1.docker.io/v2/ \
    https://auth.docker.io/ https://production.cloudflare.docker.com/ https://acme-v02.api.letsencrypt.org/directory
  [ "$docker_state" != missing ] || set -- "$@" https://get.docker.com/ https://download.docker.com/
  [ -z "$code" ] || set -- "$@" "${admin_url%/}/"
  files=$(setting INSTALL_SOURCE "$RAW")
  case $files in
    https://*)
      files=${files#https://}
      set -- "$@" "https://${files%%/*}/"
      ;;
  esac
  blocked=''
  for url; do
    # Any HTTP answer, whatever its status, means the host is reachable.
    if ! curl -sS -o /dev/null --max-time 15 "$url" >/dev/null 2>&1; then
      host=${url#*://}
      blocked="$blocked ${host%%/*}"
    fi
  done
  if [ -n "$blocked" ]; then
    if [ -n "${https_proxy:-}${HTTPS_PROXY:-}" ]; then
      fix "this server is behind a web proxy the installer cannot use, and cannot reach:$blocked"
    else
      fix "outbound HTTPS is blocked; open the firewall to:$blocked"
    fi
    return 0
  fi
  ok "outbound: the image registries and Let's Encrypt are reachable"
  note "signing in with an emailed code needs your own mail server (ZYNAI_SIGNIN_SMTP_URL); pairing codes work without one"
}

check_clock() {
  header=$(curl -sI --max-time 15 https://ghcr.io/v2/ 2>/dev/null | tr -d '\r' | sed -n 's/^[Dd][Aa][Tt][Ee]: *//p' | head -n 1) || header=''
  theirs=''
  [ -z "$header" ] || theirs=$(date -u -d "$header" +%s 2>/dev/null) || theirs=''
  if [ -z "$theirs" ]; then
    if [ "$(date -u +%Y)" -lt 2025 ]; then
      fix "this server's clock is wrong: sudo timedatectl set-ntp true"
    else
      note "clock: could not be compared with another server's"
    fi
    return 0
  fi
  skew=$(($(date -u +%s) - theirs))
  [ "$skew" -ge 0 ] || skew=$((0 - skew))
  if [ "$skew" -gt 300 ]; then
    fix "this server's clock is off by $skew seconds: sudo timedatectl set-ntp true"
    return 0
  fi
  ok "clock: right"
  if command -v timedatectl >/dev/null 2>&1 && [ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" = no ]; then
    note "the clock is not synchronized with a time server (sudo timedatectl set-ntp true)"
  fi
}

# ---- the image registry ----------------------------------------------------------------------------------------------

new_token() {
  token=$(curl -fsS --max-time 15 "https://ghcr.io/token?scope=repository:ayyappan9115/zyn-ai:pull" 2>/dev/null |
    sed -n 's/.*"token" *: *"\([A-Za-z0-9._=+\/-]*\)".*/\1/p') || token=''
}

# One registry request. The token goes to curl on standard input, never on a command line.
registry() {
  printf 'header = "Authorization: Bearer %s"\n' "$token" | curl -K - -s --max-time 15 -H "Accept: $MANIFEST_TYPES" "$@"
}

# Sets status to the registry's answer for a tag or digest (000 when nothing answered).
registry_status() {
  attempt=0
  while :; do
    attempt=$((attempt + 1))
    [ -n "$token" ] || new_token
    status=$(registry -I -o /dev/null -w '%{http_code}' "$REGISTRY_API/manifests/$1" 2>/dev/null) || status=000
    case $status in
      200 | 404) return 0 ;;
      401 | 403) token='' ;;
    esac
    [ "$attempt" -lt 3 ] || return 0
    sleep 2
  done
}

# Lines of standard input: true when one of them is the image's "I am a server with the sandbox" marker.
has_marker() {
  grep -qx ZYNAI_SERVER_IMAGE=1
}

image_marked() {
  docker image inspect -f '{{json .Config.Env}}' "$image" 2>/dev/null | tr '"' '\n' | has_marker
}

# Reads the image's configuration from the registry without downloading it: 0 marked, 1 not, 2 no answer.
registry_marker() {
  case $image in
    "$REPOSITORY"@*) reference=${image#*@} ;;
    "$REPOSITORY":*@*) reference=${image#*@} ;;
    "$REPOSITORY":*) reference=${image##*:} ;;
    *) return 2 ;;
  esac
  body=$(registry -fL "$REGISTRY_API/manifests/$reference" 2>/dev/null | tr -d ' \n\r\t') || return 2
  case $body in
    *'"manifests":'*)
      reference=$(printf '%s\n' "$body" | sed 's/},{/}\
{/g' | grep '"os":"linux"' | grep -E '"architecture":"(amd64|arm64)"' | head -n 1 |
        sed -n 's/.*"digest":"\(sha256:[0-9a-f]*\)".*/\1/p')
      [ -n "$reference" ] || return 2
      body=$(registry -fL "$REGISTRY_API/manifests/$reference" 2>/dev/null | tr -d ' \n\r\t') || return 2
      ;;
  esac
  reference=$(printf '%s\n' "$body" | sed -n 's/.*"config":{[^}]*"digest":"\(sha256:[0-9a-f]*\)".*/\1/p')
  [ -n "$reference" ] || return 2
  body=$(registry -fL "$REGISTRY_API/blobs/$reference" 2>/dev/null) || return 2
  [ -n "$body" ] || return 2
  printf '%s' "$body" | tr '"' '\n' | has_marker && return 0
  return 1
}

# The newest release's tag (vX.Y.Z), or nothing. A CI token, when given, goes on curl's standard input.
latest_release() {
  answer=''
  ci_token=$(setting INSTALL_GITHUB_TOKEN)
  if [ -n "$ci_token" ] && only "$ci_token" 'A-Za-z0-9_'; then
    answer=$(printf 'header = "Authorization: Bearer %s"\n' "$ci_token" | curl -K - -fsSL --max-time 15 "$RELEASES_API" 2>/dev/null) || answer=''
  fi
  [ -n "$answer" ] || answer=$(curl -fsSL --max-time 15 "$RELEASES_API" 2>/dev/null) || answer=''
  printf '%s' "$answer" | sed -n 's/.*"tag_name" *: *"\(v[0-9.]*\)".*/\1/p' | head -n 1
}

named_image() {
  if ! only "$image" 'A-Za-z0-9/:._@-'; then
    fix "ZYNAI_INSTALL_IMAGE is not an image name"
    image=''
    return 0
  fi
  case ${image##*/} in
    *@*) ;;
    *:latest)
      fix "latest follows every commit; name a release in ZYNAI_INSTALL_IMAGE, like $REPOSITORY:vX.Y.Z"
      image=''
      return 0
      ;;
    *:?*) ;;
    *)
      fix "ZYNAI_INSTALL_IMAGE needs a release tag, like $REPOSITORY:vX.Y.Z"
      image=''
      return 0
      ;;
  esac
  ok "version: $image, as asked"
}

newest_release() {
  tag=$(latest_release)
  if [ -z "$tag" ]; then
    fix "the newest release could not be read from GitHub (it limits requests, for up to an hour). Or name one: ZYNAI_INSTALL_IMAGE=$REPOSITORY:vX.Y.Z"
    return 0
  fi
  registry_status "$tag"
  case $status in
    200)
      image=$REPOSITORY:$tag
      ok "version: $tag, the newest release"
      ;;
    404) fix "the image of release $tag is not published yet; name another one: ZYNAI_INSTALL_IMAGE=$REPOSITORY:vX.Y.Z" ;;
    *) fix "the image registry did not answer for $tag (status $status); run this again in a few minutes" ;;
  esac
}

choose_image() {
  token=''
  image=$(setting INSTALL_IMAGE)
  if [ -n "$image" ]; then
    named_image
    return 0
  fi
  image=$(env_get ZYNAI_IMAGE)
  case $image in
    *@sha256:*)
      ok "version: the one update.sh pinned here; it stays until update.sh changes it"
      return 0
      ;;
  esac
  image=''
  registry_status stable
  case $status in
    200)
      image=$REPOSITORY:stable
      ok "version: the stable channel"
      ;;
    404) newest_release ;;
    *) fix "the image registry gave no answer about the stable version (status $status); run this again in a few minutes" ;;
  esac
}

check_version() {
  choose_image
  [ -n "$image" ] && [ "$sandbox" = on ] || return 0
  marked=0
  registry_marker || marked=$?
  [ "$marked" = 1 ] || return 0
  if sandbox_in_use; then
    fix "$image has no bots' sandbox, and this server's bots run in one; name a version with the sandbox, or run with --no-sandbox"
  else
    note "$image has no bots' sandbox yet: its bots run beside the server"
  fi
}

preflight() {
  fails=0
  image=''
  say "Checking this server..."
  have_curl=1
  if ! command -v curl >/dev/null 2>&1; then
    have_curl=''
    fix "curl isn't installed: sudo apt-get install -y curl"
  fi
  check_os
  check_machine
  check_docker
  check_disk
  check_ports
  check_namespaces
  check_apparmor
  if [ -z "$have_curl" ]; then
    note "the domain, outbound access, the clock and the version were not checked without curl"
    return 0
  fi
  check_dns
  check_outbound
  check_clock
  check_version
}

# ---- the files of the install ----------------------------------------------------------------------------------------

# put MODE PATH: standard input replaces the file in one rename.
put() {
  part=$(mktemp "$2.XXXXXX")
  cat >"$part"
  chmod "$1" "$part"
  mv -f "$part" "$2"
}

compose_text() {
  cat <<EOF
# Written by Zyn AI's installer (deploy/install.sh), and written again each time it runs: put your own settings in
# .env beside it. Caddy reaches the server over two Unix sockets in the edge volume instead of the network, so a server
# that restarts on its own, in a new network namespace, is still found.
name: $project
services:
  $service:
    image: \${ZYNAI_IMAGE:?run the installer again}
    restart: unless-stopped
    init: true
    shm_size: 512m
    volumes:
      - ./data:/data
      - edge:/run/zynai
      - $runner_state/request:/run/zynai-update/request
      - $runner_state/status:/run/zynai-update/status:ro
    environment:
      ZYNAI_PORT: "8799"
      ZYNAI_WEBHOOK_PORT: "8800"
      ZYNAI_TUNNEL_SOCKET: /run/zynai/http.sock
      ZYNAI_WEBHOOK_SOCKET: /run/zynai/hooks.sock
      ZYNAI_WEBHOOK_PUBLIC_URL: https://\${DOMAIN}
      ZYNAI_PUBLIC_URL: https://\${DOMAIN}
      ZYNAI_SERVER_NAME: \${ZYNAI_SERVER_NAME:-\${DOMAIN}}
      ZYNAI_CLI_PREFIX: docker compose exec $service zynai
      # No value: set in the server only when .env sets it.
      ZYNAI_SIGNIN_EMAILS:
      ZYNAI_SIGNIN_MEMBER_EMAILS:
      ZYNAI_SIGNIN_SMTP_URL:
      ZYNAI_SIGNIN_SMTP_FROM:
      ZYNAI_PHONE_RELAY:
      ZYNAI_LICENSE_KEY:
    healthcheck:
      test: ["CMD-SHELL", "curl -sf http://127.0.0.1:8799/api/health | grep -q zynai"]
      interval: 30s
      timeout: 5s
      retries: 3
  caddy:
    image: caddy:2
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    depends_on:
      $service:
        condition: service_started
    environment:
      DOMAIN: \${DOMAIN}
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - edge:/run/zynai
      - ./caddy/data:/data
      - ./caddy/config:/config
volumes:
  # The server's sockets, outside /data: every bot's sandbox can see /data.
  edge:
    driver_opts:
      type: tmpfs
      device: tmpfs
      o: "mode=1777,size=1m"
EOF
}

caddy_text() {
  cat <<EOF
{\$DOMAIN} {
	encode zstd gzip
	handle /hooks/* {
		reverse_proxy unix//run/zynai/hooks.sock
	}
	handle {
		reverse_proxy unix//run/zynai/http.sock {
			flush_interval -1
			header_up -Accept-Encoding
		}
	}
}
EOF
}

write_nobox() {
  printf '# The bots sandbox is off: the installer ran with --no-sandbox.\nservices:\n  %s:\n    environment:\n      ZYNAI_BOT_BOX: "0"\n' "$service" |
    put 644 "$dir/compose.nobox.yaml"
}

write_layout() {
  compose_text | put 644 "$dir/compose.yaml"
  [ ! -f "$dir/compose.nobox.yaml" ] || write_nobox
}

has_container() { [ -n "$(docker ps -aq "$@" 2>/dev/null)" ]; }

choose_names() {
  project=zynai
  service=zynai
  runner_state=/var/lib/zynai-update
}

other_projects() {
  docker ps -a --filter "label=com.docker.compose.project.working_dir=$dir" --format '{{.Label "com.docker.compose.project"}}' 2>/dev/null |
    grep -vx "$project" | grep . | sort -u || true
}

# Two servers on one data folder, or two Caddies on ports 80 and 443, must never run.
stop_other_projects() {
  moved=''
  for other in $(other_projects); do
    say "Stopping the $other Compose project, which also runs from $dir..."
    docker compose -p "$other" down --remove-orphans || die "Could not stop the $other project; nothing else was started."
    docker volume rm "${other}_edge" >/dev/null 2>&1 || true
    moved=$other
  done
}

# Puts the project this run stopped back, under its own names.
restore_project() {
  docker compose down --remove-orphans >/dev/null 2>&1 || true
  project=$moved
  service=zynai
  write_layout
  if quietly docker compose up -d --remove-orphans; then
    note "the $moved project runs again"
  else
    note "the $moved project did not start either"
  fi
}

# ---- files downloaded from the repository ----------------------------------------------------------------------------

# Only the pulled image's own version label counts, as vX.Y.Z.
version_tag() {
  label=$(docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.version"}}' "$image" 2>/dev/null) || label=''
  label=${label#v}
  case $label in
    '' | *[!0-9.]* | .* | *. | *..* | *.*.*.*) ;;
    *.*.*) printf 'v%s' "$label" ;;
  esac
}

choose_sources() {
  first_source=$(setting INSTALL_SOURCE)
  second_source=''
  [ -z "$first_source" ] || return 0
  tag=$(version_tag)
  [ -z "$tag" ] || first_source=$RAW/$tag
  second_source=$RAW/main
}

# Runs "$1" against one source after another until one has every file it needs.
from_a_source() {
  for source in "$first_source" "$second_source"; do
    [ -n "$source" ] || continue
    if "$1"; then return 0; fi
  done
  return 1
}

source_name() {
  case $source in
    "$RAW"/*) printf '%s' "${source#"$RAW"/}" ;;
    *) printf '%s' "$source" ;;
  esac
}

# fetch PATH DEST MODE: kept only when it arrives whole and is not empty.
fetch() {
  part=$(mktemp "$2.XXXXXX") || return 1
  if curl -fsSL --max-time 60 -o "$part" "$source/$1" 2>/dev/null && [ -s "$part" ] &&
    chmod "$3" "$part" && mv -f "$part" "$2"; then
    return 0
  fi
  rm -f "$part"
  return 1
}

get_updater() { fetch deploy/update.sh "$dir/update.sh" 755; }
get_runner() { fetch deploy/update-runner.sh "$dir/update-runner.sh" 755; }
get_box() {
  fetch deploy/box/prepare-host.sh "$dir/box/prepare-host.sh" 755 &&
    fetch deploy/box/compose.box.yaml "$dir/compose.box.yaml" 644 &&
    fetch "connector/profiles/$SECCOMP" "$dir/box/profiles/$SECCOMP" 644 &&
    fetch "connector/profiles/$APPARMOR_PROFILE.apparmor" "$dir/box/profiles/$APPARMOR_PROFILE.apparmor" 644
}

place_updaters() {
  if from_a_source get_updater; then
    note "placed the $(source_name) update.sh"
  else
    note "update.sh could not be downloaded; run the installer again to add it"
  fi
  from_a_source get_runner || rm -f "$dir/update-runner.sh"
}

# ---- the bots' sandbox -----------------------------------------------------------------------------------------------

# Puts the image the server runs back in .env, so nothing starts a version without the sandbox.
keep_running_image() {
  running=$(docker compose ps -aq "$service" 2>/dev/null | head -n 1) || running=''
  kept=''
  [ -z "$running" ] || kept=$(docker inspect -f '{{.Config.Image}}' "$running" 2>/dev/null) || kept=''
  [ -n "$kept" ] || kept=$before
  [ -z "$kept" ] || env_set ZYNAI_IMAGE "$kept"
}

own_projects() {
  printf '%s' "$project"
  for other in $(other_projects); do printf ' %s' "$other"; done
}

prepare_sandbox() {
  boxed=''
  if [ "$sandbox" = off ]; then
    write_nobox
    env_set COMPOSE_FILE compose.yaml:compose.nobox.yaml
    note "the bots' sandbox is off, as asked; Settings shows it off"
    return 0
  fi
  if ! image_marked; then
    if sandbox_in_use; then
      keep_running_image
      die "$image would run bots without the sandbox they run in here; the server was not restarted. Name a version with the sandbox in ZYNAI_INSTALL_IMAGE, or run with --no-sandbox."
    fi
    env_unset COMPOSE_FILE
    rm -f "$dir/compose.nobox.yaml"
    note "This Zyn AI version has no bots' sandbox yet. Run this command again after updating to a version that has it."
    return 0
  fi
  folder "$dir/box"
  folder "$dir/box/profiles"
  from_a_source get_box || die "The sandbox's files could not be downloaded from $source. Run this again, or with --no-sandbox."
  note "sandbox files are $(source_name)"
  say "Preparing this server for the bots' sandbox..."
  ZYNAI_PROFILES_DIR="$dir/box/profiles" ZYNAI_OWN_PROJECT="$(own_projects)" sh "$dir/box/prepare-host.sh" >/dev/null ||
    die "This server could not be prepared for the bots' sandbox (see above). Fix it, or run with --no-sandbox."
  env_set COMPOSE_FILE compose.yaml:compose.box.yaml
  rm -f "$dir/compose.nobox.yaml"
  write_layout
  boxed=1
}

# Turns one JSON value on standard input into "path<TAB>value" lines (results.0.id, failed.0, ...).
flatten() {
  awk '
    { text = text $0 " " }
    END { pos = index(text, "{"); if (pos) value("") }
    function space() { while (substr(text, pos, 1) ~ /[ \t\r\n]/) pos++ }
    function quoted(    out, c) {
      pos++
      while (pos <= length(text)) {
        c = substr(text, pos, 1)
        if (c == "\\") {
          c = substr(text, pos + 1, 1)
          if (c == "n" || c == "t" || c == "r") c = " "
          out = out c
          pos += 2
          continue
        }
        pos++
        if (c == "\"") break
        out = out c
      }
      return out
    }
    function value(path,    open, next_one, key, count, start) {
      space()
      open = substr(text, pos, 1)
      if (open == "{" || open == "[") {
        pos++
        if (open == "[") print path "\tlist"
        count = 0
        while (pos <= length(text)) {
          space()
          next_one = substr(text, pos, 1)
          if (next_one == "}" || next_one == "]") { pos++; return }
          if (next_one == ",") { pos++; continue }
          if (open == "{") { key = quoted(); space(); pos++ } else key = count++
          value(path (path == "" ? "" : ".") key)
        }
        return
      }
      if (open == "\"") { print path "\t" quoted(); return }
      start = pos
      while (pos <= length(text) && substr(text, pos, 1) !~ /[],} \t\r\n]/) pos++
      print path "\t" substr(text, start, pos - start)
    }
  '
}

# Reads the flattened self-check report and prints one verdict per line.
judge_report() {
  awk -F '\t' -v warn_only="$SANDBOX_WARN_ONLY" '
    BEGIN { split(warn_only, names, " "); for (i in names) warns[names[i]] = 1 }
    $1 == "box" { box = $2 }
    $1 == "results" { have_results = 1 }
    $1 == "failed" { failed_list = 1 }
    $1 ~ /^failed\./ { named++ }
    $1 ~ /^results\.[0-9]+\./ {
      split($1, part, ".")
      field[part[2], part[3]] = $2
      if (part[2] + 1 > count) count = part[2] + 1
    }
    END {
      if (box != "bwrap" || !have_results) { print "noanswer"; exit }
      for (i = 0; i < count; i++) {
        id = field[i, "id"]
        if (id == "config-hidden" && field[i, "ok"] == "true") config = 1
        if (field[i, "ok"] != "false") continue
        broken++
        severity = field[i, "severity"]
        if (severity == "") severity = (id != "" && (id in warns)) ? "warn" : "must"
        if (severity != "warn") { severity = "must"; must++ }
        print severity "\t" (id == "" ? "unnamed" : id) "\t" field[i, "detail"]
      }
      if (!config) print "config"
      if (!must && !broken && !(failed_list && !named)) print "unnamed"
    }
  '
}

stop_sandbox() {
  docker compose stop "$service" >/dev/null 2>&1 || true
  printf '%s\n' "$1" \
    "The server was stopped. To look: cd $dir && sudo docker compose start $service && sudo docker compose exec $service node dist-server/bot-box/box-check.js --public=none" \
    "Or run the installer again with --no-sandbox, for a server only you sign in to." >&2
  exit 1
}

self_check() {
  say "Checking that the bots' sandbox holds..."
  report=$(docker compose exec -T "$service" node dist-server/bot-box/box-check.js --public=none 2>/dev/null) || true
  verdicts=$(printf '%s\n' "$report" | flatten | judge_report)
  tab=$(printf '\t')
  broken=''
  noanswer=''
  unhidden=''
  unnamed=''
  while IFS="$tab" read -r kind check detail; do
    case $kind in
      noanswer) noanswer=1 ;;
      config) unhidden=1 ;;
      unnamed) unnamed=1 ;;
      warn) note "$check: $detail. It only warns: bots are still kept from the server's settings and keys" ;;
      must) broken="$broken $check" ;;
    esac
  done <<EOF
$verdicts
EOF
  [ -z "$noanswer" ] || stop_sandbox "The bots' sandbox self-check gave no answer."
  [ -z "$unhidden" ] || stop_sandbox "The self-check did not show that a bot cannot read the server's settings (config-hidden)."
  [ -z "$broken" ] || stop_sandbox "The bots' sandbox does not hold. Failed checks:$broken"
  [ -z "$unnamed" ] || stop_sandbox "The self-check failed on checks it did not name."
  say "The bots' sandbox is on: a bot cannot read the server's settings, keys or database, or other bots' work folders."
  note "bots share one home folder for their AI engines, and the engines' browser runs outside the sandbox"
}

# ---- the data folder and the Update server button --------------------------------------------------------------------

others_can_write() {
  case $(ls -ld "$1/") in
    ?????w* | ????????w*) return 0 ;;
  esac
  return 1
}

# A new folder is 755; one that exists keeps its mode, without group and other write.
folder() {
  if [ -d "$1" ]; then
    chmod go-w "$1"
  else
    mkdir -p "$1"
    chmod 755 "$1"
  fi
}

prepare_folders() {
  if [ -d "$dir/data" ] && others_can_write "$dir/data"; then
    chmod go-w "$dir/data/"
    note "$dir/data could be written by others; only its owner may now"
  fi
  folder "$dir"
  folder "$dir/caddy"
  folder "$dir/caddy/data"
  folder "$dir/caddy/config"
}

# Only when there is none: a data folder that exists is never touched.
create_data() {
  [ ! -e "$dir/data" ] || return 0
  uid=$(docker run --rm --network none --entrypoint id "$image" -u) || uid=''
  gid=$(docker run --rm --network none --entrypoint id "$image" -g) || gid=''
  case $uid in '' | *[!0-9]*) die "Could not learn which user the image runs as." ;; esac
  case $gid in '' | *[!0-9]*) die "Could not learn which user the image runs as." ;; esac
  mkdir -m 700 "$dir/data"
  chown "$uid:$gid" "$dir/data"
  chmod 700 "$dir/data"
}

place_button() {
  [ -f "$dir/update.sh" ] || return 0
  if [ ! -f "$dir/update-runner.sh" ]; then
    note "the app cannot update this server; update it with: sudo $dir/update.sh"
    return 0
  fi
  owner=$(stat -c %u:%g "$dir/data" 2>/dev/null) || owner=''
  if output=$(sh "$dir/update-runner.sh" --install --dir "$dir" --user "$owner" --no-restart 2>&1); then
    note "The app can update this server: Settings, Updates, Update server."
  else
    note "the app cannot update this server ($(printf '%s\n' "$output" | tail -n 1)); update it with: sudo $dir/update.sh"
  fi
}

# ---- starting and reporting ------------------------------------------------------------------------------------------

# Runs a command and shows its output only when it fails.
quietly() {
  log=$(mktemp)
  if "$@" >"$log" 2>&1; then
    rm -f "$log"
    return 0
  fi
  cat "$log" >&2
  rm -f "$log"
  return 1
}

wait_healthy() {
  limit=$(number_setting INSTALL_HEALTH_WAIT_S 240)
  waited=0
  while :; do
    server=$(docker compose ps -q "$service" 2>/dev/null | head -n 1) || server=''
    health=''
    [ -z "$server" ] || health=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$server" 2>/dev/null) || health=''
    [ "$health" != healthy ] || return 0
    [ "$waited" -lt "$limit" ] || die "Zyn AI did not become healthy within $limit seconds. See: cd $dir && sudo docker compose logs --tail 50"
    sleep 5
    waited=$((waited + 5))
  done
}

wait_https() {
  limit=$(number_setting INSTALL_HTTPS_WAIT_S 180)
  say "Waiting for the HTTPS certificate of $domain..."
  waited=0
  while :; do
    body=$(curl -fsS --max-time 10 --resolve "$domain:443:127.0.0.1" "https://$domain/api/health" 2>/dev/null) || body=''
    case $body in *zynai*) return 0 ;; esac
    [ "$waited" -lt "$limit" ] || break
    sleep 5
    waited=$((waited + 5))
  done
  die "Zyn AI is running, but https://$domain did not answer within $limit seconds. Caddy may still be waiting for the certificate: check that $domain points at this server and that ports 80 and 443 are open from the internet, then see: cd $dir && sudo docker compose logs caddy"
}

report_licence() {
  [ -n "$licence" ] || return 0
  edition=$(docker compose exec -T "$service" curl -sf --max-time 10 http://127.0.0.1:8799/api/edition 2>/dev/null | flatten) || edition=''
  tab=$(printf '\t')
  refusal=''
  while IFS="$tab" read -r key value; do
    case $key in
      edition)
        if [ "$value" = enterprise ]; then
          ok "The licence was accepted."
          return 0
        fi
        ;;
      notice) refusal=$value ;;
    esac
  done <<EOF
$edition
EOF
  [ -n "$refusal" ] || return 0
  case $refusal in
    *"$licence"*) refusal="see why in the server's log (sudo docker compose logs $service)" ;;
  esac
  note "The licence was not accepted: $(printf '%.300s' "$refusal")"
}

connect_server() {
  [ -n "$code" ] || return 0
  say "Connecting this server to Zyn AI..."
  installer=$(mktemp)
  again="Zyn AI is installed and running; nothing needs reinstalling."
  if [ -n "${ZYNAI_CONNECTOR_INSTALLER:-}" ]; then
    cp "$ZYNAI_CONNECTOR_INSTALLER" "$installer" || {
      rm -f "$installer"
      die "$again The connector's installer could not be read: run this again with your code."
    }
  elif ! curl -fsSL --max-time 60 -o "$installer" "${admin_url%/}/install.sh"; then
    rm -f "$installer"
    die "$again The connector's installer could not be downloaded: run this again with your code."
  fi
  if ! grep -q zynai-connector "$installer"; then
    rm -f "$installer"
    die "$again That download is not the connector's installer."
  fi
  outcome=0
  ZYNAI_ADMIN_URL="$admin_url" ZYNAI_INSTALL_DIR="$dir" \
    sh "$installer" "$code" --customer-run ${install_docker:+--install-docker} || outcome=$?
  rm -f "$installer"
  [ "$outcome" = 0 ] || die "Connecting did not finish. $again Run this again with a new code."
}

pair_command() { say "  cd $dir && sudo docker compose exec $service zynai pair --label \"First admin\""; }

first_link() {
  paired=$(docker compose exec -T "$service" zynai pair --label "First admin" 2>/dev/null) || return 1
  link=$(printf '%s\n' "$paired" | grep '^Link' | grep -F "https://$domain/pair#code=" | head -n 1) || return 1
  say "Sign in as the first admin with this one-time link (it works once):"
  printf '%s\n' "$paired" | grep '^Pairing code' | head -n 1 || true
  say "$link"
}

summary() {
  say ''
  say "Zyn AI is running at https://$domain"
  if [ -t 1 ]; then
    first_link || {
      say "Make the first admin's sign-in link with:"
      pair_command
    }
  else
    say "No sign-in link is printed here: this output is not a terminal, and a log would keep a link that signs in as the admin. Make one with:"
    pair_command
  fi
  emails=$(env_get ZYNAI_SIGNIN_EMAILS)
  [ -z "$emails" ] || say "Or open https://$domain/pair and sign in with an emailed code as: $emails"
  if [ -x "$dir/update.sh" ]; then
    say "To update later, with a backup first and a way back: sudo $dir/update.sh"
  else
    say "To update later, run the install command again."
  fi
  say "Settings are in $dir/.env and data in $dir/data."
  say "Running the install command again checks and repairs this server."
}

# ---- the three modes -------------------------------------------------------------------------------------------------

require_root() {
  [ "$(id -u)" = 0 ] || die "Run this as root: put sudo before sh, as in: curl -fsSL $SCRIPT_URL | sudo sh -s --$shown"
}

env_domain() {
  [ -z "$domain" ] || return 0
  domain=$(env_get DOMAIN)
  check_domain
}

run_check() {
  env_domain
  preflight
  [ "$docker_state" != missing ] || missing_docker
  [ "$fails" = 0 ] || die "Fix the $fails line(s) marked FIX, then run this again. Nothing was changed."
  say "This server is ready for Zyn AI. Nothing was changed."
}

# Installs only Docker, and only when asked.
get_docker() {
  consent=$install_docker
  [ "$(setting INSTALL_DOCKER)" != 1 ] || consent=1
  if [ -z "$consent" ] && (: </dev/tty >/dev/tty) 2>/dev/null; then
    printf "Docker is not installed. Install it with Docker's official script (get.docker.com)? [Y/n] " >/dev/tty
    read -r reply </dev/tty || reply=no
    case $reply in '' | [Yy] | [Yy][Ee][Ss]) consent=1 ;; esac
  fi
  [ -n "$consent" ] || die "Docker is needed: install it (curl -fsSL https://get.docker.com | sh), or run this again with --install-docker. Nothing was changed."
  setup=$(mktemp)
  if ! curl -fsSL --max-time 120 -o "$setup" https://get.docker.com; then
    rm -f "$setup"
    die "Docker's install script could not be downloaded."
  fi
  if ! sh "$setup"; then
    rm -f "$setup"
    die "Docker's install script failed."
  fi
  rm -f "$setup"
  if command -v systemctl >/dev/null 2>&1; then systemctl enable --now docker >/dev/null 2>&1 || true; fi
  fails=0
  check_docker
  [ "$docker_state" = ready ] || die "Docker was installed but is not usable yet; see above."
}

run_install() {
  require_root
  env_domain
  [ -n "$domain" ] || die "Give the server's public name: --domain zynai.example.com"
  preflight
  if [ "$docker_state" = missing ] && [ "$fails" != 0 ]; then missing_docker; fi
  [ "$fails" = 0 ] || die "Fix the $fails line(s) marked FIX, then run this again. Nothing was changed."
  [ "$docker_state" != missing ] || get_docker

  say "Installing Zyn AI in $dir..."
  prepare_folders
  before=$(env_get ZYNAI_IMAGE)
  choose_names
  write_layout
  caddy_text | put 644 "$dir/Caddyfile"
  write_env
  cd "$dir"
  say "Downloading Zyn AI..."
  quietly docker compose pull -q || die "The download failed. Run this again."
  choose_sources
  place_updaters
  prepare_sandbox
  create_data
  place_button
  stop_other_projects
  say "Starting Zyn AI..."
  if ! quietly docker compose up -d --remove-orphans; then
    [ -z "$moved" ] || restore_project
    die "Zyn AI did not start. See: cd $dir && sudo docker compose logs --tail 50"
  fi
  wait_healthy
  [ -z "$boxed" ] || self_check
  wait_https
  report_licence
  connect_server
  summary
}

run_uninstall() {
  require_root
  [ -f "$dir/compose.yaml" ] || die "There is no Zyn AI install in $dir. Data, if any, is kept in $dir/data."
  command -v docker >/dev/null 2>&1 || die "Docker is not installed, so nothing runs. Your data is kept in $dir/data."
  cd "$dir"
  say "Stopping Zyn AI..."
  docker compose down --remove-orphans || die "The server could not be stopped."
  project=''
  for other in $(other_projects); do
    docker compose -p "$other" down --remove-orphans || die "The $other project could not be stopped."
  done
  [ ! -f "$dir/update-runner.sh" ] || sh "$dir/update-runner.sh" --remove --dir "$dir" >/dev/null 2>&1 || true
  say "The server is stopped and its containers are removed."
  say "Your data is kept in $dir/data, your settings in $dir/.env and the certificates in $dir/caddy."
  last_domain=$(env_get DOMAIN)
  say "To start it again: curl -fsSL $SCRIPT_URL | sudo sh -s -- --domain ${last_domain:-zynai.example.com} --dir $dir"
  say "This installer never deletes data. To delete everything yourself: sudo rm -rf $dir"
  if [ -f "$dir/box/prepare-host.sh" ] && [ -f "$sysroot/etc/zynai/$SECCOMP" ]; then
    sh "$dir/box/prepare-host.sh" --remove ||
      note "the sandbox's profiles could not be removed: /etc/zynai/$SECCOMP and /etc/apparmor.d/$APPARMOR_PROFILE remain"
  fi
  if command -v docker >/dev/null 2>&1 && has_container --filter name=zynai-connector; then
    say "This server is still connected to Zyn AI. To disconnect it, run the connector's installer with: uninstall"
  fi
}

main() {
  umask 022
  # Whatever goes wrong, this exits 0 or 1.
  trap 'status=$?; [ "$status" = 0 ] || exit 1' EXIT
  export LC_ALL=C
  # What Compose would otherwise take from this shell instead of the install's .env.
  unset ZYNAI_IMAGE COMPOSE_FILE COMPOSE_PROJECT_NAME
  box_file_names
  admin_url=${ZYNAI_ADMIN_URL:-}
  sysroot=$(setting INSTALL_SYSROOT)
  parse_args "$@"
  validate
  case $mode in
    check) run_check ;;
    uninstall) run_uninstall ;;
    *) run_install ;;
  esac
}

main </dev/null "$@" --script-complete
