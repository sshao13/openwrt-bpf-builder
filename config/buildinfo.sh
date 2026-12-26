#!/bin/sh
# High-level OpenWrt 25.12 build configuration, applied on top of the official
# x86/64 config.buildinfo before feeds are installed and make defconfig runs.
#
# Usage: ROOTFS_SIZE_MB=4096 VERSION_DIST='"OpenWrt-BPF-Builder"' \
#        ./config/buildinfo.sh <openwrt/.config>

set -eu

config="${1:?usage: $0 <path-to-.config>}"

# set_config <CONFIG_NAME> <y|n|null|value>
#   null -> "# CONFIG_NAME is not set"
# Remove any existing setting first so no duplicate lines remain in .config.
set_config() {
	local prefix suffix
	if [ "$2" = "null" ]; then
		prefix='# '
		suffix=' is not set'
	else
		prefix=''
		suffix="=$2"
	fi
	sed -i -E "/^(# )?($1)[ =].*/d" "$config"
	printf '%s%s%s\n' "$prefix" "$1" "$suffix" >> "$config"
}

# --- Branding / release metadata -------------------------------------------
set_config CONFIG_VERSION_DIST "${VERSION_DIST:-\"OpenWrt-BPF-Builder\"}"
set_config CONFIG_VERSION_NUMBER "${VERSION_NUMBER:-\"25.12\"}"
set_config CONFIG_BUILD_LOG y

# --- Skip expensive toolchain / LLVM-from-source builds --------------------
# Official 25.12 provides a matching prebuilt llvm-bpf-21.1.6.Linux-x86_64.tar.zst
# in the release directory; use it instead of compiling LLVM from source.
set_config CONFIG_MAKE_TOOLCHAIN null
set_config CONFIG_BPF_TOOLCHAIN_BUILD_LLVM null
set_config CONFIG_USE_LLVM_BUILD null
set_config CONFIG_SDK_LLVM_BPF null
set_config CONFIG_BPF_TOOLCHAIN_PREBUILT y
set_config CONFIG_USE_LLVM_PREBUILT y

# --- LuCI translations and wireless capability switches -------------------
# luci-i18n-*-zh-cn packages are HIDDEN in Kconfig and selected via their
# DEFAULT expression (LUCI_LANG_zh_Hans), so they cannot be set directly.
set_config CONFIG_LUCI_LANG_zh_Hans y
set_config CONFIG_DRIVER_11AC_SUPPORT y
set_config CONFIG_DRIVER_11AX_SUPPORT y
set_config CONFIG_DRIVER_11BE_SUPPORT y

# --- Build efficiency ------------------------------------------------------
# All kmods are still built and packaged (CONFIG_ALL_KMODS=y from official
# config.buildinfo), so every kernel module matches this exact kernel ABI.
set_config CONFIG_COLLECT_KERNEL_DEBUG null

# --- x86/64 image layout ----------------------------------------------------
set_config CONFIG_TARGET_ROOTFS_PARTSIZE "${ROOTFS_SIZE_MB:-4096}"
