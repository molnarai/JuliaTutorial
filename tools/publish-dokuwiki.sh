#!/usr/bin/env bash
# Convert docs/*.md into DokuWiki pages for the ARC wiki and (optionally) commit and push them.
#
#   tools/publish-dokuwiki.sh                     convert the working tree's docs/
#   tools/publish-dokuwiki.sh --ref main          convert docs/ as committed in a ref
#   tools/publish-dokuwiki.sh --commit            also commit and push the wiki content repo
#
# The conversion itself is done by ~/bin/dokuwiki-converter (Markdown -> DokuWiki).
# Around it this script
#   - drops the YAML front matter,
#   - rewrites links between chapters (01-intro-julia.md#x -> tutorials:julia:01-intro-julia#x),
#   - links notebook names to the notebook on GitHub,
#   - renders ```mermaid diagrams to PNG images in media/<namespace>/ (tools/dokuwiki-mermaid.py,
#     mermaid-cli via npx on first use) and shows them as {{tutorials:julia:...png}}.
# Formulas ($...$, $$...$$) are left as they are, for the DokuWiki "mathjax" plugin.
#
# Settings (environment variables):
#   DOKUWIKI_CONVERTER   default ~/bin/dokuwiki-converter
#   DOKUWIKI_REPO        default ~/AnalyticsResearchCluster/dokuwiki-arc-content
#   DOKUWIKI_NAMESPACE   default tutorials:julia
#   NOTEBOOK_URL         default https://github.com/molnarai/JuliaTutorial/blob/main/notebooks
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
converter="${DOKUWIKI_CONVERTER:-$HOME/bin/dokuwiki-converter}"
wiki_repo="${DOKUWIKI_REPO:-$HOME/AnalyticsResearchCluster/dokuwiki-arc-content}"
namespace="${DOKUWIKI_NAMESPACE:-tutorials:julia}"
notebook_url="${NOTEBOOK_URL:-https://github.com/molnarai/JuliaTutorial/blob/main/notebooks}"
out="$wiki_repo/pages/${namespace//://}"
media="$wiki_repo/media/${namespace//://}"

ref=""
commit=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ref)    ref="$2"; shift 2 ;;
    --commit) commit=true; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "publish-dokuwiki: unknown argument '$1'" >&2; exit 2 ;;
  esac
done

[[ -x "$converter" ]] || { echo "publish-dokuwiki: converter not found: $converter" >&2; exit 1; }
[[ -d "$wiki_repo/.git" ]] || { echo "publish-dokuwiki: not a git repo: $wiki_repo" >&2; exit 1; }

# Source documents: the working tree, or docs/ as committed in --ref.
src="$root/docs"
tmp=""
if [[ -n "$ref" ]]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  git -C "$root" archive "$ref" docs | tar -x -C "$tmp"
  src="$tmp/docs"
fi

# Bring the wiki repo up to date first: the wiki server commits page edits to it.
if $commit; then
  git -C "$wiki_repo" pull --rebase --autostash --quiet
fi

# This namespace is generated: remove old pages so renamed or deleted chapters disappear.
mkdir -p "$out"
rm -f "$out"/*.txt

for f in "$src"/*.md; do
  name="$(basename "$f" .md | tr '[:upper:]' '[:lower:]')"
  [[ "$name" == "_index" ]] && name="start"
  NS="$namespace" NB="$notebook_url" perl -0pe '
      s/\A---\n.*?\n---\n\n?//s;                                       # front matter
      s{\]\(([A-Za-z0-9_-]+)\.md(\#[^)\s]*)?\)}{
          my $p = lc($1); $p = "start" if $p eq "_index";
          "](" . $ENV{NS} . ":" . $p . lc($2 // "") . ")"
      }ge;                                                              # chapter links
      s{`(?:notebooks/)?([A-Za-z0-9_.-]+\.ipynb)`}{[`notebooks/$1`]($ENV{NB}/$1)}g;   # notebooks
    ' "$f" \
  | "$converter" --to-dokuwiki \
  | "$root/tools/dokuwiki-mermaid.py" "$name" "$namespace" "$media" \
  > "$out/$name.txt"
  echo "$out/$name.txt"
done

# Remove diagram images that no page uses any more (only files named <page>-<hash>.png).
if [[ -d "$media" ]]; then
  for img in "$media"/*-??????????.png; do
    [[ -e "$img" ]] || continue
    grep -qF ":$(basename "$img")?" "$out"/*.txt || rm -f "$img"
  done
fi

if $commit; then
  cd "$wiki_repo"
  rel="pages/${namespace//://}"
  mrel="media/${namespace//://}"
  git add -A -- "$rel" "$mrel"
  if git diff --cached --quiet -- "$rel" "$mrel"; then
    echo "publish-dokuwiki: no changes in $rel"
  else
    source_rev="$(git -C "$root" rev-parse --short "${ref:-HEAD}")"
    git commit --quiet -m "Update Julia tutorial ($namespace) from JuliaTutorial@$source_rev" -- "$rel" "$mrel"
    git push --quiet origin HEAD
    echo "publish-dokuwiki: committed and pushed $rel"
  fi
fi
