# Example 9 - SWUpdate + hawkBit (single-copy)

* Builds on `08_extlinux` - same U-Boot/extlinux boot chain, same aarch64
  toolchain.
* Adds **SWUpdate**, configured as a **Suricatta** client talking to
  **hawkBit**: a human operator creates a deployment in hawkBit's UI, the
  device polls hawkBit, downloads the artifact, and installs it.
* This lesson deliberately has **no A/B partitioning and no rollback** -
  the update is written straight over the running rootfs partition
  (`/dev/mmcblk0p2`), then the device reboots. If the new image doesn't
  boot, there's no way back. That's the point: it sets up why
  `10_ab_updates` exists. Don't run this against anything you can't
  re-flash by hand.

## What changed from `08_extlinux`

* `BR2_PACKAGE_SWUPDATE=y`, plus the dependencies Buildroot's swupdate
  package doesn't auto-select for you (libcurl for downloads, OpenSSL for
  hash verification, libconfig for the `.cfg` parser - see the comment in
  `configs/09_swupdate_defconfig`).
* **`board/rpi4/swupdate.config`**: swupdate's own internal build config
  (`BR2_PACKAGE_SWUPDATE_CONFIG`). Two fixes baked in from the start that
  are easy to get wrong: `CONFIG_HASH_VERIFY` has to be set *in addition
  to* `CONFIG_SSL_IMPL_OPENSSL` (missing it fails every install with
  "Cannot initialize sha1 checksum context"), and the real Kconfig symbol
  is `CONFIG_UPDATE_STATE_CHOICE_BOOTLOADER`, not the more guessable
  `CONFIG_SURICATTA_STATE_CHOICE_BOOTLOADER`.
* **`overlay/etc/swupdate/swupdate.cfg`**: the runtime config - hawkBit
  URL, tenant, target token, etc. Edit the `url` and `targettoken` fields
  before building (see below).
* **`overlay/etc/swupdate/conf.d/*.sh`**: three small wrapper scripts that
  patch `SWUPDATE_ARGS`/`SWUPDATE_SURICATTA_ARGS` before the `S80swupdate`
  init script launches the daemon. Each one exists because of a real gap
  in swupdate's default init script - read the comment in each file, they're
  the actually-reusable lessons here:
  - `01-config-file.sh`: swupdate's compiled-in default config path is
    `/etc/swupdate.cfg`; ours lives at `/etc/swupdate/swupdate.cfg` and
    nothing loads it without an explicit `-f`.
  - `02-loglevel.sh`: the default `-v` verbosity causes swupdate's own
    HTTP feedback logging to recursively balloon in size until hawkBit
    rate-limits it (429).
  - `06-suricatta-enable.sh`: nothing sets `SWUPDATE_SURICATTA_ARGS` by
    default, so the `-u` flag (which starts the Suricatta subprocess at
    all) never gets passed - the daemon runs but never actually polls
    hawkBit.
* **`sw-description`** / **`build-swu.sh`**: template and packaging script
  for building `.swu` artifacts. `sw-description` has one `images:` entry,
  no `uboot:` block - single-copy, no bootloader environment changes.
* **U-Boot settings file** (`/boot/uboot.env`): SWUpdate saves its
  update state there (`ustate`), so that after the reboot it can tell
  hawkBit how the update went. Without it, SWUpdate writes the update and
  then reports it as failed. The pieces:
  - `BR2_TARGET_UBOOT_INITIAL_ENV=y` installs U-Boot's default settings
    as `/etc/u-boot-initial-env`, and `board/rpi4/post-image.sh` turns
    them into a starting `uboot.env` with `mkenvimage` (from
    `BR2_PACKAGE_HOST_UBOOT_TOOLS`). U-Boot only creates the file the
    first time it saves its settings, which may never happen.
  - `overlay/etc/fstab` mounts the boot partition at `/boot`, and
    `overlay/etc/fw_env.config` tells SWUpdate (and `fw_printenv`/
    `fw_setenv`) where the file is.
* **`overlay/etc/init.d/S79update-done`**: after an update, SWUpdate
  leaves `ustate=1` ("installed, not yet tested"), which hawkBit never
  counts as finished. This lesson has no health check, so this script
  treats a successful boot as success and sets `ustate=2` before SWUpdate
  starts. `10_ab_updates` replaces it with a real health check.
* **`docker-compose.yml`**: a local hawkBit instance (postgres, rabbitmq,
  hawkbit-ddi, hawkbit-mgmt, hawkbit-ui), pinned to the same image
  versions as a real deployment. No reverse proxy, no secrets file -
  everything's on localhost with default credentials, meant to be
  throwaway.

## Running it

1. `docker compose up -d` - wait a minute for hawkBit to come up, then
   open the UI at `http://localhost:8084` (admin/admin) and create:
   - A **Target** (device) - note its generated security token.
   - A **Software Module** + **Distribution Set** wrapping the `.swu`
     you'll build below.
2. Edit `overlay/etc/swupdate/swupdate.cfg`: set `url` to
   `http://<this-machine's-LAN-IP>:8081` (the device can't resolve
   `localhost` - that's the device's own loopback) and `targettoken` to
   the token from step 1.
3. Build:
   ```
   make BR2_EXTERNAL=$PWD/09_swupdate -C buildroot 09_swupdate_defconfig
   make BR2_EXTERNAL=$PWD/09_swupdate -C buildroot
   ```
4. Flash `buildroot/output/images/sdcard.img` and boot the device.
5. Build an updated `.swu` from a new `rootfs.ext4` (e.g. after changing
   something in `overlay/` and rebuilding):
   ```
   ./build-swu.sh buildroot/output/images/rootfs.ext4 hello.swu 1.0.1
   ```
6. Upload `hello.swu` to the Software Module in hawkBit, assign it to the
   Distribution Set, and trigger a deployment against your Target. Within
   `polldelay` seconds (20s, per `swupdate.cfg`) the device should pick it
   up, install it, and reboot.

If artifact upload fails with a 500, check that hawkbit-mgmt's container
can actually write to its `artifactrepo` volume - a real deployment of
this same server stack hit a UID/GID mismatch between the container and a
pre-created host directory. A plain Docker named volume (as used here)
shouldn't have this problem, but it's worth knowing about if it comes up.

## A note on testing

Adapted from a hardware-validated RPi4 OTA proof-of-concept, but not
independently re-verified by booting this specific trimmed-down lesson or
this specific docker-compose file. Expect to iterate.
