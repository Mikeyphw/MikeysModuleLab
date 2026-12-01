# Sourced by the root manager's installer.
for old in youtube_graphics termux_tmp_bridge; do
    if [ -d "/data/adb/modules/$old" ] && [ ! -e "/data/adb/modules/$old/disable" ] && [ ! -e "/data/adb/modules/$old/remove" ]; then
        abort "Disable standalone $old before installing MikeysModuleLab. Reboot after installation."
    fi
done
# Preserve independent choices and bridge configuration on upgrades; no live mount state is copied.
oldroot=/data/adb/modules/mikeysmodulelab
if [ "$MODPATH" != "$oldroot" ] && [ -f "$oldroot/settings.conf" ]; then
    oldsettings=$(cat "$oldroot/settings.conf")
    case "$oldsettings" in 00|01|10|11) printf '%s\n' "$oldsettings" > "$MODPATH/settings.conf" || abort 'Could not preserve settings';; esac
    if [ -f "$oldroot/modules/tmp_bridge/config.conf" ]; then
        cp "$oldroot/modules/tmp_bridge/config.conf" "$MODPATH/modules/tmp_bridge/config.conf" || abort 'Could not preserve bridge config'
    fi
    if [ -f "$oldroot/modules/youtube_graphics/debug" ]; then touch "$MODPATH/modules/youtube_graphics/debug"; fi
fi
for entry in "$MODPATH"/*; do
    [ "${entry##*/}" != webroot ] || continue
    if [ -d "$entry" ]; then set_perm_recursive "$entry" 0 0 0755 0644; else set_perm "$entry" 0 0 0644; fi
done
for script in "$MODPATH"/*.sh "$MODPATH"/modules/*/*.sh; do set_perm "$script" 0 0 0755; done
set_perm "$MODPATH/settings.conf" 0 0 0600
set_perm "$MODPATH/modules/tmp_bridge/config.conf" 0 0 0600
MODDIR=$MODPATH
. "$MODPATH/lab.sh" || abort 'Could not load registry'
update_description || abort 'Could not initialize description'
ui_print "$description"
ui_print 'Reboot before using the combined module.'
