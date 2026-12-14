#!/usr/bin/env bash
#
# Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
# Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
# "Sonatype" is a trademark of Sonatype, Inc.
#
# credential-files_test.sh — unit tests for scripts/credential-files.sh plus drift checks on
# action.yml (group D): the render/trap/final-step wiring lives there and a behavioural test
# cannot see it, so D fails if the cleanup is removed from the action.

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

# shellcheck source=scripts/credential-files.sh
source "${SCRIPT_DIR}/credential-files.sh"

list_dir() {
  find "$1" -mindepth 1 -maxdepth 1 -exec basename {} \; | sort | paste -sd' ' -
}

new_runner_temp() {
  local d="${TEST_TMP}/rt-$1"
  rm -rf "$d"
  mkdir -p "$d"
  RUNNER_TEMP="$d"
  export RUNNER_TEMP
}

wait_for_file() {
  local marker="$1" tries=0
  while [ ! -e "${marker}" ] && [ "${tries}" -lt 50 ]; do
    sleep 0.1
    tries=$((tries + 1))
  done
  [ -e "${marker}" ]
}

check "A0: name list matches the four hard-coded names in order" \
  "maven-settings.xml init.gradle npmrc netrc" \
  "${CREDENTIAL_FILE_NAMES[*]}"

new_runner_temp a12
A1_ACTUAL="$(
  render_credential_file maven-settings.xml '<settings/>' >/dev/null || true
  render_credential_file init.gradle 'println 1' >/dev/null || true
  render_credential_file npmrc '//r/:_authToken=x' >/dev/null || true
  render_credential_file netrc 'machine h login u password p' >/dev/null || true
  printf '%s|' "$(list_dir "${RUNNER_TEMP}")"
  for n in maven-settings.xml init.gradle npmrc netrc; do
    cat "${RUNNER_TEMP}/${n}" 2>/dev/null || true
  done | paste -sd'~' -
)"
check "A1: rendering the four names writes four files with the right content" \
  "init.gradle maven-settings.xml netrc npmrc|<settings/>~println 1~//r/:_authToken=x~machine h login u password p" \
  "${A1_ACTUAL}"

check "A2: rendered files are mode 644" \
  "4" \
  "$(for f in "${RUNNER_TEMP}"/*; do find "$f" -perm 644; done | wc -l | tr -d ' ')"

check "A3: render prints only the path on stdout" \
  "${RUNNER_TEMP}/netrc" \
  "$(render_credential_file netrc x || true)"

new_runner_temp a4
check "A4: rendering a name outside the list fails and writes nothing" \
  "1|" \
  "$( ( render_credential_file other.txt x ) 2>/dev/null || printf '1'; printf '|'; list_dir "${RUNNER_TEMP}")"

new_runner_temp a5
A5_ACTUAL="$(
  render_credential_file maven-settings.xml s >/dev/null || true
  render_credential_file init.gradle g >/dev/null || true
  render_credential_file npmrc n >/dev/null || true
  render_credential_file netrc t >/dev/null || true
  touch "${RUNNER_TEMP}/keep.txt"
  remove_credential_files
  list_dir "${RUNNER_TEMP}"
)"
check "A5: remove after all four leaves an unrelated file alone" \
  "keep.txt" \
  "${A5_ACTUAL}"

new_runner_temp a6
A6_ACTUAL="$(
  render_credential_file maven-settings.xml s >/dev/null || true
  render_credential_file netrc t >/dev/null || true
  remove_credential_files
  list_dir "${RUNNER_TEMP}"
)"
check "A6: remove after only maven and netrc were rendered leaves nothing" \
  "" \
  "${A6_ACTUAL}"

new_runner_temp a7
A7_ACTUAL="$(
  remove_credential_files
  render_credential_file npmrc n >/dev/null || true
  remove_credential_files
  remove_credential_files
  printf 'ok'
)"
check "A7: removing twice, and on an empty directory, exits 0 each time" \
  "ok" \
  "${A7_ACTUAL}"

check "A8: remove with RUNNER_TEMP unset exits 0 and does nothing" \
  "ok" \
  "$( (unset RUNNER_TEMP; remove_credential_files) && printf 'ok')"

MISSING_DIR="${TEST_TMP}/no-such-dir"
A9_RC=0
A9_OUT="$(RUNNER_TEMP="${MISSING_DIR}" bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  P=$(render_credential_file netrc x)
  printf %s "$P"
' _ "${SCRIPT_DIR}/credential-files.sh" 2>/dev/null)" || A9_RC=$?
check "A9: a missing RUNNER_TEMP directory fails the render with empty stdout" \
  "1|" \
  "$([ "${A9_RC}" -ne 0 ] && printf '1' || printf '0')|${A9_OUT}"

run_child() {
  local name="$1"; shift
  local rt="${TEST_TMP}/rt-${name}"
  rm -rf "$rt"
  mkdir -p "$rt"
  local marker="${TEST_TMP}/ready-${name}"
  rm -f "${marker}"
  CHILD_READY="${marker}" RUNNER_TEMP="$rt" bash --noprofile --norc -e -o pipefail -c "$1" \
    _ "${SCRIPT_DIR}/credential-files.sh" >/dev/null 2>&1
}

# shellcheck disable=SC2016 # the child script expands $1 in its own shell
B_CHILD='
  source "$1"
  trap remove_credential_files EXIT
  render_credential_file maven-settings.xml s >/dev/null
  render_credential_file init.gradle g >/dev/null
  render_credential_file npmrc n >/dev/null
  render_credential_file netrc t >/dev/null
'

B1_RC=0
run_child b1 "${B_CHILD}" || B1_RC=$?
check "B1: trap on normal exit removes all four, child exits 0" \
  "0|" \
  "${B1_RC}|$(list_dir "${TEST_TMP}/rt-b1")"

B2_RC=0
run_child b2 "${B_CHILD}
  exit 1" || B2_RC=$?
check "B2: trap on exit 1 removes all four, child exits 1" \
  "1|" \
  "${B2_RC}|$(list_dir "${TEST_TMP}/rt-b2")"

# shellcheck disable=SC2016 # the child script expands $1 in its own shell
run_child b3 '
  source "$1"
  trap remove_credential_files EXIT
  render_credential_file maven-settings.xml s >/dev/null
  render_credential_file netrc t >/dev/null
  touch "${RUNNER_TEMP}/keep.txt"
' || true
check "B3: trap with two rendered files and a keep.txt removes only its files" \
  "keep.txt" \
  "$(list_dir "${TEST_TMP}/rt-b3")"

rt_b4="${TEST_TMP}/rt-b4"
rm -rf "$rt_b4"; mkdir -p "$rt_b4"
rm -f "${TEST_TMP}/ready-b4"
CHILD_READY="${TEST_TMP}/ready-b4" RUNNER_TEMP="$rt_b4" bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  trap remove_credential_files EXIT
  render_credential_file maven-settings.xml s >/dev/null
  render_credential_file init.gradle g >/dev/null
  render_credential_file npmrc n >/dev/null
  render_credential_file netrc t >/dev/null
  touch "${CHILD_READY}"
  while :; do sleep 1; done
' _ "${SCRIPT_DIR}/credential-files.sh" >/dev/null 2>&1 &
b4_pid=$!
b4_ready=timeout
wait_for_file "${TEST_TMP}/ready-b4" && b4_ready=ready
if [ "${b4_ready}" = ready ]; then
  kill -TERM "$b4_pid" 2>/dev/null || true
fi
wait "$b4_pid" 2>/dev/null || true
check "B4: SIGTERM mid-run still removes all four via the trap" \
  "ready|" \
  "${b4_ready}|$(list_dir "$rt_b4")"

rt_c1="${TEST_TMP}/rt-c1"
rm -rf "$rt_c1"; mkdir -p "$rt_c1"
rm -f "${TEST_TMP}/ready-c1"
CHILD_READY="${TEST_TMP}/ready-c1" RUNNER_TEMP="$rt_c1" bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  trap remove_credential_files EXIT
  render_credential_file maven-settings.xml s >/dev/null
  render_credential_file init.gradle g >/dev/null
  render_credential_file npmrc n >/dev/null
  render_credential_file netrc t >/dev/null
  touch "${CHILD_READY}"
  while :; do sleep 1; done
' _ "${SCRIPT_DIR}/credential-files.sh" >/dev/null 2>&1 &
c1_pid=$!
c1_ready=timeout
wait_for_file "${TEST_TMP}/ready-c1" && c1_ready=ready
if [ "${c1_ready}" = ready ]; then
  kill -KILL "$c1_pid" 2>/dev/null || true
fi
wait "$c1_pid" 2>/dev/null || true
check "C1: SIGKILL bypasses the trap and the four files remain" \
  "ready|init.gradle maven-settings.xml netrc npmrc" \
  "${c1_ready}|$(list_dir "$rt_c1")"

C2_ACTUAL="$(
  RUNNER_TEMP="$rt_c1" bash --noprofile --norc -e -o pipefail -c '
    source "$1"
    remove_credential_files
  ' _ "${SCRIPT_DIR}/credential-files.sh" >/dev/null 2>&1 && printf 'ok'
  printf '|'
  list_dir "$rt_c1"
)"
check "C2: the final step removes what a killed step left" \
  "ok|" \
  "${C2_ACTUAL}"

rt_c3="${TEST_TMP}/rt-c3"
rm -rf "$rt_c3"; mkdir -p "$rt_c3"
rm -f "${TEST_TMP}/ready-c3"
CHILD_READY="${TEST_TMP}/ready-c3" RUNNER_TEMP="$rt_c3" bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  trap remove_credential_files EXIT
  render_credential_file maven-settings.xml s >/dev/null
  render_credential_file netrc t >/dev/null
  touch "${CHILD_READY}"
  while :; do sleep 1; done
' _ "${SCRIPT_DIR}/credential-files.sh" >/dev/null 2>&1 &
c3_pid=$!
c3_ready=timeout
wait_for_file "${TEST_TMP}/ready-c3" && c3_ready=ready
if [ "${c3_ready}" = ready ]; then
  kill -KILL "$c3_pid" 2>/dev/null || true
fi
wait "$c3_pid" 2>/dev/null || true
c3_before="$(list_dir "$rt_c3")"
RUNNER_TEMP="$rt_c3" bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  remove_credential_files
' _ "${SCRIPT_DIR}/credential-files.sh" >/dev/null 2>&1 || true
check "C3: with two files rendered, SIGKILL leaves two and the final step removes them" \
  "ready|maven-settings.xml netrc|" \
  "${c3_ready}|${c3_before}|$(list_dir "$rt_c3")"

check "D1: action.yml has exactly one non-comment trap line and it removes the credential files" \
  "1|1" \
  "$(grep -vE '^[[:space:]]*#' "${ACTION_YML}" | grep -cE '^[[:space:]]+trap ' || true)|$(grep -vE '^[[:space:]]*#' "${ACTION_YML}" | grep -E '^[[:space:]]+trap ' | grep -c 'remove_credential_files' || true)"

D2_ACTUAL=""
for name in maven-settings.xml init.gradle npmrc netrc; do
  D2_ACTUAL="${D2_ACTUAL}$(grep -cE "render_credential_file ${name} " "${ACTION_YML}" || true) "
done
check "D2: action.yml renders each of the four names exactly once" \
  "1 1 1 1 " \
  "${D2_ACTUAL}"

# shellcheck disable=SC2016 # the pattern matches a literal ${RUNNER_TEMP} path
check "D3: action.yml has no literal RUNNER_TEMP path for the four names" \
  "0" \
  "$(grep -cE '\$\{RUNNER_TEMP\}/(maven-settings\.xml|init\.gradle|npmrc|netrc)' "${ACTION_YML}" || true)"

D4_ACTUAL="$(
  awk '/- name: Remove credential files/ { found = 1 }
       found && /- name: / && !/- name: Remove credential files/ { later = 1 }
       found { block = block $0 "\n" }
       END {
         if (!found) { print "missing"; exit }
         if (later) { print "not-last"; exit }
         ok = 1
         if (block !~ /if: \$\{\{ always\(\) \}\}/) ok = 0
         if (block !~ /credential-files\.sh/) ok = 0
         if (block !~ /remove_credential_files/) ok = 0
         print ok ? "ok" : "incomplete"
       }' "${ACTION_YML}"
)"
check "D4: the always() cleanup step is present and last in action.yml" \
  "ok" \
  "${D4_ACTUAL}"

if [ "${fail}" -ne 0 ]; then
  echo "credential-files_test: FAILURES"
  exit 1
fi
echo "credential-files_test: all passed"
