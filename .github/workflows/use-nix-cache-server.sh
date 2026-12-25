#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

set -eu

cachix_post_build_hook=
if [[ ${CACHIX_PUSH:-} == true && -n ${NIX_USER_CONF_FILES:-} ]]; then
	# cachix-action v18 saves the daemon dir in action state only. It still
	# prepends its own nix.conf to NIX_USER_CONF_FILES.
	cachix_post_build_hook=${NIX_USER_CONF_FILES%%:*}
	cachix_post_build_hook=${cachix_post_build_hook%/*}/post-build-hook.sh
fi
export CACHIX_POST_BUILD_HOOK=$cachix_post_build_hook

post_build_hook=${GH_CACHE_POST_BUILD_HOOK_DIR:?}/post-build-hook.sh

# shellcheck disable=SC2016
envsubst '$GH_CACHE_POST_BUILD_HOOK_DIR $CACHIX_POST_BUILD_HOOK' \
	<"${GITHUB_WORKSPACE:?}/.github/workflows/post-build-hook.sh" \
	>"$post_build_hook"
chmod a+x "$post_build_hook"

nix_conf=$GH_CACHE_POST_BUILD_HOOK_DIR/nix.conf
{
	echo "post-build-hook = $post_build_hook"
	echo "extra-substituters = ${CACHE_URL:?} ${INPUTS_CACHE_URL:?}"
} | tee -a "$nix_conf"

user_conf=${NIX_USER_CONF_FILES:-${XDG_CONFIG_HOME:-$HOME/.config}/nix/nix.conf}
NIX_USER_CONF_FILES="$nix_conf:$user_conf"

echo "NIX_USER_CONF_FILES=$NIX_USER_CONF_FILES" | tee -a "${GITHUB_ENV:?}"
