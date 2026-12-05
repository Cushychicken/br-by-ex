# Example 8 - U-Boot Chainloading and extlinux.conf

* Every earlier lesson relies on the Raspberry Pi firmware loading the Linux
  kernel directly (`kernel=Image` in `config.txt`). That's simple, but the
  firmware has no concept of "boot slot," "rollback," or anything else an
  OTA update system needs to make decisions at boot time.
* This lesson swaps that out for a two-stage boot: the RPi firmware loads
  **U-Boot** instead of Linux (`kernel=u-boot.bin`), and U-Boot then finds
  and boots Linux itself by reading `extlinux.conf` from the boot
  partition. This is the standard "distro boot" mechanism U-Boot uses to
  stay hardware/kernel agnostic.
* There's no A/B partitioning or SWUpdate yet - this lesson is only about
  proving the RPi firmware -> U-Boot -> Linux handoff works. Later lessons
  (`09_swupdate`, `10_ab_updates`) build directly on top of this one.

## What changed

* **Toolchain**: this and all following lessons target **aarch64**
  (`BR2_aarch64`/`cortex_a72`), not the 32-bit ARM toolchain earlier
  lessons use. It's a Bootlin toolchain downloaded automatically by
  Buildroot (`BR2_TOOLCHAIN_EXTERNAL_BOOTLIN`) - no `make sdk` bootstrap
  step required, unlike the external-toolchain-tarball approach in
  `01_basic` onward.
* **U-Boot** (`BR2_TARGET_UBOOT`, `rpi_4` board defconfig, raw binary
  output format) is built and installed as `u-boot.bin`.
* **`board/rpi4/config_4.txt`** now points `kernel=` at `u-boot.bin`
  instead of the Linux kernel image, and adds `dtoverlay=miniuart-bt` to
  move the PL011 UART onto GPIO14/15 (freeing up the mini-UART for
  Bluetooth).
* **`board/rpi4/fix-stdout.dts`**: a devicetree overlay fixing a real gap
  in the stock RPi `.dtb` - `miniuart-bt` moves the console UART to
  `serial1`, but the shipped `.dtb`'s `chosen/stdout-path` still points at
  `serial0`. Without this fix, U-Boot crashes trying to bind the wrong
  UART as its console. `board/rpi4/post-image.sh` compiles it with `dtc`
  and drops it in `rpi-firmware/overlays/`.
* **A U-Boot patch** (`board/rpi4/patches/uboot/0001-*.patch`, applied via
  `BR2_GLOBAL_PATCH_DIR`): bounds an unbounded RX-drain loop in the PL011
  serial driver to a 10ms timeout. Without it, if GPIO14/15 aren't driven
  to a clean idle level at boot (nothing connected, or a noisy peer like a
  PoE HAT's switching regulator), U-Boot hangs *completely silently* -
  no serial, no HDMI, nothing - during `serial_init()`, before console
  output is even possible. This is a real bug that was hit and root-caused
  on real hardware; it's included here so you don't have to rediscover it.
* **`board/rpi4/extlinux.conf`**: tells U-Boot which kernel/dtb to boot and
  what to pass on the kernel command line. Fixed to `root=/dev/mmcblk0p2`
  for now - `10_ab_updates` replaces this with a variable the bootloader
  fills in based on which slot is active.
* **`board/rpi4/post-image.sh` / `genimage.cfg.in`**: this lesson is the
  first to produce a full `sdcard.img` (boot + rootfs partitions via
  `genimage`) rather than loose output files, since U-Boot needs a
  specific boot-partition layout (`u-boot.bin`, dtbs, `extlinux/extlinux.conf`)
  that the stock Buildroot RPi post-image script doesn't know how to
  assemble.

## Building

```
make BR2_EXTERNAL=$PWD/08_extlinux -C buildroot 08_extlinux_defconfig
make BR2_EXTERNAL=$PWD/08_extlinux -C buildroot
```

Flash `buildroot/output/images/sdcard.img` to an SD card and boot. You
should see the RPi firmware hand off to U-Boot, U-Boot read
`extlinux.conf`, and Linux boot normally from there - no visible
difference from a firmware-direct boot except for a brief U-Boot banner
(1 second `TIMEOUT` in `extlinux.conf`).

## A note on testing

This lesson's config is adapted from a Raspberry Pi 4 A/B OTA
proof-of-concept that was built and hardware-validated end-to-end
(including the PL011 hang bug above, which was root-caused on real
hardware with a debug UART). It has not been independently re-verified by
booting *this specific* trimmed-down lesson - if something doesn't work
first try, treat it the same way the original bug above was found: get a
console (serial or HDMI) and look at what U-Boot is actually doing.
