#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#
# Defines functions only; sourced through step-cleanup.sh.

agent_container_id_file() {
  if [ -z "${1:-}" ]; then
    return 1
  fi
  printf '%s' "$1/agent-container.id"
}

agent_container_label() {
  if [ -z "${RUNNER_TEMP:-}" ]; then
    return 1
  fi
  printf 'agp-action.runner=%s|%s' "${RUNNER_NAME:-}" "${RUNNER_TEMP}"
}

is_container_id() {
  case $1 in
    '' | *[!0-9a-f]*) return 1 ;;
  esac
  [ "${#1}" -eq 64 ]
}

remove_agent_container() {
  local id=$1
  if docker rm -f -v -- "$id" >/dev/null 2>&1; then
    return 0
  fi
  if docker inspect -- "$id" >/dev/null 2>&1; then
    printf '::warning::Could not remove the agent container %s\n' "$id"
    return 1
  fi
  return 0
}

# Assumes RUNNER_NAME and RUNNER_TEMP name one runner per Docker host, and a runner runs one job at a time.
sweep_stale_agent_containers() {
  if [ -z "${RUNNER_NAME:-}" ] || [ -z "${RUNNER_TEMP:-}" ]; then
    return 0
  fi
  local ids id removed=0
  ids=$(docker ps -aq --no-trunc --filter "label=$(agent_container_label)" 2>/dev/null || true)
  while IFS= read -r id; do
    if is_container_id "$id" && remove_agent_container "$id"; then
      removed=$((removed + 1))
    fi
  done <<<"$ids"
  if [ "$removed" -gt 0 ]; then
    echo "🧹 Removed ${removed} leftover AGP container(s) from an earlier job on this runner"
  fi
  return 0
}

stop_agent_container() {
  local dir=${1:-}
  if [ -z "$dir" ]; then
    return 0
  fi
  local id_file id
  id_file=$(agent_container_id_file "$dir")
  id=$(cat -- "$id_file" 2>/dev/null || true)
  if is_container_id "$id"; then
    # Keep the id file when the container survives, so the final step can retry.
    remove_agent_container "$id" || return 0
  fi
  rm -f -- "$id_file" 2>/dev/null || true
  return 0
}
