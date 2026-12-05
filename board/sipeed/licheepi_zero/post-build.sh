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

# Static address for the USB NCM interface; dnsmasq serves DHCP to the host.
if ! grep -q '^iface usb0 ' "${TARGET_DIR}/etc/network/interfaces"; then
	printf '\nauto usb0\niface usb0 inet static\n\taddress 192.168.7.2\n\tnetmask 255.255.255.0\n' \
		>> "${TARGET_DIR}/etc/network/interfaces"
fi
