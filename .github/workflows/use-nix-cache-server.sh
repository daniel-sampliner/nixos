#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

set -eu

: "${GH_CACHE_POST_BUILD_HOOK_DIR:?}"

post_build_hook=$GH_CACHE_POST_BUILD_HOOK_DIR/post-build-hook.sh
# shellcheck disable=SC2016
envsubst '$GH_CACHE_POST_BUILD_HOOK_DIR' \
	<"${GITHUB_WORKSPACE:?}/.github/workflows/post-build-hook.sh" \
	>"$post_build_hook"
chmod a+x "$post_build_hook"

nix_conf=$GH_CACHE_POST_BUILD_HOOK_DIR/nix.conf
{
	echo "post-build-hook = $post_build_hook"
	echo "extra-substituters = ${CACHE_URL:?}"
} | tee -a "$nix_conf"

user_conf=${NIX_USER_CONF_FILES:-${XDG_CONFIG_HOME:-$HOME/.config}/nix/nix.conf}
NIX_USER_CONF_FILES="$nix_conf:$user_conf"

echo "NIX_USER_CONF_FILES=$NIX_USER_CONF_FILES" | tee -a "${GITHUB_ENV:?}"
