#!/usr/bin/env bash
# Copies the public files of a built release from the private source checkout.
#
#   ./sync.sh ../alchemai-sentinel vX.Y.Z    # after `make release TAG=vX.Y.Z` there
set -euo pipefail
cd "$(dirname "$0")"
src=$1 tag=$2 rel=$1/bin/release-$2
(cd "$rel" && sha256sum -c --quiet SHA256SUMS)
install -m 0755 "$rel/install.sh" install.sh
rm -rf skill && mkdir -p skill docs && tar -xzf "$rel/sentinel-skill.tgz" -C skill
d=alchemai-sentinel_linux_amd64
tar -xzOf "$rel/$d.tgz" "$d/README.md" > docs/guide.md
tar -xzOf "$rel/$d.tgz" "$d/broker-protocol.md" > docs/broker-protocol.md
tar -xzOf "$rel/$d.tgz" "$d/LICENSE" > LICENSE
tar -xzOf "$rel/$d.tgz" "$d/THIRD_PARTY_LICENSES" > THIRD_PARTY_LICENSES
echo "$tag" > VERSION
