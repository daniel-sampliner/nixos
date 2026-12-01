#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

set -eu

declare -A wanted=()
declare -A keep_nars=()

kept_narinfos=0
removed_narinfos=0
removed_nars=0

warn() {
	printf '::warning::prune-nix-cache: %s\n' "$*" >&2
}

keep_set_from_stdin() {
	while IFS= read -r path; do
		if [[ -n $path ]]; then
			wanted["$path"]=1
		fi
	done < <(nix path-info --offline --recursive --stdin || warn "failed to enumerate stdin")
}

repair_ownership() {
	if ! sudo chown -Rc "${USER:?}" "$dir"; then
		warn "ownership repair failed for $dir"
	fi
}

# Pass 1: keep the narinfos whose StorePath is wanted and record the NAR each
# surviving URL names. A survivor with no URL line cannot mark its NAR, so it is
# removed instead of being left broken.
prune_narinfos() {
	local file line store_path url
	local -a doomed=()
	for file in "$dir"/*.narinfo; do
		if [[ ! -f $file ]]; then
			continue
		fi
		store_path=
		url=
		while IFS= read -r line || [[ -n $line ]]; do
			case $line in
			StorePath:\ *)
				store_path=${line#StorePath: }
				;;
			URL:\ *)
				url=${line#URL: }
				;;
			esac
		done <"$file"

		if [[ -n $store_path ]] && [[ -n ${wanted[$store_path]:-} ]]; then
			if [[ -n $url ]]; then
				keep_nars["${url##*/}"]=1
				((++kept_narinfos))
				continue
			fi
			warn "narinfo without a URL line: $file"
		fi
		doomed+=("$file")
		((++removed_narinfos))
	done

	xargs --no-run-if-empty rm -f -- <<<"${doomed[@]}"
}

# Pass 2: a NAR survives iff a surviving narinfo names it, so several narinfos
# sharing one NAR keep it once and an orphaned NAR is removed.
prune_nars() {
	local nar
	local -a doomed=()
	for nar in "$dir"/nar/*.nar; do
		if [[ ! -f $nar ]]; then
			continue
		fi
		if [[ -z ${keep_nars["${nar##*/}"]:-} ]]; then
			doomed+=("$nar")
		fi
	done

	removed_nars=${#doomed[@]}
	xargs --no-run-if-empty rm -f -- <<<"${doomed[@]}"
}

# Pass 3: clean up straggling tmp dirs
prune_tmpdirs() {
	local path
	local -a doomed=()
	for path in "$dir"/tmp* "$dir"/nar/tmp*; do
		if [[ ! -e $path ]]; then
			continue
		fi
		doomed+=("$path")
	done

	xargs --no-run-if-empty rm -rf -- <<<"${doomed[@]}"
}

main() {
	local -r dir=${1:?}
	shift 1

	keep_set_from_stdin

	if [[ ${#wanted[@]} == 0 ]]; then
		warn "empty wanted set; nothing removed from $dir"
		exit 0
	fi

	repair_ownership
	prune_narinfos
	prune_nars
	prune_tmpdirs

	printf 'prune-nix-cache: %s narinfo kept, %s narinfo and %s nar removed from %s\n' \
		"$kept_narinfos" "$removed_narinfos" "$removed_nars" "$dir"
	exit 0
}

main "$@"
