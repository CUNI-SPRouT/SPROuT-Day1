#!/usr/bin/env bash
# Build the Pages site of a SPROuT Day repository from its releases.
#
# Only released material is published: the site is rebuilt from the tags of
# the published releases, never from the working tree or from main.
#
# Usage (from the root of a clone that has all the tags):
#   bash .github/scripts/assemble_pages.sh <out_dir> <latest_tag> <tag> [<tag> ...]
#     <out_dir>     folder to write the site to; must not exist or be empty
#     <latest_tag>  the release shown at current/ (one of the tags)
#     <tag> ...     every release to publish under releases/<tag>/
#
# What each release contributes, read from the tagged commit:
#   docs/                          -> releases/<tag>/ (must hold index.html)
#   Presentation/presentation.pdf  -> releases/<tag>/presentation.pdf (if any)
# and each copy gets release.txt with its tag name.
#
# Output:
#   <out_dir>/index.html           redirect to current/
#   <out_dir>/current/             copy of <latest_tag>
#   <out_dir>/releases/<tag>/      one copy per release
#   <out_dir>/releases/index.html  list of the releases, newest first
#   <out_dir>/deploy/<marker>.txt  the latest tag, when DEPLOY_MARKER is set
#                                  (<run id>-<attempt>; check_pages.sh looks
#                                  for it to prove the new site is live)
#
# Tag names: <run>-v<N>, the academic year of the run and a release number,
# for example 2026-27-v1.
# The script stops when the site is over SITE_MAX_MB (GitHub Pages limit)
# and warns above SITE_WARN_MB.

set -euo pipefail

TAG_PATTERN='^20[0-9]{2}-[0-9]{2}-v[0-9]+$'
MARKER_PATTERN='^[0-9]+-[0-9]+$'
PDF_PATH='Presentation/presentation.pdf'
SITE_WARN_MB=800
SITE_MAX_MB=1000

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

[ "$#" -ge 3 ] || fail "usage: assemble_pages.sh <out_dir> <latest_tag> <tag> [<tag> ...]"

out_dir="$1"
latest="$2"
shift 2
tags=("$@")

git rev-parse --git-dir > /dev/null 2>&1 || fail "not inside a git repository"

if [ -e "$out_dir" ] && [ -n "$(ls -A "$out_dir")" ]; then
  fail "output folder '$out_dir' exists and is not empty"
fi

# Check every tag before writing anything.
latest_found=false
for tag in "${tags[@]}"; do
  [[ "$tag" =~ $TAG_PATTERN ]] ||
    fail "tag '$tag' does not match <run>-v<N> (for example 2026-27-v1)"
  git rev-parse --verify --quiet "refs/tags/$tag" > /dev/null ||
    fail "tag '$tag' is not in this clone (fetch the tags first)"
  git cat-file -e "refs/tags/$tag:docs/index.html" 2> /dev/null ||
    fail "tag '$tag' has no docs/index.html"
  if [ "$tag" = "$latest" ]; then
    latest_found=true
  fi
done
[ "$latest_found" = true ] || fail "latest tag '$latest' is not among the tags"
marker="${DEPLOY_MARKER:-}"
if [ -n "$marker" ] && [[ ! "$marker" =~ $MARKER_PATTERN ]]; then
  fail "DEPLOY_MARKER '$marker' is not <run id>-<attempt>"
fi

mkdir -p "$out_dir/releases"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for tag in "${tags[@]}"; do
  dest="$out_dir/releases/$tag"
  mkdir -p "$tmp/$tag" "$dest"
  git archive --format=tar "refs/tags/$tag" docs | tar -x -C "$tmp/$tag"
  cp -R "$tmp/$tag/docs/." "$dest/"
  if git cat-file -e "refs/tags/$tag:$PDF_PATH" 2> /dev/null; then
    git show "refs/tags/$tag:$PDF_PATH" > "$dest/presentation.pdf"
  fi
  # Lets the workflow check which release current/ serves.
  printf '%s' "$tag" > "$dest/release.txt"
  echo "releases/$tag/: $(find "$dest" -type f | wc -l | tr -d ' ') files"
done

mkdir -p "$out_dir/current"
cp -R "$out_dir/releases/$latest/." "$out_dir/current/"
echo "current/: $latest"

# Root page: send visitors to the current release.
cat > "$out_dir/index.html" << 'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>SPROuT slides</title>
<meta http-equiv="refresh" content="0; url=current/">
<link rel="canonical" href="current/">
</head>
<body>
<p><a href="current/">Current slides</a> &middot; <a href="releases/">All releases</a></p>
</body>
</html>
EOF

# List of releases, newest first. Tag names are checked above, so they are
# safe to write into HTML.
{
  cat << 'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>SPROuT slides: releases</title>
</head>
<body>
<h1>Releases</h1>
<ul>
EOF
  printf '%s\n' "${tags[@]}" | sort -V -r | while read -r tag; do
    line="<li><a href=\"$tag/\">$tag</a>"
    if [ -f "$out_dir/releases/$tag/presentation.pdf" ]; then
      line="$line (<a href=\"$tag/presentation.pdf\">PDF</a>)"
    fi
    if [ "$tag" = "$latest" ]; then
      line="$line, current"
    fi
    echo "$line</li>"
  done
  cat << 'EOF'
</ul>
<p><a href="../current/">Current slides</a></p>
</body>
</html>
EOF
} > "$out_dir/releases/index.html"

if [ -n "$marker" ]; then
  mkdir -p "$out_dir/deploy"
  printf '%s' "$latest" > "$out_dir/deploy/$marker.txt"
  echo "deploy/$marker.txt: $latest"
fi

size_mb="$(du -sm "$out_dir" | cut -f1)"
echo "site: ${#tags[@]} releases, ${size_mb} MB"
if [ "$size_mb" -gt "$SITE_MAX_MB" ]; then
  fail "site is ${size_mb} MB, over the ${SITE_MAX_MB} MB limit of GitHub Pages"
elif [ "$size_mb" -gt "$SITE_WARN_MB" ]; then
  echo "WARNING: site is ${size_mb} MB, close to the ${SITE_MAX_MB} MB limit" >&2
fi
