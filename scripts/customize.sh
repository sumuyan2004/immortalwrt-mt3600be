#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Inject custom mt76 fixes, MT7987A HQoS kernel patch, custom LuCI packages, and rootfs files
# into an ImmortalWrt source tree before `make defconfig`.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OPENWRT_DIR="${1:-$PWD}"
ENABLE_MT76_PATCHES="${ENABLE_MT76_PATCHES:-true}"
ENABLE_HQOS_PATCH="${ENABLE_HQOS_PATCH:-true}"

echo "=== Customizing ImmortalWrt tree: ${OPENWRT_DIR} ==="
echo "  REPO_DIR=${REPO_DIR}"
echo "  ENABLE_MT76_PATCHES=${ENABLE_MT76_PATCHES}"
echo "  ENABLE_HQOS_PATCH=${ENABLE_HQOS_PATCH}"

# Verify target tree
if [ ! -f "${OPENWRT_DIR}/rules.mk" ] || [ ! -d "${OPENWRT_DIR}/target/linux/mediatek" ]; then
	echo "ERROR: ${OPENWRT_DIR} does not look like an OpenWrt/ImmortalWrt tree." >&2
	exit 1
fi

# 1. Inject fixed mt76 driver patches
if [ "${ENABLE_MT76_PATCHES}" = "true" ]; then
	MT76_PATCH_DEST="${OPENWRT_DIR}/package/kernel/mt76/patches"
	mkdir -p "${MT76_PATCH_DEST}"
	echo "--- Installing mt76 driver patches into ${MT76_PATCH_DEST} ---"
	cp -v "${REPO_DIR}"/patches/mt76/*.patch "${MT76_PATCH_DEST}/"
	sed -i 's/\r$//' "${MT76_PATCH_DEST}"/95*.patch
fi

# 2. Inject MT7987A Hardware QoS kernel patch into active kernel patchdir
if [ "${ENABLE_HQOS_PATCH}" = "true" ]; then
	KVER="$(grep -E '^KERNEL_PATCHVER:=' "${OPENWRT_DIR}/target/linux/mediatek/Makefile" | head -n1 | cut -d= -f2 | tr -d '[:space:]')"
	echo "Detected mediatek KERNEL_PATCHVER=${KVER}"
	KERN_PATCH_DEST="${OPENWRT_DIR}/target/linux/mediatek/patches-${KVER}"
	if [ ! -d "${KERN_PATCH_DEST}" ]; then
		echo "ERROR: Expected kernel patch directory ${KERN_PATCH_DEST} not found!" >&2
		exit 1
	fi
	if [ "${KVER}" != "6.18" ]; then
		echo "WARNING: Patch 990 was verified against Linux 6.18, current tree uses ${KVER}."
	fi
	echo "--- Installing MT7987A HQoS kernel patch into ${KERN_PATCH_DEST} ---"
	cp -v "${REPO_DIR}"/patches/kernel-6.18/*.patch "${KERN_PATCH_DEST}/"
	sed -i 's/\r$//' "${KERN_PATCH_DEST}"/990-*.patch
fi

# 3. Install custom LuCI packages
CUSTOM_PKG_DEST="${OPENWRT_DIR}/package/custom"
rm -rf "${CUSTOM_PKG_DEST}"
mkdir -p "${CUSTOM_PKG_DEST}"
echo "--- Installing custom LuCI packages into ${CUSTOM_PKG_DEST} ---"
cp -a "${REPO_DIR}"/packages/* "${CUSTOM_PKG_DEST}/"

# Normalize line endings & ensure executable bits on all scripts (critical when pushed from Windows)
find "${CUSTOM_PKG_DEST}" -type f \( -name '*.sh' -o -name '*.js' -o -name '*.json' -o -name '*.po' -o -name 'Makefile' -o -path '*/etc/init.d/*' -o -path '*/etc/rc.button/*' -o -path '*/etc/hotplug.d/*' -o -path '*/usr/bin/*' -o -path '*/usr/libexec/rpcd/*' -o -path '*/etc/config/*' \) -exec sed -i 's/\r$//' {} +
find "${CUSTOM_PKG_DEST}" -type f \( -path '*/etc/init.d/*' -o -path '*/etc/rc.button/*' -o -path '*/etc/hotplug.d/*' -o -path '*/usr/bin/*' -o -path '*/usr/libexec/rpcd/*' \) -exec chmod 0755 {} +

# 4. Install custom rootfs overlay files
echo "--- Installing rootfs overlay files into ${OPENWRT_DIR}/files ---"
mkdir -p "${OPENWRT_DIR}/files"
cp -a "${REPO_DIR}"/files/* "${OPENWRT_DIR}/files/"
find "${OPENWRT_DIR}/files" -type f -exec sed -i 's/\r$//' {} +
find "${OPENWRT_DIR}/files/etc/uci-defaults" -type f -exec chmod 0755 {} +

echo "=== Customization complete! ==="
