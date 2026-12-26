#!/usr/bin/env bash
# Resolve the newest OpenWrt v25.12.x tag and decide whether a build is needed.
# Called by .github/workflows/build-openwrt.yml (resolve job).
set -euo pipefail

: "${GITHUB_TOKEN:?GITHUB_TOKEN is required}"
: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"

INPUT_REF="${INPUT_REF:-auto}"
FORCE_REBUILD="${FORCE_REBUILD:-false}"
EVENT_NAME="${EVENT_NAME:-workflow_dispatch}"
SERIES="${OPENWRT_SERIES:-25.12}"

output() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    printf '%s=%s\n' "$1" "$2" >> "$GITHUB_OUTPUT"
  else
    printf '%s=%s\n' "$1" "$2"
  fi
}

summary() {
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '%s\n' "$1" >> "$GITHUB_STEP_SUMMARY"
  fi
}

latest_upstream="$(
  gh api --paginate repos/openwrt/openwrt/tags --jq '.[].name' \
    | grep -E "^v${SERIES}\.[0-9]+$" \
    | sed 's/^v//' \
    | sort -V \
    | tail -n1 \
    | sed 's/^/v/'
)"

if [ -z "$latest_upstream" ]; then
  echo "ERROR: no OpenWrt v${SERIES}.x tag found upstream" >&2
  exit 1
fi

if [[ "$INPUT_REF" == "auto" || -z "$INPUT_REF" ]]; then
  ref="$latest_upstream"
  requested="auto (latest upstream)"
else
  ref="${INPUT_REF#refs/tags/}"
  if ! [[ "$ref" =~ ^v${SERIES}\.[0-9]+$ ]]; then
    echo "ERROR: input ref '$ref' is not a v${SERIES}.x stable tag" >&2
    exit 1
  fi
  requested="manual"
fi

version="${ref#v}"
target_url_prefix="https://downloads.openwrt.org/releases/${version}/targets/x86/64"

# Confirm the official release directory actually exists before building.
if ! curl -fsSI "${target_url_prefix}/config.buildinfo" >/dev/null 2>&1; then
  echo "ERROR: official config.buildinfo not available at ${target_url_prefix}" >&2
  exit 1
fi

existing_release=false
has_version_asset=false
if release_json="$(gh api "repos/${GITHUB_REPOSITORY}/releases/tags/${ref}" 2>/dev/null)"; then
  existing_release=true
  if printf '%s' "$release_json" | jq -e 'any(.assets[]?; .name == "version.buildinfo")' >/dev/null; then
    has_version_asset=true
  fi
fi

should_build=false
reason=""
if [ "$EVENT_NAME" = "push" ]; then
  should_build=true
  reason="builder configuration changed (push event)"
elif [ "$FORCE_REBUILD" = "true" ]; then
  should_build=true
  reason="force_rebuild requested"
elif [ "$existing_release" != "true" ]; then
  should_build=true
  reason="new upstream OpenWrt ${ref} detected"
elif [ "$has_version_asset" != "true" ]; then
  should_build=true
  reason="existing release ${ref} is incomplete (missing version.buildinfo)"
else
  reason="release ${ref} is already up to date"
fi

output "ref" "$ref"
output "version" "$version"
output "should_build" "$should_build"
output "reason" "$reason"
output "target_url_prefix" "$target_url_prefix"

summary "### OpenWrt ${SERIES} release check"
summary ""
summary "| Item | Value |"
summary "| --- | --- |"
summary "| Upstream latest | \`${latest_upstream}\` |"
summary "| Resolution | ${requested} |"
summary "| Selected ref | \`${ref}\` |"
summary "| Build required | \`${should_build}\` |"
summary "| Reason | ${reason} |"
