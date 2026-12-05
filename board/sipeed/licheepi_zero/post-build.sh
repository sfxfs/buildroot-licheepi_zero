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

# The USB Ethernet function is expected to get its address from the host
# (e.g. macOS Internet Sharing or NetworkManager "shared" mode).
if ! grep -q '^iface usb0 ' "${TARGET_DIR}/etc/network/interfaces"; then
	printf '\nauto usb0\niface usb0 inet dhcp\n' \
		>> "${TARGET_DIR}/etc/network/interfaces"
fi
