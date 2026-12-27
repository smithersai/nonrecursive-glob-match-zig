#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp src/* test/differential.{mjs,zig} "$tmp"
cd "$tmp"
curl --fail --silent --show-error --location --retry 3 \
    https://registry.npmjs.org/@isaacs/nonrecursive-glob-match/-/nonrecursive-glob-match-1.1.4.tgz > package.tgz
digest=$(openssl dgst -sha512 -binary package.tgz | openssl base64 -A)
test "$digest" = 'uzApiJumFUl2ealpVFR+2rT69BuL0SXGLJk6IXVuLhMeBJL6ueUD21fMFnXnU5BqUlkWy4zVfQsxlIzTidyNEg=='
tar -xzf package.tgz
node differential.mjs > cases.tsv
zig test differential.zig icu.c -lc -licuuc --test-filter 'published matcher differential'
