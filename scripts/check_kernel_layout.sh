#!/bin/sh
# Fail the build if the kernel would overwrite the device tree at boot.
#
# U-Boot loads the zImage to kernel_addr_r, where the unpacked kernel also
# goes. The zImage therefore first copies itself behind the unpacked kernel.
# The device tree stays in place at fdt_addr_r (fdt_high=-1), so everything
# up to the end of that copy has to fit below it.
#
# Usage: check_kernel_layout.sh <Image> <zImage> <u-boot rv1106_common.h>
set -e

image=$1
zimage=$2
header=$3

env_addr() {
	sed -n "s/.*\"$1=\(0x[0-9a-fA-F]*\).*/\1/p" "$header" | head -n 1
}

kernel_addr=$(env_addr kernel_addr_r)
fdt_addr=$(env_addr fdt_addr_r)
if [ -z "$kernel_addr" ] || [ -z "$fdt_addr" ]; then
	echo "check_kernel_layout: load addresses not found in $header" >&2
	exit 1
fi

# relocation code, decompressor stack, malloc space and page table
overhead=$((0x18000))
end=$((kernel_addr + $(stat -Lc %s "$image") + $(stat -Lc %s "$zimage") + overhead))
free=$((fdt_addr - end))

printf 'Kernel boot layout: end 0x%08x, device tree 0x%08x, %d KiB free\n' \
	"$end" "$fdt_addr" "$((free / 1024))"
if [ "$free" -lt 0 ]; then
	echo "ERROR: the kernel is too large and would overwrite the device tree" >&2
	exit 1
fi
