#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#
# Defines functions only; sourced through step-cleanup.sh.

CREDENTIAL_FILE_NAMES=(maven-settings.xml init.gradle npmrc netrc)

render_credential_file() {
  local dir=$1
  local name=$2
  local content=$3
  local known
  for known in "${CREDENTIAL_FILE_NAMES[@]}"; do
    if [ "$known" = "$name" ]; then
      if [ -z "$dir" ]; then
        printf '::error::No directory given for credential file %s\n' "$name" >&2
        return 1
      fi
      local path="${dir}/${name}"
      printf '%s\n' "$content" > "$path" || return 1
      # 644, not 600: the agp user (uid 10000) in the container must read it
      chmod 644 "$path" || return 1
      printf '%s' "$path"
      return 0
    fi
  done
  printf '::error::Unknown credential file name: %s\n' "$name" >&2
  return 1
}

remove_credential_files() {
  local dir=${1:-}
  if [ -z "$dir" ]; then
    return 0
  fi
  local name
  for name in "${CREDENTIAL_FILE_NAMES[@]}"; do
    rm -f -- "${dir}/${name}" 2>/dev/null || true
    if [ -e "${dir}/${name}" ]; then
      printf '::warning::Could not remove credential file %s\n' "${dir}/${name}"
    fi
  done
  return 0
}
