#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#

set -uo pipefail

for _ in $(seq 1 600); do
  if find "${RUNNER_TEMP}" -path '*/agp-action.*/agent-container.id' -size +0 2>/dev/null | grep -q .; then
    for pid in $(pgrep -f "^bash --noprofile --norc -e -o pipefail ${RUNNER_TEMP}/"); do
      script=$(tr '\0' '\n' < "/proc/${pid}/cmdline" | tail -1)
      if grep -q 'trap cleanup_step EXIT' "${script}" 2>/dev/null; then
        kill -KILL "${pid}" && echo "killed ${pid} running ${script}" && touch "${RUNNER_TEMP}/killed"
      fi
    done
    exit 0
  fi
  sleep 0.5
done
echo "no agent container id file appeared"
