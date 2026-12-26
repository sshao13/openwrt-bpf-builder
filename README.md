# OpenWrt 25.12 x86/64 BPF/BTF 全自动构建工作流

基于 [sshao13/openwrt-bpf-builder](https://github.com/sshao13/openwrt-bpf-builder) 的构建思路，针对 **OpenWrt 25.12 系列（当前最新 v25.12.7，内核 6.12.122，apk 包管理）** 重新设计并扩展。

只使用 OpenWrt 官方源码与官方 feeds，不引入任何第三方 feed 或签名密钥。

## 相对原仓库的增强

| 项目 | 原仓库 | 本工作流 |
| --- | --- | --- |
| 版本升级 | 仅手动 `workflow_dispatch` 指定 tag | **每日自动检测 v25.12.x 最新 tag**，发现新版本自动构建并发布 Release；推送配置变更自动重建；支持手动强制重建 |
| 网卡驱动 | 仅基础虚拟/隧道驱动 | **有线 Intel/Realtek/Broadcom/Mellanox/Solarflare/AWS/VMware 全系 + USB 网卡全系 + 主流无线驱动与固件**；同时 `CONFIG_ALL_KMODS=y` 构建全部 1196 个 kmod 供按需安装 |
| 软件依赖 | DAE/VPN/DNS 基线 | 在原基线上补齐 **297 个经 25.12.7 官方索引逐项校验的包**：irqbalance、BBR、CAKE/SQM、nft offload、ethtool、iperf3、dig、bonding/VLAN/隧道/PPPoE 等 |
| 本地化 | 英文界面 / UTC | 内置 LuCI 简体中文语言包，首次启动默认设置 **中文界面（`zh_cn`）+ 北京时间（`Asia/Shanghai` / `CST-8`）** |
| 高性能 | 基础 BPF/BTF | 增加 `-O2` 内核性能编译、高分辨率定时器、FQ-CoDel、BPF JIT 默认开启、首次启动自动调优（irqbalance + BBR + sysctl） |
| 固件侧升级 | 无 | 内置 `upgrade.sh`（严格校验官方 Release 的 `sha256sums` + `sysupgrade -T`），支持每日检查或每日自动升级 |
| 25.12 适配 | 针对 v25.12.5，沿用旧 LLVM 配置 | 显式启用 `CONFIG_USE_LLVM_PREBUILT`，下载官方 `llvm-bpf-21.1.6` 并校验 SHA256，修复 `set_config` 重复行问题，默认开启构建盘扩容 |

## 目录结构

```text
.
├── .github/workflows/build-openwrt.yml        # 自动检测升级 + 构建 + 校验 + 发布
├── config/
│   ├── buildinfo.sh                           # 25.12 高层构建选项（预编译 LLVM、RootFS 大小等）
│   ├── kernel-post-defconfig.fragment         # BPF/BTF/TC/XDP 与性能内核选项
│   └── router-packages.list                   # 297 个内嵌软件包（'-' 前缀表示排除）
├── scripts/
│   ├── check-latest-release.sh                # 自动解析上游最新 v25.12.x 并判断是否构建
│   └── validate-kernel-config.sh              # 内核配置强校验（28 项必备）
├── files/etc/
│   ├── openwrt-bpf-builder.conf               # 构建时自动注入仓库地址
│   ├── openwrt-bpf-builder.version            # 构建时自动注入版本信息
│   ├── openwrt-bpf-builder/upgrade.sh         # 路由器端安全升级脚本
│   └── uci-defaults/99-bpf-builder-tuning     # 首次启动性能调优
└── README.md
```

## 部署方式（3 步）

1. 在 GitHub 新建**公开仓库**（例如 `my-openwrt-builder`），将本目录全部文件上传并推送到 `main` 分支（注意保留 `.github` 隐藏目录）。
2. 在仓库 **Settings → Actions → General → Workflow permissions** 中选择 **Read and write permissions**，保存。
3. 打开 **Actions → Build OpenWrt 25.12 x86/64 BPF/BTF → Run workflow**：
   - `openwrt_ref`：填 `auto` 即自动使用最新 `v25.12.x`（当前 `v25.12.7`）；也可手动指定具体 tag。
   - `rootfs_size_mb`：默认 `4096`。
   - `extra_packages`：可选，追加空格分隔的包名（例如 `luci-app-dockerman`）。
   - `force_rebuild`：是否强制重编已存在的 tag。

之后无需人工干预：每天 UTC 03:17（北京时间 11:17）自动检查上游 tag，出现新的 `v25.12.x` 即自动构建并发布到 Releases。也可以修改 `config/**` 或 `scripts/**` 后 push，自动触发重建。

## 构建产物

每个 Release 包含：

- `openwrt-...-x86-64-generic-ext4-combined-efi.img.gz` 与 `squashfs-combined-efi.img.gz`
- `sha256sums`（校验所有镜像与包）
- `kernel.config`、`.config`、`openwrt.final.config`、`config.buildinfo`、`feeds.buildinfo`
- `requested-packages.txt`、`build-report.txt`、`version.buildinfo`
- `target-packages.tar.zst` + `.sha256`：**与镜像内核 ABI 完全一致的全部 kmod 与软件包**（内含 `packages.adb` 索引）

Workflow 还会上传 3 组 Actions Artifacts 便于调试。

## 刷机与验证

```sh
# 1. 校验镜像（在下载目录执行）
sha256sum --ignore-missing -c sha256sums

# 2. 传到路由器并做非破坏性兼容性测试
scp -O openwrt-*-ext4-combined-efi.img.gz root@192.168.1.1:/tmp/
ssh root@192.168.1.1
cd /tmp
sha256sum openwrt-*-ext4-combined-efi.img.gz
sysupgrade -T openwrt-*-ext4-combined-efi.img.gz

# 3. 确认无误后升级（保留配置）
sysupgrade -v openwrt-*-ext4-combined-efi.img.gz
```

> combined 镜像可能重写分区表和整块磁盘，升级前请完整备份 `/etc`、VPN 密钥与 `/etc` 之外的自定义文件，并保留物理恢复手段。

启动后验证 BPF/BTF 与 DAE 所需能力：

```sh
zcat /proc/config.gz | grep -E 'CONFIG_(BPF|BPF_SYSCALL|BPF_JIT|DEBUG_INFO_BTF|NET_CLS_BPF|NET_ACT_BPF|NET_SCH_INGRESS)='
lsmod | grep -E 'cls_bpf|sch_ingress'
mount | grep /sys/fs/bpf
tc filter show dev br-lan ingress
```

## 固件内自动升级

镜像内置 `/etc/openwrt-bpf-builder/upgrade.sh`：

```sh
/etc/openwrt-bpf-builder/upgrade.sh                 # 仅检查新版本（默认绝不刷机）
/etc/openwrt-bpf-builder/upgrade.sh --install-cron   # 每日仅检查并写日志
/etc/openwrt-bpf-builder/upgrade.sh --download       # 下载并校验镜像，暂存 /tmp
/etc/openwrt-bpf-builder/upgrade.sh --apply --yes    # 校验通过后执行 sysupgrade
/etc/openwrt-bpf-builder/upgrade.sh --install-auto-cron  # 每日自动升级（需输入 YES，谨慎）
```

脚本只接受本仓库 Release 中与 `sha256sums` 完全匹配的镜像，并在刷机前执行 `sysupgrade -T`。

## 界面语言与时区

- 固件首次启动由 `99-bpf-builder-tuning` 自动设置 LuCI 简体中文（`zh_cn`）、时区 `Asia/Shanghai`（`CST-8`），NTP 默认开启自动校时；可在 LuCI「系统 → 系统」中随时修改。
- GitHub Actions 定时任务按 **UTC** 运行：`cron: '17 3 * * *'` 即北京时间每天 **11:17** 自动检测上游新版本，与 GitHub 网页界面的中英文显示无关。
- 路由器端 `--install-cron` 的每日检查按路由器本地时区 **04:17** 执行。

## 驱动与 ABI 说明

- 有线网卡：Intel（e1000/e1000e/igb/ixgbe/i40e/iavf/ice）、Realtek（r8169 + r8125-rss）、Broadcom（bnx2/bnx2x/bnxt-en/tg3）、Mellanox（mlx4/mlx5）、Solarflare（sfc 系列）、AWS ENA、VMware VMXNET3；`virtio-net`、`vmxnet3`、`hyperv-net` 已直接编入内核。
- USB 网卡：ASIX/AX88179/AQC111/Realtek RTL815x/CDC-NCM/QMI/RNDIS 等全部子驱动。
- 无线网卡：ath10k-ct、ath11k、ath12k、iwlwifi、mt76 全系、brcmfmac、rtlwifi，附带常见固件包。
- 为避免 PCI ID 自动探测竞态，`kmod-r8101`、`kmod-r8168`、`kmod-r8125`、`kmod-r8126-rss`、`kmod-r8127-rss` 未直接嵌入镜像，但全部已编译并随 `target-packages.tar.zst` 发布；若使用 5G/10G Realtek 网卡，可在路由器上用匹配的 `apk add` 替换 `kmod-r8169`。
- **不要混用官方仓库的 kmod**：改动内核 BTF/调试选项会改变内核 ABI，所有模块必须来自同一次构建。
- 本镜像不预装 DAE 二进制与配置；完成内核能力验证后再单独部署 DAE。
