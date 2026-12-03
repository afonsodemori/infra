#!/bin/bash

# Installs the pinned shellcheck and shfmt that `make lint` uses, into <dir>.
# The one place their versions live: the Lint workflow and the devcontainer
# (.devcontainer/install.sh) both run it, so local and CI results match.
# Standalone on purpose: bin/lib/common.sh needs a .env, which CI doesn't have.
#
# Usage: .github/install-lint-tools.sh <dir>   (prefix with sudo for /usr/local/bin)
#
# To bump: change a version, then its sums, which are the release assets'
# SHA-256 digests (gh release view <tag> -R <repo> --json assets).

set -Eeuo pipefail

SHELLCHECK_VERSION="v0.12.0"
SHELLCHECK_SHA256_X86_64="28827970d4166f58329182a0593f506ea54b40e34f18414ff43392baff9dc754"
SHELLCHECK_SHA256_AARCH64="ce1d8583a588c1065afc6808ee2d80746d463228323281e625300b3c5df35491"

SHFMT_VERSION="v3.15.0"
SHFMT_SHA256_AMD64="f2492d84c0608cccadabf7b1f94f0b669352f17c5d19ecac5f1418b6835f5e41"
SHFMT_SHA256_ARM64="80d76b688845a088c186a33842ab92678de473535e8c4a52a8777d0c69bd435a"

log() { echo "🤖 $*"; }
die() {
  echo "🤖 ERROR: $*" >&2
  exit 1
}

dest="${1:?Usage: $0 <dir>}"

case "$(uname -m)" in
  x86_64)
    sc_arch="x86_64" sc_sum="$SHELLCHECK_SHA256_X86_64"
    sf_arch="amd64" sf_sum="$SHFMT_SHA256_AMD64"
    ;;
  aarch64 | arm64)
    sc_arch="aarch64" sc_sum="$SHELLCHECK_SHA256_AARCH64"
    sf_arch="arm64" sf_sum="$SHFMT_SHA256_ARM64"
    ;;
  *) die "No pinned shellcheck/shfmt for $(uname -m)." ;;
esac

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$dest"

# Each tool is skipped when <dest> already has the pinned version (reruns are cheap).
if [[ "$("$dest/shellcheck" --version 2>/dev/null | sed -n 's/^version: /v/p')" == "$SHELLCHECK_VERSION" ]]; then
  log "shellcheck $SHELLCHECK_VERSION already in $dest."
else
  log "Installing shellcheck $SHELLCHECK_VERSION into $dest..."
  sc="shellcheck-${SHELLCHECK_VERSION}.linux.${sc_arch}.tar.xz"
  curl -fsSL -o "$tmp/$sc" "https://github.com/koalaman/shellcheck/releases/download/${SHELLCHECK_VERSION}/${sc}"
  echo "${sc_sum}  $tmp/$sc" | sha256sum -c --quiet -
  tar -xJf "$tmp/$sc" -C "$tmp"
  install -m 0755 "$tmp/shellcheck-${SHELLCHECK_VERSION}/shellcheck" "$dest/shellcheck"
fi

if [[ "$("$dest/shfmt" --version 2>/dev/null)" == "$SHFMT_VERSION" ]]; then
  log "shfmt $SHFMT_VERSION already in $dest."
else
  log "Installing shfmt $SHFMT_VERSION into $dest..."
  sf="shfmt_${SHFMT_VERSION}_linux_${sf_arch}"
  curl -fsSL -o "$tmp/$sf" "https://github.com/mvdan/sh/releases/download/${SHFMT_VERSION}/${sf}"
  echo "${sf_sum}  $tmp/$sf" | sha256sum -c --quiet -
  install -m 0755 "$tmp/$sf" "$dest/shfmt"
fi
