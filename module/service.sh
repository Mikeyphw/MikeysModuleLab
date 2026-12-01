#!/system/bin/sh
MODDIR=${0%/*}
PATH=/system/bin:/system/xbin
export PATH
# Magisk runs service.sh using its standalone shell; explicitly use Android
# tools for renderer detection and a guarded separate namespace for bridge.
exec /system/bin/sh "$MODDIR/daemon.sh"
