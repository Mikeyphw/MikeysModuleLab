#!/system/bin/sh
# Termux /tmp Bridge. POSIX sh; relies only on Magisk BusyBox + Android utilities.
MODDIR=${0%/*}
[ "$MODDIR" = "$0" ] && MODDIR=.
# Always use Magisk's known BusyBox utilities, even when launched from a
# Termux shell with a different PATH or incompatible stat/mount applets.
if [ -x /data/adb/magisk/busybox ] && [ "${TERMUX_TMP_BRIDGE_ASH:-0}" != 1 ]; then
  export TERMUX_TMP_BRIDGE_ASH=1 ASH_STANDALONE=1
  exec /data/adb/magisk/busybox sh "$0" "$@"
fi
PATH=/system/bin:/system/xbin
export PATH
SRC=/data/data/com.termux/files/usr/tmp
APPDIR=/data/data/com.termux/files
DST=/tmp
STATE="$MODDIR/bind.state"
LAST="$MODDIR/last.status"
LOG="$MODDIR/bridge.log"
ALLOW_NONEMPTY=0
ALLOW_EMPTY_EXISTING_MOUNT=1
CHECK_INTERVAL=60
[ ! -f "$MODDIR/config.conf" ] || . "$MODDIR/config.conf"
case "$ALLOW_NONEMPTY" in 0|1) ;; *) ALLOW_NONEMPTY=0 ;; esac
case "$ALLOW_EMPTY_EXISTING_MOUNT" in 0|1) ;; *) ALLOW_EMPTY_EXISTING_MOUNT=1 ;; esac
case "$CHECK_INTERVAL" in ''|*[!0-9]*) CHECK_INTERVAL=60 ;; *) [ "$CHECK_INTERVAL" -ge 15 ] 2>/dev/null || CHECK_INTERVAL=60 ;; esac

now() { date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo unknown; }
log() {
  # Keep logs bounded without external log rotation dependencies.
  if [ -f "$LOG" ]; then
    size=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')
    [ "${size:-0}" -lt 65536 ] 2>/dev/null || mv -f "$LOG" "$LOG.old" 2>/dev/null
  fi
  printf '%s  %s\n' "$(now)" "$*" >> "$LOG"
}
notice() {
  previous=$(cat "$LAST" 2>/dev/null)
  if [ "$previous" != "$*" ]; then
    log "$*"
    printf '%s\n' "$*" > "$LAST"
  fi
}
identity() { stat -c '%d:%i' "$1" 2>/dev/null; }
boot_id() { cat /proc/sys/kernel/random/boot_id 2>/dev/null; }
# If /tmp itself is already a mountpoint (common on Android), that alone
# must not be a reason to fail. Read the topmost mount ID for ownership checks.
mount_id_at_tmp() {
  ( exec 9< "$DST" || exit 1
    # Explicit stdin duplication also keeps the directory descriptor visible
    # to the external awk process on Android mksh.
    mid=$(awk '$1 == "mnt_id:" {print $2}' /proc/self/fdinfo/0 <&9 2>/dev/null)
    [ -n "$mid" ] || exit 1
    awk -v id="$mid" '$1 == id && $5 == "/tmp" {print $1}' /proc/self/mountinfo
  )
}
mounted_at_tmp() {
  [ -n "$(mount_id_at_tmp)" ]
}
has_nested_mounts() {
  awk '$5 ~ /^\/tmp\// {found=1} END {exit !found}' /proc/self/mountinfo 2>/dev/null
}
empty_tmp() {
  for p in "$DST"/* "$DST"/.[!.]* "$DST"/..?*; do
    if [ -e "$p" ] || [ -L "$p" ]; then return 1; fi
  done
  return 0
}
read_own_state() {
  STATE_BOOT= STATE_ID= STATE_MOUNT_ID=
  [ -f "$STATE" ] || return 1
  read -r STATE_BOOT STATE_ID STATE_MOUNT_ID < "$STATE" || return 1
  [ -n "$STATE_BOOT" ] && [ "$STATE_BOOT" = "$(boot_id)" ] && [ -n "$STATE_ID" ] && [ -n "$STATE_MOUNT_ID" ]
}
validate_source() {
  [ -d "$APPDIR" ] && [ -d "$SRC" ] && [ ! -L "$SRC" ] || return 1
  appuid=$(stat -c %u "$APPDIR" 2>/dev/null) || return 1
  srcuid=$(stat -c %u "$SRC" 2>/dev/null) || return 1
  case "$srcuid" in ''|*[!0-9]*) return 1 ;; esac
  [ "$srcuid" -ge 10000 ] && [ "$appuid" = "$srcuid" ] || return 1
  mode=$(stat -c %a "$SRC" 2>/dev/null) || return 1
  # Refuse to expose a group/world-writable app temporary directory globally.
  [ "$mode" = 700 ] || return 1
  return 0
}
record_mount() {
  id=$(identity "$DST") || return 1
  [ -n "$id" ] || return 1
  mount_id=$(mount_id_at_tmp)
  [ -n "$mount_id" ] || return 1
  boot=$(boot_id) || return 1
  [ -n "$boot" ] || return 1
  tmp=$(mktemp "$MODDIR/.bind.XXXXXX") || return 1
  if printf '%s %s %s\n' "$boot" "$id" "$mount_id" > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$STATE"; then return 0; fi
  rm -f "$tmp"; return 1
}
acquire_lock() {
  exec 6<> "$MODDIR/.bridge.flock" || return 1
  if [ -x /system/bin/flock ]; then /system/bin/flock -n 0 <&6
  elif [ -x /data/adb/magisk/busybox ]; then /data/adb/magisk/busybox flock -n 0 <&6
  else flock -n 0 <&6; fi
}

apply() {
  [ -d "$DST" ] && [ ! -L "$DST" ] || { notice 'SKIP: /tmp is missing or symlinked'; return 1; }
  if ! validate_source; then
    notice 'WAIT: Termux tmp missing, not private mode 700, or app UID invalid (possibly locked/uninstalled)'
    return 1
  fi
  [ -r /proc/self/mountinfo ] && [ -n "$(boot_id)" ] || { notice 'SKIP: cannot inspect mount ownership'; return 1; }
  srcid=$(identity "$SRC")
  dstid=$(identity "$DST")
  [ -n "$srcid" ] && [ -n "$dstid" ] || { notice 'SKIP: cannot stat /tmp or Termux TMPDIR'; return 1; }
  if mounted_at_tmp; then
    current_mid=$(mount_id_at_tmp)
    if read_own_state && [ "$dstid" = "$STATE_ID" ] && [ "$current_mid" = "$STATE_MOUNT_ID" ]; then
      if [ "$dstid" = "$srcid" ]; then
        notice "ACTIVE: /tmp maps to Termux TMPDIR (uid=$srcuid; mount=$current_mid)"
        return 0
      fi
      # Our old source may have been replaced. Undo only our exact mount ID.
      if has_nested_mounts || ! umount "$DST"; then
        notice 'SKIP: failed to remove stale bridge mount'
        return 1
      fi
      rm -f "$STATE"
      log 'RESTORE: removed stale bridge mount before rebind'
      dstid=$(identity "$DST")
    else
      # Fix v1.0: Android commonly has a pre-existing /tmp tmpfs mount.
      # A mountpoint is not by itself evidence that another module owns it.
      if [ "$dstid" = "$srcid" ]; then
        notice 'SKIP: /tmp already maps to source but mount belongs to another owner'
        return 1
      fi
      if [ "$ALLOW_EMPTY_EXISTING_MOUNT" != 1 ]; then
        notice 'SKIP: pre-existing /tmp mount; opt-in disabled by config'
        return 1
      fi
      notice "CHECK: existing /tmp mount ID=$current_mid; verifying safe overlay"
    fi
  fi
  # Do not cover submounts, regardless of nonempty override.
  if has_nested_mounts; then
    notice 'SKIP: nested mount(s) under /tmp; refusing to hide them'
    return 1
  fi
  if [ "$ALLOW_NONEMPTY" != 1 ] && ! empty_tmp; then
    notice 'SKIP: /tmp has files; refusing to hide them (see config.conf)'
    return 1
  fi
  before_mid=$(mount_id_at_tmp)
  if ! mount --bind "$SRC" "$DST"; then
    notice 'ERROR: bind mount failed (kernel/SELinux/mount namespace)'
    return 1
  fi
  after_mid=$(mount_id_at_tmp)
  if ! mounted_at_tmp || [ "$(identity "$DST")" != "$srcid" ] || [ "$before_mid" = "$after_mid" ]; then
    # A mismatching top mount is not proven ours; do not unmount it.
    notice 'ERROR: mount verification failed; refusing unproven unmount'
    return 1
  fi
  if ! record_mount; then
    if [ -n "$after_mid" ] && [ "$(mount_id_at_tmp)" = "$after_mid" ] && [ "$(identity "$DST")" = "$srcid" ]; then umount "$DST" 2>/dev/null; fi
    notice 'ERROR: could not save ownership state; attempted guarded rollback'
    return 1
  fi
  context=$(/system/bin/ls -Zd "$DST" 2>/dev/null)
  log "MOUNTED: $SRC -> $DST; uid=$srcuid, mode=700; $context"
  notice 'ACTIVE: bind mount installed (confirm non-root touch from Termux)'
  return 0
}
undo() {
  if ! read_own_state; then
    printf '%s\n' 'No recorded bridge mount in the current boot; nothing changed.'
    return 0
  fi
  if ! mounted_at_tmp || [ "$(identity "$DST")" != "$STATE_ID" ] || [ "$(mount_id_at_tmp)" != "$STATE_MOUNT_ID" ]; then
    printf '%s\n' 'Current /tmp does not match this module mount; refusing to unmount.'
    return 1
  fi
  if has_nested_mounts; then echo 'Nested mounts present; refusing unmount.'; return 1; fi
  if umount "$DST"; then
    rm -f "$STATE"
    notice 'RESTORED: original Android /tmp mountpoint is visible again'
    printf '%s\n' 'Restored /tmp.'
  else
    printf '%s\n' 'Failed to unmount /tmp (it may be busy).'
    return 1
  fi
}
status() {
  printf 'Source: %s\nTarget: %s\n' "$SRC" "$DST"
  printf 'Source identity: %s\nTarget identity: %s\n' "$(identity "$SRC")" "$(identity "$DST")"
  printf 'Source context: %s\n' "$(/system/bin/ls -Zd "$SRC" 2>/dev/null)"
  printf 'Target context: %s\n' "$(/system/bin/ls -Zd "$DST" 2>/dev/null)"
  if mounted_at_tmp; then echo "Mountpoint: /tmp mount ID=$(mount_id_at_tmp)"; else echo 'Mountpoint: /tmp is not a separate mountpoint'; fi
  printf 'Source mode: %s\n' "$(stat -c %a "$SRC" 2>/dev/null)"
  if empty_tmp; then echo 'Original /tmp content: empty in this namespace'; else echo 'Original /tmp content: not empty in this namespace'; fi
  if has_nested_mounts; then echo 'Nested mounts: present'; else echo 'Nested mounts: none'; fi
  if read_own_state && mounted_at_tmp && [ "$(identity "$DST")" = "$STATE_ID" ] && [ "$(mount_id_at_tmp)" = "$STATE_MOUNT_ID" ]; then
    if [ "$(identity "$SRC")" = "$STATE_ID" ]; then
      echo 'Bridge: ACTIVE (global namespace)'
    else
      echo 'Bridge: STALE (source changed)'
    fi
  else
    echo 'Bridge: INACTIVE / NOT OWNED BY THIS MODULE'
  fi
  printf 'Last event: %s\nLog: %s\n' "$(cat "$LAST" 2>/dev/null)" "$LOG"
}

# Magisk may run scripts in an isolated mount namespace. Never claim global
# success when the change is only visible in this script's own namespace.
# Enter init's mount namespace, or refuse to touch /tmp.
cmd=${1:-status}
this_ns=$(readlink /proc/self/ns/mnt 2>/dev/null)
init_ns=$(readlink /proc/1/ns/mnt 2>/dev/null)
if [ -z "$this_ns" ] || [ -z "$init_ns" ]; then
  echo 'ERROR: cannot determine mount namespace' >&2
  exit 2
fi
if [ "$this_ns" != "$init_ns" ]; then
  [ "${LAB_NS_ENTERED:-0}" = 0 ] || { echo "ERROR: namespace entry failed" >&2; exit 2; }
  export LAB_NS_ENTERED=1
  if [ -x /data/adb/magisk/busybox ]; then
    exec /data/adb/magisk/busybox nsenter -t 1 -m -- \
      /data/adb/magisk/busybox sh "$MODDIR/bridge.sh" "$cmd"
  elif command -v nsenter >/dev/null 2>&1; then
    exec nsenter -t 1 -m -- /system/bin/sh "$MODDIR/bridge.sh" "$cmd"
  else
    echo 'ERROR: nsenter is unavailable; refusing a non-global mount' >&2
    exit 2
  fi
fi
case "$cmd" in
  apply)
    acquire_lock || { echo 'Busy: another operation is active'; exit 1; }
    apply
    ;;
  undo)
    acquire_lock || { echo 'Busy: another operation is active'; exit 1; }
    undo
    ;;
  status) status ;;
  *) echo 'Usage: bridge.sh {apply|status|undo}' >&2; exit 2 ;;
esac
