# Example 10 - A/B Dual-Copy Updates with Rollback

* Builds on `09_swupdate` - same hawkBit-driven install pipeline, same
  toolchain/boot chain.
* Fixes the one glaring problem `09_swupdate` left open: a bad update had
  no way back. This lesson adds a **second rootfs partition**, has
  SWUpdate install to whichever one *isn't* currently running, and lets
  **U-Boot itself** detect a failed boot and automatically revert - no
  daemon, no watchdog process, just the bootloader's own boot-counter.

## How the rollback actually works

* Two rootfs partitions, `rootfs_a` (`/dev/mmcblk0p2`) and `rootfs_b`
  (`/dev/mmcblk0p3`). `active_slot` (a U-Boot env var, `a` or `b`) says
  which one to boot; `extlinux.conf`'s `root=${root_part}` uses whichever
  device `bootcmd` resolved that to.
* SWUpdate always installs to the **inactive** slot
  (`overlay/etc/swupdate/conf.d/05-ab-select.sh` picks `stable,copy2` or
  `stable,copy3` from `sw-description` based on the currently-active
  slot), then sets `active_slot`/`upgrade_available=1` via the
  `uboot:` block in `sw-description` and reboots.
* U-Boot's own boot-counter (`CONFIG_BOOTCOUNT_ENV`,
  `board/rpi4/uboot-ab-rollback.fragment`) increments `bootcount` on every
  boot **while `upgrade_available=1`**. If `bootcount` exceeds
  `bootlimit` (3) before something clears `upgrade_available`, U-Boot
  itself - via `bootcount_error()` in `include/bootcount.h` - runs
  `altbootcmd` instead of `bootcmd`. `altbootcmd` flips `active_slot`
  back and disarms the counters. This is built into U-Boot; nothing in
  userspace has to detect or trigger it.
* `overlay/etc/init.d/S95ab-health` decides whether the new update works.
  It only runs while `upgrade_available=1`.
  - **Healthy** (here: `eth0` has an address): it sets `ustate=2`,
    `upgrade_available=0` and `bootcount=0` in one write. The update is
    kept, and U-Boot stops counting.
  - **Unhealthy**: it reboots. After 3 failed boots, `altbootcmd` switches
    back and sets `ustate=3` ("failed").
* SWUpdate then starts and tells hawkBit the result from `ustate`:
  `2` is success, `3` is failure. `board/rpi4/post-build.sh` moves
  SWUpdate from `S80` to `S98` so it always starts *after* the health
  check.
* **Why the order matters:** SWUpdate reports `ustate=2` as success the
  moment it starts, then resets `ustate` to `0`. If `ustate` became `2`
  before the health check, hawkBit would hear "success" even for an
  update that fails later. U-Boot would also lose track of the failure,
  since `altbootcmd` only marks `ustate=1` as failed. An earlier version
  of this lesson had exactly that bug.

## What changed from `09_swupdate`

* `board/rpi4/genimage.cfg.in`: `rootfs_a`/`rootfs_b` partitions (256M
  each here - plenty for a lesson; a real deployment would size to its
  actual image).
* `board/rpi4/uboot-ab-rollback.fragment` (new
  `BR2_TARGET_UBOOT_CONFIG_FRAGMENT_FILES`): the bootcount/rollback
  Kconfig fragment, with `CONFIG_BOOTCOMMAND` doing slot->device
  translation and `CONFIG_BOOTCOUNT_ALTBOOTCMD` doing the revert.
* `board/rpi4/post-build.sh`: moves SWUpdate from `S80` to `S98`, after
  the health check. `09_swupdate`'s `S79update-done` is gone: the health
  check decides instead.
* `overlay/etc/swupdate/conf.d/05-ab-select.sh` and
  `overlay/etc/init.d/S95ab-health`: described above.
* `sw-description`: real `copy2`/`copy3` dual-copy template with `uboot:`
  blocks setting `active_slot`/`upgrade_available`.

## Testing the rollback

1. Build and flash. Check that the device boots slot a:
   `fw_printenv active_slot` shows `a` or nothing.
2. Check that rollback is armed:
   `fw_printenv bootlimit altbootcmd` should print both. If either is
   missing, U-Boot will never roll back. This happens when `uboot.env`
   was saved by a U-Boot built without the rollback fragment. Reflash
   the card to get a fresh one.
3. Send a good update through hawkBit, as in `09_swupdate`. The device
   should boot slot b (`active_slot=b`), and hawkBit should show the
   update as finished.
4. Build a bad update: add an empty `overlay/etc/ab-health-fail`, rebuild,
   and package it with `build-swu.sh`. Remove the file again afterward.
5. Send the bad update. The device installs it, then fails the health
   check and reboots three times. On the fourth boot, U-Boot prints
   `Warning: Bootlimit (3) exceeded. Using altbootcmd.` and goes back to
   slot b. hawkBit should show the update as failed.

## A note on testing

This lesson is adapted from a Raspberry Pi 4 project. The rollback design
above hasn't been tested on hardware yet, and this trimmed-down lesson
hasn't been booted yet, so expect to iterate.
