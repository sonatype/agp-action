#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#
# step-cleanup_test.sh — tests for scripts/step-cleanup.sh with a stub docker that records its
# arguments, plus drift checks on action.yml (group H) because the wiring lives there.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ACTION_YML="${SCRIPT_DIR}/../action.yml"
STEP_CLEANUP="${SCRIPT_DIR}/step-cleanup.sh"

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
EOF
chmod +x "${STUB_BIN}/docker"
export DOCKER_LOG
PATH="${STUB_BIN}:${PATH}"

# shellcheck source=scripts/step-cleanup.sh
source "${STEP_CLEANUP}"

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
  unset STEP_MARKER || true
}

wait_for_file() {
  local marker="$1" tries=0
  while [ ! -e "${marker}" ] && [ "${tries}" -lt 50 ]; do
    sleep 0.1
    tries=$((tries + 1))
  done
  [ -e "${marker}" ]
}

render_all() {
  render_credential_file maven-settings.xml s >/dev/null || true
  render_credential_file init.gradle g >/dev/null || true
  render_credential_file npmrc n >/dev/null || true
  render_credential_file netrc t >/dev/null || true
}

new_case h1
claim_step
check "H1: claim_step creates a marker named after the step's pid in RUNNER_TEMP" \
  "agp-step.$$" \
  "$(list_dir "${RUNNER_TEMP}")"

new_case h2
claim_step
render_all
printf '%s\n' cid-own > "$(agent_container_id_file)"
touch "${RUNNER_TEMP}/keep.txt"
H2_RC=0
cleanup_step || H2_RC=$?
check "H2: cleanup_step of a live step stops its container and removes its files and marker" \
  "0|rm -f -- cid-own|keep.txt" \
  "${H2_RC}|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")"

new_case h3
claim_step
render_all
printf '%s\n' cid-old > "$(agent_container_id_file)"
rm -f "${RUNNER_TEMP}"/*
render_all
printf '%s\n' cid-next > "$(agent_container_id_file)"
H3_RC=0
cleanup_step || H3_RC=$?
check "H3: a step whose marker is gone leaves the next job's container and files alone" \
  "0||agent-container.id init.gradle maven-settings.xml netrc npmrc|cid-next" \
  "${H3_RC}|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")|$(cat "$(agent_container_id_file)")"

new_case h4
render_all
H4_RC=0
cleanup_step || H4_RC=$?
check "H4: cleanup_step before claim_step exits 0 and touches nothing" \
  "0||init.gradle maven-settings.xml netrc npmrc" \
  "${H4_RC}|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")"

new_case h5
claim_step
STEP_MARKER="${RUNNER_TEMP}/agp-step.99999"
: > "${STEP_MARKER}"
render_all
printf '%s\n' cid-left > "$(agent_container_id_file)"
touch "${RUNNER_TEMP}/keep.txt"
H5_RC=0
cleanup_job || H5_RC=$?
check "H5: cleanup_job stops the container and removes the files and every step marker" \
  "0|rm -f -- cid-left|keep.txt" \
  "${H5_RC}|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")"

new_case h6
H6_RC=0
cleanup_job || H6_RC=$?
check "H6: cleanup_job with nothing started exits 0 and never calls docker" \
  "0|" \
  "${H6_RC}|$(docker_calls)"

H7_RC=0
(unset RUNNER_TEMP; cleanup_job) || H7_RC=$?
check "H7: cleanup_job with RUNNER_TEMP unset exits 0 and never calls docker" \
  "0|" \
  "${H7_RC}|$(docker_calls)"

# shellcheck disable=SC2016 # the child script expands $1 and $2 in its own shell
STEP_CHILD='
  source "$1"
  claim_step
  trap cleanup_step EXIT
  render_credential_file maven-settings.xml s >/dev/null
  render_credential_file netrc t >/dev/null
  printf "%s\n" cid-step > "$(agent_container_id_file)"
  touch "${CHILD_READY}"
  while [ ! -e "${CHILD_GATE:-/nonexistent}" ]; do sleep 0.1; done
'

spawn_step() {
  local name="$1" gate="${2:-}"
  RUNNER_TEMP="${TEST_TMP}/rt-${name}"
  rm -rf "${RUNNER_TEMP}" "${DOCKER_LOG}" "${TEST_TMP}/ready-${name}"
  mkdir -p "${RUNNER_TEMP}"
  export RUNNER_TEMP
  CHILD_READY="${TEST_TMP}/ready-${name}" CHILD_GATE="${gate}" \
    bash --noprofile --norc -e -o pipefail -c "${STEP_CHILD}" _ "${STEP_CLEANUP}" >/dev/null 2>&1 &
  SPAWN_PID=$!
  SPAWN_STATE=timeout
  if wait_for_file "${TEST_TMP}/ready-${name}"; then
    SPAWN_STATE=ready
  fi
}

spawn_step i1
if [ "${SPAWN_STATE}" = ready ]; then kill -TERM "${SPAWN_PID}" 2>/dev/null || true; fi
wait "${SPAWN_PID}" 2>/dev/null || true
check "I1: SIGTERM of the step shell stops the container and removes the files" \
  "ready|rm -f -- cid-step|" \
  "${SPAWN_STATE}|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")"

spawn_step i2
if [ "${SPAWN_STATE}" = ready ]; then kill -KILL "${SPAWN_PID}" 2>/dev/null || true; fi
wait "${SPAWN_PID}" 2>/dev/null || true
I2_BEFORE="${SPAWN_STATE}|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")"
bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  cleanup_job
' _ "${STEP_CLEANUP}" >/dev/null 2>&1 || true
check "I2: SIGKILL leaves everything, then the final step cleans it all up" \
  "ready||agent-container.id agp-step.PID maven-settings.xml netrc|rm -f -- cid-step|" \
  "$(printf '%s' "${I2_BEFORE}" | sed "s/agp-step\\.${SPAWN_PID}/agp-step.PID/")|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")"

GATE="${TEST_TMP}/gate-i3"
rm -f "${GATE}"
spawn_step i3 "${GATE}"
I3_PID="${SPAWN_PID}"
I3_STATE="${SPAWN_STATE}"
rm -f "${RUNNER_TEMP}"/*
render_all
printf '%s\n' cid-next > "$(agent_container_id_file)"
touch "${GATE}"
wait "${I3_PID}" 2>/dev/null || true
check "I3: a step that outlives a killed runner leaves the next job's container and files alone" \
  "ready||agent-container.id init.gradle maven-settings.xml netrc npmrc|cid-next" \
  "${I3_STATE}|$(docker_calls)|$(list_dir "${RUNNER_TEMP}")|$(cat "$(agent_container_id_file)")"

# shellcheck disable=SC2016 # the pattern matches the literal trap line
check "H8: action.yml has one trap, cleanup_step, and one claim_step before it" \
  "1|1|ok" \
  "$(grep -vE '^[[:space:]]*#' "${ACTION_YML}" | grep -cE '^[[:space:]]+trap ' || true)|$(grep -cE '^[[:space:]]+trap cleanup_step EXIT$' "${ACTION_YML}" || true)|$(
    awk '/^[[:space:]]+claim_step$/ { c = NR } /^[[:space:]]+trap cleanup_step EXIT$/ { t = NR }
         END { print (c && t && c < t) ? "ok" : "order" }' "${ACTION_YML}")"

if [ "${fail}" -ne 0 ]; then
  echo "step-cleanup_test: FAILURES"
  exit 1
fi
echo "step-cleanup_test: all passed"
