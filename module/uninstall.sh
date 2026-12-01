#!/system/bin/sh
MODDIR=${0%/*}
# The daemon observes remove/disable and performs cleanup. Removal on a new boot
# must never unmount a foreign mount. Bridge verifies current boot and mount ID.
/system/bin/sh "$MODDIR/modules/tmp_bridge/bridge.sh" undo
