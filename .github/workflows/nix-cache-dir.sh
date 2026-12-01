#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

set -eu

if [ "$#" -eq 0 ]; then
	set -- "${CACHE_DIR:?}"
fi

for dir in "$@"; do
	mkdir -p "$dir/nar"
done
sudo chown -Rc "${USER:?}" "$@"
