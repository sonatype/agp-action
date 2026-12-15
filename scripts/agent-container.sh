#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#
# Sourced by action.yml and agent-container_test.sh; defines functions only.

AGENT_CONTAINER_ID_FILE_NAME=agent-container.id

agent_container_id_file() {
  printf '%s' "${RUNNER_TEMP}/${AGENT_CONTAINER_ID_FILE_NAME}"
}

agent_container_label() {
  printf 'agp-action.runner=%s|%s' "${RUNNER_NAME:-}" "${RUNNER_TEMP}"
}

# A runner runs one job at a time, so any labelled container still present when a job starts is left over.
sweep_stale_agent_containers() {
  if [ -z "${RUNNER_TEMP:-}" ]; then
    return 0
  fi
  local ids id
  ids=$(docker ps -aq --filter "label=$(agent_container_label)" 2>/dev/null || true)
  for id in $ids; do
    docker rm -f -- "$id" >/dev/null 2>&1 || true
  done
  return 0
}

stop_agent_container() {
  if [ -z "${RUNNER_TEMP:-}" ]; then
    return 0
  fi
  local id_file id
  id_file=$(agent_container_id_file)
  id=$(cat "$id_file" 2>/dev/null || true)
  if [ -n "$id" ]; then
    docker rm -f -- "$id" >/dev/null 2>&1 || true
  fi
  rm -f "$id_file"
  return 0
}
