#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#
# Sourced by action.yml and step-cleanup_test.sh; defines functions only.

STEP_CLEANUP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/credential-files.sh
source "${STEP_CLEANUP_DIR}/credential-files.sh"
# shellcheck source=scripts/agent-container.sh
source "${STEP_CLEANUP_DIR}/agent-container.sh"

STEP_MARKER_PREFIX=agp-step

claim_step() {
  STEP_MARKER="${RUNNER_TEMP}/${STEP_MARKER_PREFIX}.$$"
  : > "$STEP_MARKER" || return 1
}

# A step that outlives a killed runner finds its marker gone once the next job empties RUNNER_TEMP.
cleanup_step() {
  if [ -z "${STEP_MARKER:-}" ] || [ ! -e "$STEP_MARKER" ]; then
    return 0
  fi
  stop_agent_container
  remove_credential_files
  rm -f "$STEP_MARKER"
  return 0
}

cleanup_job() {
  stop_agent_container
  remove_credential_files
  if [ -n "${RUNNER_TEMP:-}" ]; then
    rm -f "${RUNNER_TEMP}/${STEP_MARKER_PREFIX}".*
  fi
  return 0
}
