#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#
# Sourced by action.yml and credential-files_test.sh; defines functions only.

CREDENTIAL_FILE_NAMES=(maven-settings.xml init.gradle npmrc netrc)

render_credential_file() {
  local name=$1
  local content=$2
  local known
  for known in "${CREDENTIAL_FILE_NAMES[@]}"; do
    if [ "$known" = "$name" ]; then
      local path="${RUNNER_TEMP}/${name}"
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
  if [ -z "${RUNNER_TEMP:-}" ]; then
    return 0
  fi
  local name
  for name in "${CREDENTIAL_FILE_NAMES[@]}"; do
    rm -f "${RUNNER_TEMP}/${name}"
  done
}
