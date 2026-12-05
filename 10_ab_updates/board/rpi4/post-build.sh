#!/bin/sh
# SWUpdate reports an update's result to hawkBit as soon as it starts, so it
# must start after S95ab-health has judged the update. Buildroot installs it
# as S80swupdate; move it to S98.
set -e
if [ -e "$TARGET_DIR/etc/init.d/S80swupdate" ]; then
	mv "$TARGET_DIR/etc/init.d/S80swupdate" "$TARGET_DIR/etc/init.d/S98swupdate"
fi
