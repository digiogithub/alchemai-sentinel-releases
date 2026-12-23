#!/usr/bin/env bash
# Installs the AlchemAI Sentinel secrets broker from a GitHub release, for
# systems without the Debian package. Run as root; again, to upgrade.
#
#   install.sh [--version vX.Y.Z] [--client USER] [--from DIR]
#   install.sh --download DIR [--version vX.Y.Z]
#
#   --client USER   user whose agents may ask; only on a first installation
#   --from DIR      use the files in DIR, already downloaded
#   --download DIR  download and check the files only; needs no root
#
# SHA256SUMS comes from the same release: it finds a broken download, not a
# release changed by somebody with access to it.
set -euo pipefail

# All in a function: a download cut in the middle runs nothing.
main() {
  local repo=digiogithub/alchemai-sentinel-releases name=alchemai-sentinel_linux_amd64
  local version='' client='' from='' only=''
  while [ $# -gt 0 ]; do
    case $1 in
      --version|--client|--from|--download) [ $# -ge 2 ] || die "$1 needs a value" ;;
      *) die "unknown argument: $1" ;;
    esac
    case $1 in
      --version) version=$2 ;; --client) client=$2 ;; --from) from=$2 ;; --download) only=$2 ;;
    esac
    shift 2
  done
  [ -z "$version" ] || [[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "the version must be vX.Y.Z"
  umask 022
  [ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || die "only Linux on x86_64 is supported"

  if [ -n "$only" ]; then
    mkdir -p "$only"; download "$only"; verify "$only"
    echo "Downloaded to $only"; return
  fi

  [ "$(id -u)" = 0 ] || die "run it as root"
  [ -d /run/systemd/system ] || die "systemd is not running"
  local systemd; systemd=$(systemctl --version | awk 'NR == 1 {print int($2)}')
  [ "$systemd" -ge 252 ] || die "systemd 252 or later is needed; this is $systemd"
  if dpkg-query -W -f '${db:Status-Status}' alchemai-sentinel 2>/dev/null | grep -qx installed; then
    die "the Debian package is installed: upgrade it with the .deb of the release"
  fi
  [ -z "$client" ] || id -u -- "$client" > /dev/null 2>&1 || die "there is no user $client"

  # Private to root, so that no agent can change a file after the check.
  work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
  if [ -n "$from" ]; then cp "$from/$name.tgz" "$from/SHA256SUMS" "$work/"; else download "$work"; fi
  verify "$work"
  tar -xzf "$work/$name.tgz" --no-same-owner -C "$work"
  local d=$work/$name etc=/etc/sentinel-broker doc=/usr/local/share/doc/alchemai-sentinel first=''
  "$d/sentinel" version > /dev/null || die "the program does not run on this system"

  install -m 0755 "$d/sentinel" /usr/local/bin/.sentinel.new
  mv /usr/local/bin/.sentinel.new /usr/local/bin/sentinel
  install -D -m 0644 "$d/sentinel-broker.sysusers.conf" /etc/sysusers.d/sentinel-broker.conf
  systemd-sysusers /etc/sysusers.d/sentinel-broker.conf
  install -m 0644 "$d"/sentinel-{broker.service,run.socket,run@.service} /etc/systemd/system/
  install -d -m 0755 "$etc" "$doc/examples" "$doc/skill"
  [ -e "$etc/exec.toml" ] || install -m 0644 "$d/exec.toml" "$etc/"
  if [ ! -e "$etc/broker.env" ]; then
    first=1
    install -m 0644 "$d/broker.env" "$etc/"
    [ -z "$client" ] || sed -i "s/^SENTINEL_BROKER_ARGS=.*/SENTINEL_BROKER_ARGS=--client $client/" "$etc/broker.env"
  fi
  install -m 0644 "$d"/{README.md,broker-protocol.md,seal-key.sh,LICENSE,NOTICE,THIRD_PARTY_LICENSES} "$doc/"
  install -m 0644 "$d"/examples/* "$doc/examples/"
  install -m 0644 "$d/skill/SKILL.md" "$doc/skill/"

  systemctl daemon-reload
  systemctl enable --quiet sentinel-run.socket sentinel-broker.service
  # A restart ends every open grant: broker and helper must be one version.
  systemctl restart sentinel-run.socket sentinel-broker.service ||
    die "the broker did not start: journalctl -u sentinel-broker"

  echo "Installed: $(/usr/local/bin/sentinel version | head -1)"
  if [ -z "$first" ]; then
    echo "The configuration in $etc is unchanged."
    [ -z "$client" ] || echo "--client was ignored: set it in $etc/broker.env"
  elif [ -z "$client" ]; then
    echo "Only root can use the broker now. Set SENTINEL_BROKER_ARGS=--client USER in"
    echo "$etc/broker.env and run: systemctl restart sentinel-broker"
  fi
  echo "Guide: $doc/README.md"
}

die() { echo "install: $*" >&2; exit 1; }

# Reads repo, name and version of main.
download() {
  local f url=https://github.com/$repo/releases/latest/download
  [ -z "$version" ] || url=https://github.com/$repo/releases/download/$version
  for f in "$name.tgz" SHA256SUMS; do
    curl -fsSL --proto '=https' --retry 3 -o "$1/$f" "$url/$f" || die "cannot download $url/$f"
  done
}

verify() {
  (cd "$1" && grep -E "^[0-9a-f]{64}  $name\.tgz\$" SHA256SUMS | sha256sum -c --quiet -) || die "the checksum does not match"
}

main "$@"
