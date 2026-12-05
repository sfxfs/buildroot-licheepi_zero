#!/bin/sh
#
# Add a getty on the USB gadget serial port, so the board can be used as a
# USB CDC ACM serial console without an external UART adapter.
#
set -e

if ! grep -q '^ttyGS0::' "${TARGET_DIR}/etc/inittab"; then
	echo 'ttyGS0::respawn:/sbin/getty -L ttyGS0 115200 vt100 # USB_GADGET_SERIAL' \
		>> "${TARGET_DIR}/etc/inittab"
fi
