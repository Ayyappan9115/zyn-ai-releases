#!/bin/sh
# Gets a Linux server ready for the bots' sandbox: checks that its kernel can
# make one, then installs the seccomp and AppArmor profiles that Docker starts
# the server's container under. Nothing changes unless every check passes.
#
#   sudo sh prepare-host.sh            install or refresh the profiles
#   sudo sh prepare-host.sh --remove   take them away again
set -eu

say() { printf '%s\n' "$*"; }
fail() { printf '%s\n' "$*" >&2; exit 1; }

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
shipped=${ZYNAI_PROFILES_DIR:-$here/../../connector/profiles}
etc_dir=${ZYNAI_ETC_DIR:-/etc/zynai}
policy_dir=${ZYNAI_APPARMOR_DIR:-/etc/apparmor.d}
sysroot=${ZYNAI_SYSROOT:-}
ours=" ${ZYNAI_OWN_PROJECT:-} "

filter=seccomp-zynai-home.json
profile=zynai-home-narrow

# Who runs under the AppArmor profile: none, own (only projects named as ours),
# others, or unknown when Docker cannot say.
profile_users() {
  command -v docker >/dev/null 2>&1 || { say none; return 0; }
  containers=$(docker ps -aq 2>/dev/null) || { say unknown; return 0; }
  users=none
  for container in $containers; do
    record=$(docker inspect --format '{{.AppArmorProfile}}|{{index .Config.Labels "com.docker.compose.project"}}' "$container" 2>/dev/null) ||
      { say unknown; return 0; }
    [ "${record%%|*}" = "$profile" ] || continue
    owner=${record#*|}
    case $ours in
      *" $owner "*) if [ -n "$owner" ] && [ "$users" != others ]; then users=own; else users=others; fi ;;
      *) users=others ;;
    esac
  done
  say "$users"
}

# A profile in use by someone else is written only where none is installed.
place() {
  if [ "$replace" = no ] && [ -e "$2" ]; then
    cmp -s "$1" "$2" || differs=yes
    return 0
  fi
  cp "$1" "$2" || fail "Could not write $2."
  chmod 0644 "$2"
}

kernel_setting() {
  cat "$sysroot/proc/sys/$1" 2>/dev/null || say 1
}

check_kernel() {
  if [ "$(kernel_setting user/max_user_namespaces)" = 0 ] || [ "$(kernel_setting kernel/unprivileged_userns_clone)" != 1 ]; then
    fail "This kernel does not let a sandbox make user namespaces. Add these lines to /etc/sysctl.d/90-zynai.conf:
  user.max_user_namespaces=63000
  kernel.unprivileged_userns_clone=1
then run sudo sysctl --system and this script again."
  fi
  if [ "$(cat "$sysroot/sys/module/apparmor/parameters/enabled" 2>/dev/null)" != Y ] || ! command -v apparmor_parser >/dev/null 2>&1; then
    fail "The sandbox needs AppArmor. Install the apparmor package, restart the server and run this again."
  fi
}

install_profiles() {
  [ -s "$shipped/$filter" ] && [ -s "$shipped/$profile.apparmor" ] ||
    fail "The sandbox's profiles are missing or empty in $shipped."
  check_kernel

  users=$(profile_users)
  case $users in
    none | own) replace=yes ;;
    *) replace=no ;;
  esac

  mkdir -p "$etc_dir" "$policy_dir"
  chmod 0755 "$etc_dir"
  differs=no
  place "$shipped/$filter" "$etc_dir/$filter"
  place "$shipped/$profile.apparmor" "$policy_dir/$profile"
  if [ "$differs" = yes ]; then
    case $users in
      unknown) reason="Docker could not say which containers use them" ;;
      *) reason="another container runs under them" ;;
    esac
    say "The installed profiles differ from these and were kept: $reason."
  fi

  apparmor_parser -r -W "$policy_dir/$profile" || fail "AppArmor refused the profile in $policy_dir/$profile."
  listed=$sysroot/sys/kernel/security/apparmor/profiles
  if [ -r "$listed" ] && ! grep -q "^$profile " "$listed"; then
    fail "AppArmor did not load the profile; restart the server and run this again."
  fi
  say "This server can run the bots' sandbox."
}

remove_profiles() {
  case $(profile_users) in
    none) ;;
    unknown)
      say "Docker could not say which containers use the sandbox's profiles, so they stay."
      return 0
      ;;
    *)
      say "A container still runs under the sandbox's profiles, so they stay."
      return 0
      ;;
  esac
  if [ -f "$policy_dir/$profile" ] && command -v apparmor_parser >/dev/null 2>&1; then
    apparmor_parser -R "$policy_dir/$profile" >/dev/null 2>&1 || true
  fi
  rm -f "$policy_dir/$profile" "$etc_dir/$filter"
  rmdir "$etc_dir" 2>/dev/null || true
  say "The sandbox's profiles are removed from this server."
}

[ "$(uname -s)" = Linux ] ||
  fail "Run this on the Linux server itself. On macOS and Windows, Docker runs Linux inside a virtual machine that this cannot prepare."
script=prepare-host.sh
[ -f "$0" ] && script=$0
[ "$(id -u)" = 0 ] || fail "This needs root: run it with sudo sh $script"

case "$#:${1:-}" in
  0:) install_profiles ;;
  1:--remove) remove_profiles ;;
  *) fail "unknown option; use no option or --remove" ;;
esac
