#!/system/bin/sh
# Shared registry and desired-state helpers. Only root-owned module files are read.
read_settings() {
    settings=$(cat "$MODDIR/settings.conf" 2>/dev/null)
    case "$settings" in 00|01|10|11) return 0;; *) settings=00; return 1;; esac
}
yt_enabled() { case "$settings" in 10|11) return 0;; *) return 1;; esac; }
bridge_enabled() { case "$settings" in 01|11) return 0;; *) return 1;; esac; }
lab_active() { [ -d "$MODDIR" ] && [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ]; }
labels() {
    yt_label=OFF; bridge_label=OFF
    if lab_active; then
        yt_enabled && yt_label=ON
        bridge_enabled && bridge_label=ON
    fi
    description="YouTube Graphics: $yt_label | Termux /tmp Bridge: $bridge_label | WebUI / Action"
}
update_description() {
    read_settings || :
    labels
    [ -f "$MODDIR/module.prop" ] || return 1
    current=$(grep '^description=' "$MODDIR/module.prop")
    [ "$current" != "description=$description" ] || return 0
    temp=$(mktemp "$MODDIR/.prop.XXXXXX") || return 1
    if awk -v desc="$description" '/^description=/{print "description=" desc; seen=1; next} {print} END{if(!seen)print "description=" desc}' "$MODDIR/module.prop" > "$temp" && chmod 644 "$temp" && mv -f "$temp" "$MODDIR/module.prop"; then return 0; fi
    rm -f "$temp"; return 1
}
write_settings() {
    case "$1" in 00|01|10|11) ;; *) return 2;; esac
    temp=$(mktemp "$MODDIR/.settings.XXXXXX") || return 1
    if printf '%s\n' "$1" > "$temp" && chmod 600 "$temp" && mv -f "$temp" "$MODDIR/settings.conf"; then return 0; fi
    rm -f "$temp"; return 1
}
