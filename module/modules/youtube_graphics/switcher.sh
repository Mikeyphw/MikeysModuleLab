#!/system/bin/sh
PROP=debug.hwui.renderer
PKG=com.google.android.youtube
TAG=YouTubeGraphics
owned=0
rollback_pending=0
rollback_value=
attempted=0
missing=0
last_running=unobserved
last_pids=

report() { log -t "$TAG" -p "$1" "$2"; }
debug() { [ ! -f "$MODDIR/modules/youtube_graphics/debug" ] || report d "$1"; }
active() { [ -d "$MODDIR" ] && [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ]; }
set_renderer() { setprop "$PROP" "$1" && [ "$(getprop "$PROP")" = "$1" ]; }
restore() {
    [ "$owned" = 1 ] || return 0
    current=$(getprop "$PROP") || return 1
    if [ "$current" != skiagl ]; then
        owned=0
        report w 'Renderer changed externally; leaving it untouched'
        return 0
    fi
    target=skiavk
    [ "$rollback_pending" = 0 ] || target=$rollback_value
    if set_renderer "$target"; then
        owned=0
        rollback_pending=0
        report i "Renderer restored ($target)"
        return 0
    fi
    report e 'Failed to restore Vulkan; will retry while active'
    return 1
}
cleanup() { restore; }
. "$MODDIR/modules/youtube_graphics/process.sh" || return 1
# Report transitions even when verbose debug logging is disabled.
probe() {
    yt_probe
    probe_result=$?
    if [ "$yt_running" != "$last_running" ]; then
        case "$yt_running" in
            yes) report i "YouTube running (PIDs: $yt_pids)";;
            no) report i 'YouTube not running';;
            unknown) report e 'YouTube process state unknown; retaining renderer';;
        esac
    elif [ "$yt_running" = yes ] && [ "$yt_pids" != "$last_pids" ]; then
        debug "YouTube PIDs changed: $yt_pids"
    fi
    last_running=$yt_running; last_pids=$yt_pids
    return "$probe_result"
}
# Prefer top-resumed (single focus) over resumed activities in multi-window.
foreground_user() {
    dump=$(dumpsys -t 3 activity activities 2>/dev/null) || return 1
    printf '%s\n' "$dump" | awk -v pkg="$PKG" '
        /topResumedActivity[[:space:]]*[:=]/ { top_seen=1; if (!top) top=$0 }
        /mResumedActivity[[:space:]]*[:=]/ { if (!fallback) fallback=$0 }
        END {
            line=top_seen ? top : fallback
            n=split(line, a, /[[:space:]]+/)
            for(i=1;i<n;i++) if(a[i] ~ /^u[0-9]+$/ && index(a[i+1], pkg "/")==1) {
                print substr(a[i],2); exit 0
            }
            exit 1
        }'
}
switch_to_gl() {
    user=$1
    previous=$(getprop "$PROP") || return 1
    [ "$previous" != skiagl ] || return 0
    # Avoid relaunching if focus changed since detection.
    [ "$(foreground_user)" = "$user" ] || return 1
    read_settings || return 1
    lab_active && yt_enabled || return 1
    rollback_value=$previous
    rollback_pending=1
    if ! set_renderer skiagl; then
        report e 'Could not set/verify OpenGL'
        if [ "$(getprop "$PROP")" = skiagl ]; then
            set_renderer "$previous" || { owned=1; report e 'Renderer rollback failed'; }
        fi
        return 1
    fi
    owned=1
    if timeout 10 am force-stop --user "$user" "$PKG"; then
        result=$(timeout 20 am start -W --user "$user" -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$PKG" 2>&1)
        rc=$?
        if [ "$rc" = 0 ] && printf '%s\n' "$result" | grep -q '^[[:space:]]*Status: ok[[:space:]]*$' && ! printf '%s\n' "$result" | grep -Eq 'Error:|Exception|Status: timeout'; then
            rollback_pending=0
            report i 'OpenGL configured; YouTube restarted'
            return 0
        fi
        report e "YouTube launch failed: $result"
    else
        report e 'YouTube force-stop failed'
    fi
    restore || report e 'Renderer rollback failed'
    return 1
}
step() {
    if [ "$owned" = 1 ] && [ "$rollback_pending" = 1 ]; then restore; return; fi
    probe
    probe_rc=$?
    case "$probe_rc" in
        2) missing=0; return;;
        1) attempted=0; missing=$((missing + 1)); if [ "$missing" -ge 2 ]; then missing=2; restore; fi; return;;
    esac
    missing=0
    if [ "$owned" = 1 ]; then
        current=$(getprop "$PROP") || return
        if [ "$current" != skiagl ]; then owned=0; attempted=1; report w 'Renderer changed externally; not overriding'; fi
        return
    fi
    [ -n "$yt_main_pids" ] || return 0
    user=$(foreground_user) || { attempted=0; return; }
    [ "$attempted" = 0 ] || return
    attempted=1
    debug "YouTube foreground (user $user)"
    switch_to_gl "$user"
}
