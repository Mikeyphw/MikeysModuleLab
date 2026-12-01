MikeysModuleLab 1.2.0 — Magisk mini-module collection

Install from Magisk Modules > Install from storage. Disable the old standalone
YouTube Graphics Switcher (youtube_graphics) and Termux /tmp Bridge
(termux_tmp_bridge) and the old Tasker profile first. The installer refuses
if either old module remains enabled. Reboot after installing. Do not run
standalone bridge commands against the same mount while this module is active.

Both features initially ON. Magisk Action cycles 11 -> 01 -> 00 -> 10 -> 11
(YouTube, Bridge). Refresh the manager card if it caches the description.
The description reports configured toggles, not whether a mount is successful.

Termux menu (root):
  su -c 'sh /data/adb/modules/mikeysmodulelab/control.sh menu'
Commands: status, youtube on/off/toggle, bridge on/off/toggle, all on/off.
Changes are reconciled by the boot service, usually within two seconds;
a restart in progress may take longer. Parent module enable requires reboot
if its service is no longer running. Upgrade preserves settings and config.

YouTube: process and foreground checks, switch HWUI to skiagl and restart
once, keep while running, restore skiavk on exit/off if owned. Does not
change externally configured skiagl. Restart failure rolls back. The HWUI
property is global, not a per-app GPU setting. Debug:
  su -c 'touch /data/adb/modules/mikeysmodulelab/modules/youtube_graphics/debug'
  su -c 'logcat -s YouTubeGraphics'

Bridge: guarded bind of /data/data/com.termux/files/usr/tmp onto /tmp.
Original private UID/mode, empty mount, nested-mount, namespace and ownership
checks retained. SELinux stays enforced. A private source directory is not
made globally writable. If a foreign mount is detected, do not unmount it.
Status:
  su -c 'sh /data/adb/modules/mikeysmodulelab/modules/tmp_bridge/bridge.sh status'
Config: modules/tmp_bridge/config.conf; preserve safe defaults. Logs at
modules/tmp_bridge/bridge.log. Test actual non-root Termux access:
  touch /tmp/modulelab-test && ls -l "$TMPDIR/modulelab-test" && rm /tmp/modulelab-test
If busy/foreign mounts prevent cleanup, reboot with the bridge disabled.
Disable both or the parent and reboot for emergency recovery.

No old runtime logs, lock files, or mount receipts are included in the ZIP.
No system partition changes. Device execution, mount propagation and manager
UI refresh depend on Android/root manager; tested locally only.

WebUI: open MikeysModuleLab from a compatible KernelSU-style WebUI host
(e.g. KernelSU or a Magisk-compatible WebUI host such as MMRL). Grant shell
permission only if prompted by the host. Plain Magisk has no built-in WebUI.
The WebUI uses the existing controller, not a second settings file. Toggle
changes persist; refresh shows actual configured renderer and process state.
Bridge inspection is read-only and reports its namespace/ownership checks.
Log views are bounded, local and never uploaded. No network access is used.
Manager Action and the terminal menu remain available.

YouTube tracking: shared Toybox ps detector matches the exact package and
package:subprocess names, excludes dead/zombie processes, displays PIDs/count
in WebUI and logs running/stopped/unknown transitions. A failed scan breaks
the consecutive-absence streak. Two successful absent samples restore Vulkan
if owned. Cached or sleeping processes count as running, not video playback.
WebUI refreshes every two seconds while visible and retries failed refreshes.
