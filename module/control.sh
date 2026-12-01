#!/system/bin/sh
MODDIR=${0%/*}
PATH=/system/bin:/system/xbin
export PATH
. "$MODDIR/lab.sh" || exit 1
. "$MODDIR/modules/youtube_graphics/process.sh" || exit 1
[ "$(id -u)" = 0 ] || { echo 'Root required.' >&2; exit 1; }
usage() { echo 'Usage: control.sh status | cycle | {youtube|bridge} {on|off|toggle} | all {on|off} | debug {on|off} | menu'; }
show() {
    read_settings || echo 'Invalid settings; both features fail closed.'
    labels
    printf '%s\n' "$description"
    echo 'ON/OFF is configured state, not a runtime success claim.'
    if ! lab_active; then echo 'Parent module disabled or pending removal.'; fi
    if [ -f "$MODDIR/modules/tmp_bridge/last.status" ]; then
        printf 'Bridge last event: '; cat "$MODDIR/modules/tmp_bridge/last.status"
    fi
    printf 'Configured renderer: '; getprop debug.hwui.renderer
    yt_probe || :
    printf 'YouTube running: %s (PIDs: %s)\n' "$yt_running" "${yt_pids:-none}"
}
if [ "${1:-status}" = menu ]; then
    while :; do
        show
        printf '\n1 Toggle YouTube Graphics\n2 Toggle Termux /tmp Bridge\n3 Enable both\n4 Disable both\n0 Exit\nChoice: '
        read -r choice || exit 0
        case "$choice" in
            1) sh "$0" youtube toggle;; 2) sh "$0" bridge toggle;;
            3) sh "$0" all on;; 4) sh "$0" all off;; 0) exit 0;; *) echo 'Invalid choice';;
        esac
    done
fi
case "${1:-status}" in
    status) update_description; show; exit 0;;
    ui-status)
        valid=1; read_settings || valid=0
        parent=0; lab_active && parent=1
        debug=0; [ ! -f "$MODDIR/modules/youtube_graphics/debug" ] || debug=1
        renderer=$(getprop debug.hwui.renderer) || renderer=unknown
        case "$renderer" in skiagl|skiavk) ;; '') renderer=unset;; *) renderer=other;; esac
        yt_probe || :
        running=$yt_running
        boot=$(getprop sys.boot_completed); [ "$boot" = 1 ] || boot=0
        version=$(awk -F= '$1=="version" {n++; v=$2} END{if(n==1 && v ~ /^[0-9]+\.[0-9]+\.[0-9]+([.-][A-Za-z0-9]+)*$/) print v; else print "unknown"}' "$MODDIR/module.prop") || version=unknown
        printf 'settings=%s\nvalid=%s\nparent=%s\ndebug=%s\nrenderer=%s\nrunning=%s\npids=%s\nprocesscount=%s\nboot=%s\nversion=%s\n' "$settings" "$valid" "$parent" "$debug" "$renderer" "$running" "${yt_pids:-none}" "$yt_count" "$boot" "$version"
        exit 0;;
    ui-bridge)
        [ "$#" = 1 ] || exit 2
        exec /system/bin/sh "$MODDIR/modules/tmp_bridge/bridge.sh" status;;
    ui-logs)
        [ "$#" = 2 ] || exit 2
        case "$2" in
            youtube) exec logcat -d -t 100 -s YouTubeGraphics;;
            bridge) if [ -f "$MODDIR/modules/tmp_bridge/bridge.log" ]; then exec tail -n 80 "$MODDIR/modules/tmp_bridge/bridge.log"; else echo 'No bridge log yet.'; exit 0; fi;;
            *) exit 2;;
        esac;;
esac
# Kernel releases flock automatically if the command dies. No stale lock directory.
if ! command -v flock >/dev/null 2>&1; then
    if [ -x /data/adb/magisk/busybox ] && [ "${LAB_CONTROL_BB:-0}" != 1 ]; then
        export LAB_CONTROL_BB=1 ASH_STANDALONE=1
        exec /data/adb/magisk/busybox sh "$0" "$@"
    fi
    echo 'flock unavailable; cannot safely update toggles.' >&2; exit 1
fi
exec 8<> "$MODDIR/.control.lock" || exit 1
# Android mksh can mark persistent descriptors close-on-exec. Pass the
# same open file description through stdin, which survives exec.
flock -x 0 <&8 || exit 1
if [ "${1:-}" = debug ]; then
    [ "$#" = 2 ] || exit 2
    case "$2" in
        on) touch "$MODDIR/modules/youtube_graphics/debug";;
        off) rm -f "$MODDIR/modules/youtube_graphics/debug";;
        *) exit 2;;
    esac
    exit $?
fi
read_settings || :
a=${settings%?}; b=${settings#?}
case "${1:-}" in
    cycle) case "$settings" in 11) next=01;; 01) next=00;; 00) next=10;; 10) next=11;; esac;;
    youtube|bridge|all)
        case "${2:-}" in on) v=1;; off) v=0;; toggle) v=toggle;; *) usage; exit 2;; esac
        case "$1" in
            youtube) [ "$v" != toggle ] || v=$((1-a)); next=$v$b;;
            bridge) [ "$v" != toggle ] || v=$((1-b)); next=$a$v;;
            all) [ "$v" != toggle ] || { usage; exit 2; }; next=$v$v;;
        esac;;
    *) usage; exit 2;;
esac
write_settings "$next" || exit 1
update_description || { echo 'Settings saved; description refresh failed.' >&2; exit 1; }
show
echo 'The running service will reconcile the change. Refresh the manager card if needed.'
