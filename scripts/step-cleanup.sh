#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#
# Defines functions only; sourced by action.yml.

STEP_CLEANUP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/credential-files.sh
source "${STEP_CLEANUP_DIR}/credential-files.sh"
# shellcheck source=scripts/agent-container.sh
source "${STEP_CLEANUP_DIR}/agent-container.sh"

STEP_DIR_PREFIX=agp-action

claim_step() {
  if [ -z "${RUNNER_TEMP:-}" ]; then
    echo "::error::RUNNER_TEMP is not set" >&2
    return 1
  fi
  if [[ "$RUNNER_TEMP" == *","* ]]; then
    echo "::error::RUNNER_TEMP must not contain a comma; --mount parses a comma-separated list and would reject the bind path" >&2
    return 1
  fi
  STEP_DIR=$(mktemp -d "${RUNNER_TEMP}/${STEP_DIR_PREFIX}.XXXXXXXX") || return 1
}

clean_step_dir() {
  local dir=$1
  remove_credential_files "$dir"
  stop_agent_container "$dir"
  rmdir -- "$dir" 2>/dev/null || true
  return 0
}

cleanup_step() {
  if [ -z "${STEP_DIR:-}" ]; then
    return 0
  fi
  clean_step_dir "$STEP_DIR"
}

cleanup_job() {
  if [ -z "${RUNNER_TEMP:-}" ]; then
    return 0
  fi
  local dir
  for dir in "${RUNNER_TEMP}/${STEP_DIR_PREFIX}".*; do
    if [ -d "$dir" ] && [ ! -L "$dir" ]; then
      echo "🧹 Removing credential files and agent container left by ${dir##*/}"
      clean_step_dir "$dir"
    fi
  done
  return 0
}
