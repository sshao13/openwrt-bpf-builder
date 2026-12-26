#!/usr/bin/env bash
# Validate the compiled Linux kernel .config for DAE / eBPF / BTF on x86/64.
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: $0 <kernel.config>" >&2
  exit 1
fi

config=$1
if [ ! -f "$config" ]; then
  echo "kernel config not found: $config" >&2
  exit 1
fi

failures=0

require_line() {
  local needle=$1
  if ! grep -qxF "$needle" "$config"; then
    echo "FAIL: missing required kernel config line: $needle" >&2
    failures=$((failures + 1))
  fi
}

# --- DAE / eBPF / BTF mandatory baseline -----------------------------------
require_line "CONFIG_BPF=y"
require_line "CONFIG_BPF_SYSCALL=y"
require_line "CONFIG_BPF_JIT=y"
require_line "CONFIG_BPF_JIT_DEFAULT_ON=y"
require_line "CONFIG_BPF_STREAM_PARSER=y"
require_line "CONFIG_BPF_EVENTS=y"
require_line "CONFIG_CGROUPS=y"
require_line "CONFIG_KPROBES=y"
require_line "CONFIG_KPROBE_EVENTS=y"
require_line "CONFIG_XDP_SOCKETS=y"
require_line "CONFIG_NET_INGRESS=y"
require_line "CONFIG_NET_EGRESS=y"
require_line "CONFIG_NET_CLS_ACT=y"
require_line "CONFIG_NET_CLS_BPF=m"
require_line "CONFIG_NET_ACT_BPF=m"
require_line "CONFIG_NET_SCH_INGRESS=m"
require_line "CONFIG_DEBUG_KERNEL=y"
require_line "CONFIG_DEBUG_INFO=y"
require_line "# CONFIG_DEBUG_INFO_REDUCED is not set"
require_line "CONFIG_DEBUG_INFO_BTF=y"
require_line "CONFIG_DEBUG_INFO_BTF_MODULES=y"
require_line "CONFIG_MODULE_ALLOW_BTF_MISMATCH=y"

# --- Performance baseline --------------------------------------------------
require_line "CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE=y"
require_line "CONFIG_HIGH_RES_TIMERS=y"
require_line "CONFIG_NET_SCH_FQ_CODEL=y"

# --- x86/64 virtualization andvirtio baseline ------------------------------
require_line "CONFIG_VIRTIO_NET=y"
require_line "CONFIG_VMXNET3=y"
require_line "CONFIG_HYPERV_NET=y"

if [ "$failures" -ne 0 ]; then
  echo "$failures required kernel configuration option(s) missing" >&2
  exit 1
fi

echo "OK: kernel.config satisfies DAE/BPF/BTF and x86/64 performance requirements"
echo "    kernel version : $(grep -m1 '^# Linux/.*Kernel Configuration' "$config" | sed -E 's/^# Linux\/[^ ]* ([0-9][^ ]*).*/\1/' || echo unknown)"
echo "    BTF            : enabled (CO-RE ready)"
echo "    TC / ingress   : cls_bpf + sch_ingress modules enabled"
