#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#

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
printf '[%s]' "$@" >> "${DOCKER_LOG}"
printf '\n' >> "${DOCKER_LOG}"
case "$1" in
  ps) printf '%s' "${STUB_PS_OUT:-}" ;;
  rm) exit "${STUB_RM_RC:-0}" ;;
  inspect) exit "${STUB_INSPECT_RC:-1}" ;;
esac
EOF
chmod +x "${STUB_BIN}/docker"
export DOCKER_LOG
PATH="${STUB_BIN}:${PATH}"

# shellcheck source=scripts/agent-container.sh
source "${SCRIPT_DIR}/agent-container.sh"

ID1=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
ID2=fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210

list_dir() {
  find "$1" -mindepth 1 -maxdepth 1 -exec basename {} \; | sort | paste -sd' ' -
}

docker_calls() {
  if [ -e "${DOCKER_LOG}" ]; then paste -sd';' "${DOCKER_LOG}"; fi
}

new_case() {
  DIR="${TEST_TMP}/d-$1"
  RUNNER_TEMP="${TEST_TMP}/rt-$1"
  rm -rf "${DIR}" "${RUNNER_TEMP}" "${DOCKER_LOG}"
  mkdir -p "${DIR}" "${RUNNER_TEMP}"
  export RUNNER_TEMP
}

check "E1: the id file lives in the step directory under a fixed name" \
  "${TEST_TMP}/d-e1/agent-container.id" \
  "$(agent_container_id_file "${TEST_TMP}/d-e1")"

check "E2: no directory gives no id file path and a non-zero status" \
  "1|" \
  "$(agent_container_id_file "" || printf '1'; printf '|')"

new_case e3
printf '%s\n' "${ID1}" > "${DIR}/agent-container.id"
touch "${DIR}/keep.txt"
E3_RC=0
stop_agent_container "${DIR}" || E3_RC=$?
check "E3: stop removes the recorded container with its volumes, then the id file, and nothing else" \
  "0|[rm][-f][-v][--][${ID1}]|keep.txt" \
  "${E3_RC}|$(docker_calls)|$(list_dir "${DIR}")"

new_case e4
E4_RC=0
stop_agent_container "${DIR}" || E4_RC=$?
check "E4: stop with no id file exits 0 and never calls docker" \
  "0|" \
  "${E4_RC}|$(docker_calls)"

new_case e5
: > "${DIR}/agent-container.id"
E5_RC=0
stop_agent_container "${DIR}" || E5_RC=$?
check "E5: an empty id file exits 0, never calls docker and is removed" \
  "0||" \
  "${E5_RC}|$(docker_calls)|$(list_dir "${DIR}")"

new_case e6
printf '%s\n' "${ID1}" > "${DIR}/agent-container.id"
E6_RC=0
E6_OUT="$(STUB_RM_RC=1 STUB_INSPECT_RC=1 bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  stop_agent_container "$2"
' _ "${SCRIPT_DIR}/agent-container.sh" "${DIR}" 2>&1)" || E6_RC=$?
check "E6: a failing rm of a container that is already gone exits 0 under -e, silently" \
  "0||" \
  "${E6_RC}|${E6_OUT}|$(list_dir "${DIR}")"

new_case e7
printf '%s\n' "${ID1}" > "${DIR}/agent-container.id"
E7_RC=0
E7_OUT="$(STUB_RM_RC=1 STUB_INSPECT_RC=0 bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  stop_agent_container "$2"
' _ "${SCRIPT_DIR}/agent-container.sh" "${DIR}" 2>&1)" || E7_RC=$?
check "E7: a container that survives rm is reported with a warning and still exits 0" \
  "0|::warning::Could not remove the agent container ${ID1}|[rm][-f][-v][--][${ID1}];[inspect][--][${ID1}]" \
  "${E7_RC}|${E7_OUT}|$(docker_calls)"
check "E7b: the id file is kept when rm fails and the container survives, so the final step can retry" \
  "agent-container.id" \
  "$(list_dir "${DIR}")"

new_case e8
printf '%s\n' "${ID1}" > "${DIR}/agent-container.id"
E8_RC=0
{ stop_agent_container "${DIR}" && stop_agent_container "${DIR}"; } || E8_RC=$?
check "E8: stopping twice exits 0 and calls docker once" \
  "0|[rm][-f][-v][--][${ID1}]" \
  "${E8_RC}|$(docker_calls)"

new_case e9
E9_RC=0
stop_agent_container "" || E9_RC=$?
check "E9: stop with no directory exits 0 and never calls docker" \
  "0|" \
  "${E9_RC}|$(docker_calls)"

for bad in '--all' 0a "${ID1}0" "$(printf '%s' "${ID1}" | tr 'a-f' 'A-F')"; do
  new_case e10
  printf '%s\n' "${bad}" > "${DIR}/agent-container.id"
  stop_agent_container "${DIR}" || true
  check "E10: an id file holding '${bad:0:12}', not a full container id, never reaches docker" \
    "|" \
    "$(docker_calls)|$(list_dir "${DIR}")"
done

new_case e11
mkdir -p "${DIR}/agent-container.id/sub"
E11_RC=0
bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  stop_agent_container "$2"
' _ "${SCRIPT_DIR}/agent-container.sh" "${DIR}" >/dev/null 2>&1 || E11_RC=$?
check "E11: an id file that cannot be removed does not fail the cleanup under -e" \
  "0" \
  "${E11_RC}"

check "L1: the label names the runner and its RUNNER_TEMP" \
  "agp-action.runner=my runner|${TEST_TMP}/rt-l1" \
  "$(RUNNER_NAME='my runner' RUNNER_TEMP="${TEST_TMP}/rt-l1" agent_container_label)"

check "L2: no label without RUNNER_TEMP" \
  "1|" \
  "$( (unset RUNNER_TEMP; agent_container_label) || printf '1'; printf '|')"

new_case l3
L3_RC=0
L3_OUT="$(RUNNER_NAME='my runner' STUB_PS_OUT="${ID1}"$'\n'"${ID2}"$'\n' sweep_stale_agent_containers)" || L3_RC=$?
check "L3: sweep lists by this runner's label as one argument and removes each container found" \
  "0|[ps][-aq][--no-trunc][--filter][label=agp-action.runner=my runner|${RUNNER_TEMP}];[rm][-f][-v][--][${ID1}];[rm][-f][-v][--][${ID2}]" \
  "${L3_RC}|$(docker_calls)"
check "L4: sweep says how many leftover containers it removed" \
  "🧹 Removed 2 leftover AGP container(s) from an earlier job on this runner" \
  "${L3_OUT}"

new_case l5
L5_RC=0
L5_OUT="$(RUNNER_NAME=r1 sweep_stale_agent_containers)" || L5_RC=$?
check "L5: sweep with nothing found exits 0, only lists and prints nothing" \
  "0|[ps][-aq][--no-trunc][--filter][label=agp-action.runner=r1|${RUNNER_TEMP}]|" \
  "${L5_RC}|$(docker_calls)|${L5_OUT}"

new_case l6
L6_RC=0
(unset RUNNER_TEMP; RUNNER_NAME=r1 sweep_stale_agent_containers) || L6_RC=$?
check "L6: sweep with RUNNER_TEMP unset exits 0 and never calls docker" \
  "0|" \
  "${L6_RC}|$(docker_calls)"

new_case l7
L7_RC=0
RUNNER_NAME='' STUB_PS_OUT="${ID1}" sweep_stale_agent_containers >/dev/null || L7_RC=$?
check "L7: sweep with RUNNER_NAME empty exits 0 and never calls docker" \
  "0|" \
  "${L7_RC}|$(docker_calls)"

new_case l8
L8_RC=0
STUB_RM_RC=1 STUB_PS_OUT="${ID1}" RUNNER_NAME=r1 bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  sweep_stale_agent_containers
' _ "${SCRIPT_DIR}/agent-container.sh" >/dev/null 2>&1 || L8_RC=$?
check "L8: a failing docker still exits 0 under -e" \
  "0" \
  "${L8_RC}"

new_case l8b
L8B_OUT="$(STUB_RM_RC=1 STUB_INSPECT_RC=0 STUB_PS_OUT="${ID1}" RUNNER_NAME=r1 sweep_stale_agent_containers)" || true
check "L8b: sweep reports a container it could not remove and does not count it as removed" \
  "::warning::Could not remove the agent container ${ID1}" \
  "${L8B_OUT}"

new_case l9
(cd "${RUNNER_TEMP}" && touch "${ID2}" && RUNNER_NAME=r1 STUB_PS_OUT='* --all' sweep_stale_agent_containers >/dev/null) || true
check "L9: sweep output that is not a container id is never globbed or passed to docker rm" \
  "[ps][-aq][--no-trunc][--filter][label=agp-action.runner=r1|${RUNNER_TEMP}]" \
  "$(docker_calls)"

# shellcheck disable=SC2016 # the pattern matches a literal shell variable
check "G1: docker run records the container id with --cidfile" \
  "1" \
  "$(grep -cE '^[[:space:]]+--cidfile "\$AGENT_CONTAINER_ID_FILE" \\$' "${ACTION_YML}" || true)"

# shellcheck disable=SC2016 # the pattern matches a literal shell variable
check "G2: docker run labels the container with the runner label" \
  "1|1" \
  "$(grep -cE '^[[:space:]]+--label "\$AGENT_CONTAINER_LABEL" \\$' "${ACTION_YML}" || true)|$(grep -cE '^[[:space:]]+AGENT_CONTAINER_LABEL=\$\(agent_container_label\)$' "${ACTION_YML}" || true)"

# shellcheck disable=SC2016 # the pattern matches a literal shell variable
check "G3: the id file lives in the step directory" \
  "1" \
  "$(grep -cE '^[[:space:]]+AGENT_CONTAINER_ID_FILE=\$\(agent_container_id_file "\$STEP_DIR"\)$' "${ACTION_YML}" || true)"

if [ "${fail}" -ne 0 ]; then
  echo "agent-container_test: FAILURES"
  exit 1
fi
echo "agent-container_test: all passed"
