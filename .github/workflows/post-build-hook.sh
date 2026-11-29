#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

[[ -n ${OUT_PATHS:-} ]] || exit 0
socket=$GH_CACHE_POST_BUILD_HOOK_DIR/socket
[[ -S $socket ]] || exit 0

read -r -a out_paths <<<"$OUT_PATHS"
out_paths=("${out_paths[@]/#/localhost}")

curl \
	--max-time 5 \
	--parallel \
	--unix-socket "$socket" \
	"${out_paths[@]}"
