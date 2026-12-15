#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#
# agent-container_test.sh — unit tests for scripts/agent-container.sh with a stub docker that
# records its arguments, plus drift checks on action.yml (group G).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ACTION_YML="${SCRIPT_DIR}/../action.yml"

fail=0
check() {
  local desc="$1" expected="$2" actual="$3"
  if [ "${expected}" = "${actual}" ]; then
    echo "PASS - ${desc}"
  else
    echo "FAIL - ${desc}"
    echo "  expected: [${expected}]"
    echo "  actual:   [${actual}]"
    fail=1
  fi
}

TEST_TMP="$(mktemp -d)"
trap 'rm -rf "${TEST_TMP}"' EXIT

STUB_BIN="${TEST_TMP}/stubbin"
DOCKER_LOG="${TEST_TMP}/docker.log"
mkdir -p "${STUB_BIN}"
cat > "${STUB_BIN}/docker" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${DOCKER_LOG}"
if [ "$1" = ps ]; then printf '%s' "${STUB_PS_OUT:-}"; fi
exit "${STUB_DOCKER_RC:-0}"
EOF
chmod +x "${STUB_BIN}/docker"
export DOCKER_LOG
PATH="${STUB_BIN}:${PATH}"

# shellcheck source=scripts/agent-container.sh
source "${SCRIPT_DIR}/agent-container.sh"

list_dir() {
  find "$1" -mindepth 1 -maxdepth 1 -exec basename {} \; | sort | paste -sd' ' -
}

docker_calls() {
  if [ -e "${DOCKER_LOG}" ]; then paste -sd'|' "${DOCKER_LOG}"; fi
}

new_case() {
  RUNNER_TEMP="${TEST_TMP}/rt-$1"
  rm -rf "${RUNNER_TEMP}" "${DOCKER_LOG}"
  mkdir -p "${RUNNER_TEMP}"
  export RUNNER_TEMP
}

check "E1: the id file lives in RUNNER_TEMP under a fixed name" \
  "${TEST_TMP}/rt-e1/agent-container.id" \
  "$(RUNNER_TEMP="${TEST_TMP}/rt-e1" agent_container_id_file)"

new_case e2
printf '%s\n' cid123 > "${RUNNER_TEMP}/agent-container.id"
touch "${RUNNER_TEMP}/keep.txt"
E2_RC=0
stop_agent_container || E2_RC=$?
check "E2: stop removes the recorded container, then the id file, and nothing else" \
  "0|rm -f -- cid123|keep.txt" \
  "${E2_RC}|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")"

new_case e3
E3_RC=0
stop_agent_container || E3_RC=$?
check "E3: stop with no id file exits 0 and never calls docker" \
  "0|" \
  "${E3_RC}|$(docker_calls)"

new_case e4
: > "${RUNNER_TEMP}/agent-container.id"
E4_RC=0
stop_agent_container || E4_RC=$?
check "E4: an empty id file exits 0, never calls docker and is removed" \
  "0||" \
  "${E4_RC}|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")"

new_case e5
printf '%s\n' cid123 > "${RUNNER_TEMP}/agent-container.id"
E5_RC=0
STUB_DOCKER_RC=1 bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  stop_agent_container
' _ "${SCRIPT_DIR}/agent-container.sh" >/dev/null 2>&1 || E5_RC=$?
check "E5: a failing docker rm still exits 0 and removes the id file" \
  "0|rm -f -- cid123|" \
  "${E5_RC}|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")"

new_case e6
printf '%s\n' cid123 > "${RUNNER_TEMP}/agent-container.id"
E6_RC=0
{ stop_agent_container && stop_agent_container; } || E6_RC=$?
check "E6: stopping twice exits 0 and calls docker once" \
  "0|rm -f -- cid123" \
  "${E6_RC}|$(docker_calls)"

new_case e7
E7_RC=0
(unset RUNNER_TEMP; stop_agent_container) || E7_RC=$?
check "E7: stop with RUNNER_TEMP unset exits 0 and never calls docker" \
  "0|" \
  "${E7_RC}|$(docker_calls)"

new_case e8
printf '%s\n' 'cid with space' > "${RUNNER_TEMP}/agent-container.id"
stop_agent_container || true
check "E8: the id is passed as one argument after --" \
  "rm -f -- cid with space" \
  "$(docker_calls)"

check "L1: the label names the runner and its RUNNER_TEMP" \
  "agp-action.runner=r1|${TEST_TMP}/rt-l1" \
  "$(RUNNER_NAME=r1 RUNNER_TEMP="${TEST_TMP}/rt-l1" agent_container_label)"

new_case l2
L2_RC=0
RUNNER_NAME=r1 STUB_PS_OUT=$'c1\nc2\n' sweep_stale_agent_containers || L2_RC=$?
check "L2: sweep lists by this runner's label and removes each container found" \
  "0|ps -aq --filter label=agp-action.runner=r1|${RUNNER_TEMP}|rm -f -- c1|rm -f -- c2" \
  "${L2_RC}|$(docker_calls)"

new_case l3
L3_RC=0
RUNNER_NAME=r1 sweep_stale_agent_containers || L3_RC=$?
check "L3: sweep with nothing found exits 0 and only lists" \
  "0|ps -aq --filter label=agp-action.runner=r1|${RUNNER_TEMP}" \
  "${L3_RC}|$(docker_calls)"

new_case l4
L4_RC=0
(unset RUNNER_TEMP; sweep_stale_agent_containers) || L4_RC=$?
check "L4: sweep with RUNNER_TEMP unset exits 0 and never calls docker" \
  "0|" \
  "${L4_RC}|$(docker_calls)"

new_case l5
L5_RC=0
STUB_DOCKER_RC=1 STUB_PS_OUT=c1 bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  sweep_stale_agent_containers
' _ "${SCRIPT_DIR}/agent-container.sh" >/dev/null 2>&1 || L5_RC=$?
check "L5: a failing docker still exits 0 under -e" \
  "0" \
  "${L5_RC}"

# shellcheck disable=SC2016 # the pattern matches a literal command substitution
check "G3: docker run labels the container with agent_container_label" \
  "1" \
  "$(grep -cE '^[[:space:]]+--label "\$\(agent_container_label\)" \\$' "${ACTION_YML}" || true)"

# shellcheck disable=SC2016 # the pattern matches a literal function name
check "G4: the step sweeps stale containers after it installs the trap" \
  "ok" \
  "$(awk '/^[[:space:]]+trap cleanup_step EXIT$/ { t = NR } /^[[:space:]]+sweep_stale_agent_containers$/ { w = NR } END { print (t && w && t < w) ? "ok" : "order" }' "${ACTION_YML}")"

# shellcheck disable=SC2016 # the pattern matches a literal shell variable
check "G1: docker run records the container id with --cidfile" \
  "1" \
  "$(grep -cE '^[[:space:]]+--cidfile "\$AGENT_CONTAINER_ID_FILE" \\$' "${ACTION_YML}" || true)"

# shellcheck disable=SC2016 # the pattern matches a literal shell variable
check "G2: a stale id file is removed before docker run, which refuses an existing one" \
  "1" \
  "$(grep -cE '^[[:space:]]+rm -f "\$AGENT_CONTAINER_ID_FILE"$' "${ACTION_YML}" || true)"

if [ "${fail}" -ne 0 ]; then
  echo "agent-container_test: FAILURES"
  exit 1
fi
echo "agent-container_test: all passed"
