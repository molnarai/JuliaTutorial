#!/usr/bin/env bash
# Build docs/ as a static Hugo site in build/hugo.
#   tools/build-hugo.sh                      build
#   tools/build-hugo.sh serve                live preview on http://localhost:1313
#   tools/build-hugo.sh --baseURL https://example.org/julia/     extra arguments go to hugo
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "${1:-}" == "serve" ]]; then
  shift
  exec hugo server --source "$root/tools/hugo" "$@"
fi
hugo --source "$root/tools/hugo" --destination "$root/build/hugo" --cleanDestinationDir --minify "$@"
echo "Site written to $root/build/hugo"
