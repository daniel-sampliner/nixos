#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

set -eu

CACHE_DIR="${RUNNER_TEMP:?}/nix-store-cache"
CACHE_URL="file://$CACHE_DIR?priority=0&trusted=1"
INPUTS_CACHE_DIR="${RUNNER_TEMP:?}/nix-inputs-cache"
INPUTS_CACHE_URL="file://$INPUTS_CACHE_DIR?priority=10&trusted=1"
GH_CACHE_POST_BUILD_HOOK_DIR="${RUNNER_TEMP:?}/gh-cache-post-build-hook"

mkdir -p "$GH_CACHE_POST_BUILD_HOOK_DIR"

{
	echo "CACHE_DIR=$CACHE_DIR"
	echo "CACHE_URL=$CACHE_URL"
	echo "INPUTS_CACHE_DIR=$INPUTS_CACHE_DIR"
	echo "INPUTS_CACHE_URL=$INPUTS_CACHE_URL"
	echo "GH_CACHE_POST_BUILD_HOOK_DIR=$GH_CACHE_POST_BUILD_HOOK_DIR"
} | tee -a "${GITHUB_ENV:?}"
