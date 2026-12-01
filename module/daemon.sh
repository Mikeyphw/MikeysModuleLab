#!/system/bin/sh
MODDIR=${0%/*}
PATH=/system/bin:/system/xbin
export PATH
. "$MODDIR/lab.sh" || exit 1
. "$MODDIR/modules/youtube_graphics/switcher.sh" || exit 1
bridge="$MODDIR/modules/tmp_bridge/bridge.sh"
bridge_state="$MODDIR/modules/tmp_bridge/bind.state"
# Same boot supervisor lock; no simultaneous renderer writers.
exec 7<> "$MODDIR/.daemon.lock" || exit 1
if command -v flock >/dev/null 2>&1; then
    flock -n 0 <&7 || exit 0
elif [ -x /data/adb/magisk/busybox ]; then
    /data/adb/magisk/busybox flock -n 0 <&7 || exit 0
else
    echo 'flock unavailable; service not started.' >&2; exit 1
fi
bridge_tick=0
bridge_previous=0
yt_previous=0
# No concurrent bridge operations; the original bridge also guards direct calls.
bridge_run() { /system/bin/sh "$bridge" "$1"; }
shutdown() {
    restore || report e 'Renderer cleanup failed; reboot to restore default.'
    if [ -f "$bridge_state" ]; then bridge_run undo || report e 'Bridge cleanup failed; reboot to restore mount.'; fi
    update_description || :
}
trap 'shutdown' EXIT
trap 'exit 0' HUP INT TERM
# Do not restart YouTube or change mounts during early boot.
while lab_active && [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 3; done
while lab_active; do
    read_settings || :
    update_description || :
    if yt_enabled; then
        if [ "$yt_previous" = 0 ]; then attempted=0; missing=0; last_running=unobserved; last_pids=; fi
        step
        yt_previous=1
    else
        restore
        yt_previous=0
    fi
    if bridge_enabled; then
        if [ "$bridge_previous" = 0 ] || [ "$bridge_tick" -le 0 ]; then
            bridge_run apply
            bridge_tick=$(awk -F= '$1=="CHECK_INTERVAL" && $2 ~ /^[0-9]+$/ {v=$2} END {if(v>=15 && v<=86400)print v;else print 60}' "$MODDIR/modules/tmp_bridge/config.conf")
            case "$bridge_tick" in ''|*[!0-9]*) bridge_tick=60;; esac
        fi
        bridge_previous=1
        bridge_tick=$((bridge_tick - 2))
    else
        if [ "$bridge_previous" = 1 ]; then bridge_tick=0; fi
        if [ -f "$bridge_state" ] && { [ "$bridge_previous" = 1 ] || [ "$bridge_tick" -le 0 ]; }; then
            bridge_run undo
            bridge_tick=10
        fi
        bridge_previous=0
        bridge_tick=$((bridge_tick - 2))
    fi
    sleep 2
done
