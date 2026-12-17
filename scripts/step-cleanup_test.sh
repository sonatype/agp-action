#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#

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
printf '[%s]' "$@" >> "${DOCKER_LOG}"
printf '\n' >> "${DOCKER_LOG}"
case "$1" in
  rm) exit "${STUB_RM_RC:-0}" ;;
  inspect) exit 1 ;;
esac
EOF
chmod +x "${STUB_BIN}/docker"
export DOCKER_LOG
PATH="${STUB_BIN}:${PATH}"

# shellcheck source=scripts/step-cleanup.sh
source "${STEP_CLEANUP}"

OWN_ID=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
NEXT_ID=fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210
LEFT_ID=00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff

list_dir() {
  find "$1" -mindepth 1 -maxdepth 1 -exec basename {} \; | sort | paste -sd' ' -
}

list_tree() {
  (cd "$1" && find . -mindepth 1 | sed 's|^\./||; s|agp-action\.[A-Za-z0-9]*|agp-action.X|' | sort | paste -sd' ' -)
}

docker_calls() {
  if [ -e "${DOCKER_LOG}" ]; then paste -sd';' "${DOCKER_LOG}"; fi
}

new_case() {
  RUNNER_TEMP="${TEST_TMP}/rt-$1"
  rm -rf "${RUNNER_TEMP}" "${DOCKER_LOG}"
  mkdir -p "${RUNNER_TEMP}"
  export RUNNER_TEMP
  unset STEP_DIR || true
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
  render_credential_file "$1" maven-settings.xml s >/dev/null || true
  render_credential_file "$1" init.gradle g >/dev/null || true
  render_credential_file "$1" npmrc n >/dev/null || true
  render_credential_file "$1" netrc t >/dev/null || true
}

user_files() {
  printf 'user\n' | tee "${RUNNER_TEMP}/maven-settings.xml" "${RUNNER_TEMP}/init.gradle" \
    "${RUNNER_TEMP}/npmrc" "${RUNNER_TEMP}/netrc" >/dev/null
}

new_case h1
claim_step
H1_FIRST="${STEP_DIR}"
claim_step
check "H1: claim_step makes a new private directory in RUNNER_TEMP each time" \
  "agp-action.X agp-action.X|yes|yes" \
  "$(list_tree "${RUNNER_TEMP}")|$([ "${H1_FIRST}" != "${STEP_DIR}" ] && echo yes || echo no)|$([ -d "${STEP_DIR}" ] && echo yes || echo no)"

check "H2: claim_step without RUNNER_TEMP fails" \
  "1" \
  "$( (unset RUNNER_TEMP; claim_step) 2>/dev/null || printf '1')"
# shellcheck disable=SC2016 # the child shell expands $1
check "H2b: claim_step with a comma in RUNNER_TEMP fails" \
  "1" \
  "$(env RUNNER_TEMP="/tmp/a,b" bash --noprofile --norc -c 'unset STEP_DIR; source "$1"; claim_step' _ "${STEP_CLEANUP}" 2>/dev/null || printf '1')"

new_case h3
user_files
claim_step
render_all "${STEP_DIR}"
printf '%s\n' "${OWN_ID}" > "$(agent_container_id_file "${STEP_DIR}")"
H3_RC=0
cleanup_step || H3_RC=$?
check "H3: cleanup_step removes its container, its files and its directory, and leaves same-named user files" \
  "0|[rm][-f][-v][--][${OWN_ID}]|init.gradle maven-settings.xml netrc npmrc|user" \
  "${H3_RC}|$(docker_calls)|$(list_tree "${RUNNER_TEMP}")|$(cat "${RUNNER_TEMP}/netrc")"

new_case h4
claim_step
OLD_DIR="${STEP_DIR}"
rm -rf "${RUNNER_TEMP:?}"/*
claim_step
NEXT_DIR="${STEP_DIR}"
render_all "${NEXT_DIR}"
printf '%s\n' "${NEXT_ID}" > "$(agent_container_id_file "${NEXT_DIR}")"
STEP_DIR="${OLD_DIR}"
H4_RC=0
cleanup_step || H4_RC=$?
check "H4: a step whose directory was emptied by the next job never touches that job's directory" \
  "0||agent-container.id init.gradle maven-settings.xml netrc npmrc" \
  "${H4_RC}|$(docker_calls)|$(list_dir "${NEXT_DIR}")"

new_case h5
user_files
H5_RC=0
cleanup_step || H5_RC=$?
check "H5: cleanup_step before claim_step exits 0 and touches nothing" \
  "0||init.gradle maven-settings.xml netrc npmrc" \
  "${H5_RC}|$(docker_calls)|$(list_tree "${RUNNER_TEMP}")"

new_case h6
user_files
claim_step
render_all "${STEP_DIR}"
printf '%s\n' "${LEFT_ID}" > "$(agent_container_id_file "${STEP_DIR}")"
claim_step
render_all "${STEP_DIR}"
touch "${RUNNER_TEMP}/keep.txt"
H6_RC=0
H6_OUT="$(cleanup_job)" || H6_RC=$?
check "H6: cleanup_job cleans every step directory and leaves the user's files and other files alone" \
  "0|[rm][-f][-v][--][${LEFT_ID}]|init.gradle keep.txt maven-settings.xml netrc npmrc" \
  "${H6_RC}|$(docker_calls)|$(list_tree "${RUNNER_TEMP}")"
check "H6b: cleanup_job logs each leftover step directory it cleans" \
  "2" \
  "$(printf '%s\n' "${H6_OUT}" | grep -c '^🧹 Removing credential files and agent container left by agp-action\.' || true)"

new_case h7
H7_RC=0
H7_OUT="$(cleanup_job)" || H7_RC=$?
check "H7: cleanup_job with nothing started exits 0, never calls docker and prints nothing" \
  "0||" \
  "${H7_RC}|$(docker_calls)|${H7_OUT}"

H8_RC=0
(unset RUNNER_TEMP; cleanup_job) || H8_RC=$?
check "H8: cleanup_job with RUNNER_TEMP unset exits 0 and never calls docker" \
  "0|" \
  "${H8_RC}|$(docker_calls)"

new_case h9
mkdir -p "${TEST_TMP}/elsewhere"
touch "${TEST_TMP}/elsewhere/netrc"
ln -s "${TEST_TMP}/elsewhere" "${RUNNER_TEMP}/agp-action.link"
cleanup_job
check "H9: cleanup_job does not follow a symlink that looks like a step directory" \
  "netrc" \
  "$(list_dir "${TEST_TMP}/elsewhere")"

# shellcheck disable=SC2016 # the child script expands $1 in its own shell
STEP_CHILD='
  source "$1"
  claim_step
  trap cleanup_step EXIT
  render_credential_file "$STEP_DIR" maven-settings.xml s >/dev/null
  render_credential_file "$STEP_DIR" netrc t >/dev/null
  printf "%s\n" "$OWN_ID" > "$(agent_container_id_file "$STEP_DIR")"
  touch "${CHILD_READY}"
  if [ -n "${CHILD_LONG:-}" ]; then sleep "${CHILD_LONG}"; fi
  while [ ! -e "${CHILD_GATE:-/nonexistent}" ]; do sleep 0.1; done
  exit "${CHILD_EXIT:-0}"
'

spawn_step() {
  local name="$1" gate="${2:-}" long="${3:-}"
  RUNNER_TEMP="${TEST_TMP}/rt-${name}"
  rm -rf "${RUNNER_TEMP}" "${DOCKER_LOG}" "${TEST_TMP}/ready-${name}"
  mkdir -p "${RUNNER_TEMP}"
  export RUNNER_TEMP
  OWN_ID="${OWN_ID}" CHILD_READY="${TEST_TMP}/ready-${name}" CHILD_GATE="${gate}" CHILD_LONG="${long}" \
    bash --noprofile --norc -e -o pipefail -c "${STEP_CHILD}" _ "${STEP_CLEANUP}" >/dev/null 2>&1 &
  SPAWN_PID=$!
  SPAWN_STATE=timeout
  if wait_for_file "${TEST_TMP}/ready-${name}"; then
    SPAWN_STATE=ready
  fi
}

cleaned_within() {
  local seconds="$1" tries=0
  while [ -n "$(list_tree "${RUNNER_TEMP}")" ] && [ "${tries}" -lt $((seconds * 10)) ]; do
    sleep 0.1
    tries=$((tries + 1))
  done
  if [ -z "$(list_tree "${RUNNER_TEMP}")" ]; then echo yes; else echo no; fi
}

spawn_step i1 "" 3
if [ "${SPAWN_STATE}" = ready ]; then sleep 0.3; kill -TERM "${SPAWN_PID}" 2>/dev/null || true; fi
I1_CLEAN="$(cleaned_within 2)"
{ wait "${SPAWN_PID}"; } 2>/dev/null || true
check "I1: SIGTERM during a 3-second foreground command runs the cleanup within 2 seconds" \
  "ready|yes|[rm][-f][-v][--][${OWN_ID}]" \
  "${SPAWN_STATE}|${I1_CLEAN}|$(docker_calls)"

spawn_step i1b "" 3
if [ "${SPAWN_STATE}" = ready ]; then sleep 0.3; kill -INT "${SPAWN_PID}" 2>/dev/null || true; fi
sleep 0.5
if [ "${SPAWN_STATE}" = ready ]; then kill -TERM "${SPAWN_PID}" 2>/dev/null || true; fi
I1B_CLEAN="$(cleaned_within 2)"
{ wait "${SPAWN_PID}"; } 2>/dev/null || true
check "I1b: the runner's SIGINT then SIGTERM during a 3-second foreground command runs the cleanup" \
  "ready|yes|[rm][-f][-v][--][${OWN_ID}]" \
  "${SPAWN_STATE}|${I1B_CLEAN}|$(docker_calls)"

spawn_step i2
if [ "${SPAWN_STATE}" = ready ]; then kill -KILL "${SPAWN_PID}" 2>/dev/null || true; fi
wait "${SPAWN_PID}" 2>/dev/null || true
I2_BEFORE="${SPAWN_STATE}|$(docker_calls)|$(list_tree "${RUNNER_TEMP}")"
bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  cleanup_job
' _ "${STEP_CLEANUP}" >/dev/null 2>&1 || true
check "I2: SIGKILL leaves everything, then the final step cleans it all up" \
  "ready||agp-action.X agp-action.X/agent-container.id agp-action.X/maven-settings.xml agp-action.X/netrc|[rm][-f][-v][--][${OWN_ID}]|" \
  "${I2_BEFORE}|$(docker_calls)|$(list_tree "${RUNNER_TEMP}")"

GATE="${TEST_TMP}/gate-i3"
rm -f "${GATE}"
spawn_step i3 "${GATE}"
I3_PID="${SPAWN_PID}"
I3_STATE="${SPAWN_STATE}"
rm -rf "${RUNNER_TEMP:?}"/*
claim_step
render_all "${STEP_DIR}"
printf '%s\n' "${NEXT_ID}" > "$(agent_container_id_file "${STEP_DIR}")"
touch "${GATE}"
wait "${I3_PID}" 2>/dev/null || true
check "I3: a step that outlives a killed runner never touches the next job's directory" \
  "ready||agent-container.id init.gradle maven-settings.xml netrc npmrc|${NEXT_ID}" \
  "${I3_STATE}|$(docker_calls)|$(list_dir "${STEP_DIR}")|$(cat "$(agent_container_id_file "${STEP_DIR}")")"

for code in 0 7; do
  GATE="${TEST_TMP}/gate-i4-${code}"
  touch "${GATE}"
  RUNNER_TEMP="${TEST_TMP}/rt-i4-${code}"
  rm -rf "${RUNNER_TEMP}"; mkdir -p "${RUNNER_TEMP}"
  I4_RC=0
  STUB_RM_RC=1 OWN_ID="${OWN_ID}" CHILD_READY="${TEST_TMP}/ready-i4" CHILD_GATE="${GATE}" CHILD_EXIT="${code}" \
    RUNNER_TEMP="${RUNNER_TEMP}" bash --noprofile --norc -e -o pipefail -c "${STEP_CHILD}" _ "${STEP_CLEANUP}" \
    >/dev/null 2>&1 || I4_RC=$?
  check "I4: the step's own exit status ${code} survives the trap even when docker rm fails" \
    "${code}|" \
    "${I4_RC}|$(list_tree "${RUNNER_TEMP}")"
done

# shellcheck disable=SC2016 # the patterns match literal shell variables
H10_ACTUAL="$(grep -vE '^[[:space:]]*#' "${ACTION_YML}" | grep -cE '^[[:space:]]+trap ' || true)|$(
  awk '/^[[:space:]]+claim_step$/ { c = NR }
       /^[[:space:]]+trap cleanup_step EXIT$/ { t = NR }
       /^[[:space:]]+sweep_stale_agent_containers$/ { w = NR }
       /render_credential_file "\$STEP_DIR" / && !r { r = NR }
       /^[[:space:]]+docker run --rm / && !d { d = NR }
       END { print (c && t && w && r && d && c < t && t < w && w < r && r < d) ? "ok" : "order" }' "${ACTION_YML}")"
check "H10: action.yml has one trap; claim, trap, sweep, first render and docker run come in that order" \
  "1|ok" \
  "${H10_ACTUAL}"

if [ "${fail}" -ne 0 ]; then
  echo "step-cleanup_test: FAILURES"
  exit 1
fi
echo "step-cleanup_test: all passed"
