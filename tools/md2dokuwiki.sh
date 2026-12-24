#!/usr/bin/env bash
# Convert docs/*.md to DokuWiki pages in build/dokuwiki/<namespace>/.
#   tools/md2dokuwiki.sh [namespace]        default namespace: julia
#
# Install: copy build/dokuwiki/<namespace> into <dokuwiki>/data/pages/
# Required DokuWiki plugins: "mathjax" (formulas) and "mermaid" (diagrams).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
export DOKUWIKI_NAMESPACE="${1:-julia}"
out="$root/build/dokuwiki/${DOKUWIKI_NAMESPACE//://}"
rm -rf "$out"; mkdir -p "$out"
for src in "$root"/docs/*.md; do
  name="$(basename "$src" .md | tr '[:upper:]' '[:lower:]')"
  [[ "$name" == "_index" ]] && name="start"
  pandoc "$src" \
    --from gfm+tex_math_dollars+yaml_metadata_block \
    --to dokuwiki \
    --lua-filter "$root/tools/dokuwiki.lua" \
    --wrap=none \
    --output "$out/$name.txt"
  echo "$out/$name.txt"
done
