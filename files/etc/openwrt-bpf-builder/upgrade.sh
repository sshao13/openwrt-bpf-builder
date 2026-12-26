#!/bin/sh
# Safe firmware update helper for the OpenWrt 25.12 x86/64 BPF/BTF image.
#
# Usage:
#   /etc/openwrt-bpf-builder/upgrade.sh                 # check only (default)
#   /etc/openwrt-bpf-builder/upgrade.sh --download      # verify + stage image
#   /etc/openwrt-bpf-builder/upgrade.sh --apply --yes   # sysupgrade (keep config)
#   /etc/openwrt-bpf-builder/upgrade.sh --install-cron  # daily check-only cron
#   /etc/openwrt-bpf-builder/upgrade.sh --install-auto-cron  # daily auto-upgrade
#
# By default this script NEVER flashes anything. Upgrades are verified against
# the sha256sums published in the exact same GitHub Release.

set -eu

CONF=/etc/openwrt-bpf-builder.conf
VERSION_FILE=/etc/openwrt-bpf-builder.version
WORKDIR=/tmp/openwrt-bpf-builder-upgrade
IMAGE_PATTERN='ext4-combined-efi.img.gz'

MODE=check
ASSUME_YES=0
FORCE=0

for arg in "$@"; do
  case "$arg" in
    --check) MODE=check ;;
    --download) MODE=download ;;
    --apply) MODE=apply ;;
    --yes|-y) ASSUME_YES=1 ;;
    --force) FORCE=1 ;;
    --install-cron)
      grep -q 'openwrt-bpf-builder/upgrade.sh' /etc/crontabs/root 2>/dev/null || \
        printf '17 4 * * * /etc/openwrt-bpf-builder/upgrade.sh --check >> /var/log/bpf-builder-upgrade.log 2>&1\n' \
          >> /etc/crontabs/root
      /etc/init.d/cron restart
      echo 'Installed daily update check (check-only; no automatic flashing).'
      exit 0
      ;;
    --install-auto-cron)
      echo 'WARNING: this enables UNSUPERVISED automatic sysupgrade every day at 04:17.'
      echo 'Keep physical recovery access and verified backups before enabling this.'
      printf 'Type YES to continue: '
      read -r answer
      [ "$answer" = "YES" ] || { echo 'Aborted.'; exit 1; }
      sed -i '/openwrt-bpf-builder\/upgrade.sh/d' /etc/crontabs/root 2>/dev/null || true
      printf '17 4 * * * /etc/openwrt-bpf-builder/upgrade.sh --apply --yes >> /var/log/bpf-builder-upgrade.log 2>&1\n' \
        >> /etc/crontabs/root
      /etc/init.d/cron restart
      echo 'Installed daily automatic upgrade cron.'
      exit 0
      ;;
    *) echo "unknown option: $arg" >&2; exit 1 ;;
  esac
done

[ -r "$CONF" ] || { echo "missing $CONF" >&2; exit 1; }
[ -r "$VERSION_FILE" ] || { echo "missing $VERSION_FILE" >&2; exit 1; }
. "$CONF"
. "$VERSION_FILE"

: "${BUILDER_REPO:?BUILDER_REPO must be set in $CONF}"
API="https://api.github.com/repos/${BUILDER_REPO}"
SERIES="${OPENWRT_SERIES:-25.12}"

# Resolve the newest v25.12.x release tag published by this builder.
tag="$(
  curl -fsSL "${API}/releases?per_page=100" \
    | jq -r '.[].tag_name' \
    | grep -E "^v${SERIES}\.[0-9]+$" \
    | sed 's/^v//' \
    | sort -V \
    | tail -n1 \
    | sed 's/^/v/'
)"
[ -n "$tag" ] || { echo "no v${SERIES}.x release found for ${BUILDER_REPO}" >&2; exit 1; }

echo "Installed : ${OPENWRT_REF:-unknown} (${BUILD_DATE:-unknown})"
echo "Latest    : ${tag}"

if [ "${tag}" = "${OPENWRT_REF:-}" ] && [ "$FORCE" -ne 1 ]; then
  echo "Up to date."
  exit 0
fi

release_json="$(curl -fsSL "${API}/releases/tags/${tag}")"
asset_url="$(
  printf '%s' "$release_json" \
    | jq -r --arg pat "$IMAGE_PATTERN" \
      '.assets[] | select(.name | test($pat)) | .browser_download_url' \
    | head -n1
)"
sha_url="$(
  printf '%s' "$release_json" \
    | jq -r '.assets[] | select(.name == "sha256sums") | .browser_download_url' \
    | head -n1
)"
[ -n "$asset_url" ] || { echo "release ${tag} has no ${IMAGE_PATTERN} image" >&2; exit 1; }
[ -n "$sha_url" ] || { echo "release ${tag} has no sha256sums" >&2; exit 1; }

echo "Image     : ${asset_url}"
if [ "$MODE" = "check" ]; then
  echo "Run with --download or --apply --yes to fetch this release."
  exit 0
fi

mkdir -p "$WORKDIR"
cd "$WORKDIR"
image_name="${asset_url##*/}"
curl -fL --retry 3 -o "$image_name" "$asset_url"
curl -fL --retry 3 -o sha256sums "$sha_url"

echo "Verifying sha256..."
expected="$(awk -v name="$image_name" '$2 == name || $2 == "*" name { print $1; exit }' sha256sums)"
actual="$(sha256sum "$image_name" | awk '{print $1}')"
[ -n "$expected" ] || { echo "no checksum for ${image_name} in sha256sums" >&2; exit 1; }
[ "$expected" = "$actual" ] || { echo "sha256 mismatch: expected $expected, got $actual" >&2; exit 1; }
echo "sha256 OK: $actual"

echo "Running non-destructive compatibility test..."
sysupgrade -T "$image_name"

if [ "$MODE" = "download" ]; then
  echo "Verified image staged at ${WORKDIR}/${image_name}"
  echo "To upgrade: sysupgrade -v ${WORKDIR}/${image_name}"
  exit 0
fi

echo "WARNING: sysupgrade may rewrite the partition table and the entire disk."
echo "Back up /etc, VPN keys and any data outside /etc before continuing."
if [ "$ASSUME_YES" -ne 1 ]; then
  printf 'Type YES to continue: '
  read -r answer
  [ "$answer" = "YES" ] || { echo "Aborted."; exit 1; }
fi

exec sysupgrade -v "$image_name"
