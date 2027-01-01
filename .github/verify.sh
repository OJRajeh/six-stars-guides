#!/usr/bin/env bash
set -eu

# GitHub's Jekyll build image v1.0.13. Only the disposable container gets build output.
docker run --rm --network none -v "$PWD:/src:ro" -w /src \
  -e JEKYLL_ENV=production -e PAGES_REPO_NWO=OJRajeh/six-stars-guides \
  --entrypoint sh ghcr.io/actions/jekyll-build-pages@sha256:6791ebfd912185ed59bfb5fb102664fa872496b79f87ff8b9cfba292a7345041 \
  -ec 'ruby .github/test_verify.rb && ruby .github/verify.rb'
