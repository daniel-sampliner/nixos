#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

[[ -n ${OUT_PATHS:-} ]] || exit 0

socket=$GH_CACHE_POST_BUILD_HOOK_DIR/socket
cachix_hook=${CACHIX_POST_BUILD_HOOK}

read -r -a out_paths <<<"$OUT_PATHS"
out_paths=("${out_paths[@]/#/localhost}")

if [[ -S $socket ]]; then
	curl \
		--max-time 5 \
		--parallel \
		--request PUT \
		--show-error \
		--silent \
		--unix-socket "$socket" \
		--write-out '%{http_code}\t%{method}\t%{url.path}\n' \
		"${out_paths[@]}" || echo "post-build-hook: local cache push failed" >&2
else
	echo "post-build-hook: local cache socket missing; skipped" >&2
fi

if [[ -x $cachix_hook ]]; then
	bash "$cachix_hook" || echo "post-build-hook: cachix push failed" >&2
else
	echo "post-build-hook: no cachix hook; skipped" >&2
fi

exit 0
