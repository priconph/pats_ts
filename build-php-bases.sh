#!/usr/bin/env bash
# Build the base PHP images used by docker-compose.yml.
#   bash build-php-bases.sh            # all three
#   bash build-php-bases.sh 7.4        # only one
set -euo pipefail
cd "$(dirname "$0")"
if [ $# -gt 0 ]; then VERSIONS=("$@"); else VERSIONS=(7.4 8.2 8.4.27); fi
for v in "${VERSIONS[@]}"; do
  tag="php-${v//./-}"
  echo "==> Building $tag (PHP $v)"
  # --network host: use the computer's own DNS (avoids "Temporary failure resolving" errors)
  docker build --network host --progress plain -t "$tag" --build-arg PHP_VERSION="$v" - < Dockerfile.php-base
done
echo
docker images --format '{{.Repository}}:{{.Tag}}  {{.Size}}' | grep -E '^php-[0-9]' || true
