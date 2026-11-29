#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

socket=${GH_CACHE_POST_BUILD_HOOK_DIR:-}/socket
[[ -S $socket ]] || exit 0

curl \
	--fail \
	--include \
	--max-time 5 \
	--request POST \
	--unix-socket "$socket" \
	localhost/shutdown
