#!/usr/bin/env sh
# Disposable dependency caches for storage-constrained Cloud Shell sessions.

_cloudshell_dep_uid="${UID:-$(id -u)}"
_cloudshell_dep_root="${NODETMP_STORE_DIR:-${TMPDIR:-/tmp}/dev_tmp_store/${_cloudshell_dep_uid}}/cache"

export NPM_CONFIG_CACHE="$_cloudshell_dep_root/npm"
export YARN_CACHE_FOLDER="$_cloudshell_dep_root/yarn"
export BUN_INSTALL_CACHE_DIR="$_cloudshell_dep_root/bun"

export PIP_CACHE_DIR="$_cloudshell_dep_root/pip"
export UV_CACHE_DIR="$_cloudshell_dep_root/uv"
export POETRY_CACHE_DIR="$_cloudshell_dep_root/poetry"
export PDM_CACHE_DIR="$_cloudshell_dep_root/pdm"

export COMPOSER_CACHE_DIR="$_cloudshell_dep_root/composer"

export GOCACHE="$_cloudshell_dep_root/go-build"
export GOMODCACHE="$_cloudshell_dep_root/go-mod"

export BUNDLE_PATH="$_cloudshell_dep_root/bundle"
export BUNDLE_USER_CACHE="$_cloudshell_dep_root/bundle-cache"

export NUGET_PACKAGES="$_cloudshell_dep_root/nuget-packages"
export DENO_DIR="$_cloudshell_dep_root/deno"
export PUB_CACHE="$_cloudshell_dep_root/dart-pub"
export TF_PLUGIN_CACHE_DIR="$_cloudshell_dep_root/terraform-plugin-cache"
export CCACHE_DIR="$_cloudshell_dep_root/ccache"
mkdir -p "$TF_PLUGIN_CACHE_DIR" 2>/dev/null || true

export PLAYWRIGHT_BROWSERS_PATH="$_cloudshell_dep_root/ms-playwright"
export PUPPETEER_CACHE_DIR="$_cloudshell_dep_root/puppeteer"
export CYPRESS_CACHE_FOLDER="$_cloudshell_dep_root/cypress"

# Keep Docker credentials in ~/.docker/config.json, but place disposable
# Buildx client state on the ephemeral VM. Image layers, build cache,
# containers, and named volumes already live in /var/lib/docker.
export BUILDX_CONFIG="$_cloudshell_dep_root/docker-buildx"
export DOCKER_BUILDKIT=1

unset _cloudshell_dep_root _cloudshell_dep_uid
