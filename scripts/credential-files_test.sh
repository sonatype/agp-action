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
trap 'chmod -R u+w "${TEST_TMP}" 2>/dev/null; rm -rf "${TEST_TMP}"' EXIT

# shellcheck source=scripts/credential-files.sh
source "${SCRIPT_DIR}/credential-files.sh"

list_dir() {
  find "$1" -mindepth 1 -maxdepth 1 -exec basename {} \; | sort | paste -sd' ' -
}

new_dir() {
  DIR="${TEST_TMP}/d-$1"
  rm -rf "${DIR}"
  mkdir -p "${DIR}"
}

render_all() {
  render_credential_file "$1" maven-settings.xml '<settings/>' >/dev/null || true
  render_credential_file "$1" init.gradle 'println 1' >/dev/null || true
  render_credential_file "$1" npmrc '//r/:_authToken=x' >/dev/null || true
  render_credential_file "$1" netrc 'machine h login u password p' >/dev/null || true
}

check "A0: the name list is the four credential files in order" \
  "maven-settings.xml init.gradle npmrc netrc" \
  "${CREDENTIAL_FILE_NAMES[*]}"

new_dir a1
A1_ACTUAL="$(
  render_all "${DIR}"
  printf '%s|' "$(list_dir "${DIR}")"
  for n in maven-settings.xml init.gradle npmrc netrc; do
    cat "${DIR}/${n}" 2>/dev/null || true
  done | paste -sd'~' -
)"
check "A1: rendering the four names writes four files with the right content" \
  "init.gradle maven-settings.xml netrc npmrc|<settings/>~println 1~//r/:_authToken=x~machine h login u password p" \
  "${A1_ACTUAL}"

check "A2: rendered files are mode 644" \
  "4" \
  "$(for f in "${DIR}"/*; do find "$f" -perm 644; done | wc -l | tr -d ' ')"

check "A3: render prints only the path on stdout" \
  "${DIR}/netrc" \
  "$(render_credential_file "${DIR}" netrc x || true)"

new_dir a4
check "A4: rendering a name outside the list fails and writes nothing" \
  "1|" \
  "$( ( render_credential_file "${DIR}" other.txt x ) 2>/dev/null || printf '1'; printf '|'; list_dir "${DIR}")"

check "A5: rendering with no directory fails and writes nothing" \
  "1" \
  "$( ( render_credential_file "" netrc x ) 2>/dev/null || printf '1')"

new_dir a6
A6_ACTUAL="$(
  render_all "${DIR}"
  touch "${DIR}/keep.txt"
  remove_credential_files "${DIR}"
  list_dir "${DIR}"
)"
check "A6: remove after all four leaves an unrelated file alone" \
  "keep.txt" \
  "${A6_ACTUAL}"

new_dir a7
A7_ACTUAL="$(
  render_credential_file "${DIR}" maven-settings.xml s >/dev/null || true
  render_credential_file "${DIR}" netrc t >/dev/null || true
  remove_credential_files "${DIR}"
  list_dir "${DIR}"
)"
check "A7: remove after only maven and netrc were rendered leaves nothing" \
  "" \
  "${A7_ACTUAL}"

new_dir a8
check "A8: removing twice, on an empty directory and with no directory exits 0" \
  "ok" \
  "$(remove_credential_files "${DIR}" && remove_credential_files "${DIR}" && remove_credential_files "" && printf 'ok')"

new_dir a9
render_all "${DIR}"
rm -f "${DIR}/init.gradle"
mkdir -p "${DIR}/init.gradle/sub"
A9_RC=0
bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  remove_credential_files "$2"
' _ "${SCRIPT_DIR}/credential-files.sh" "${DIR}" >/dev/null 2>&1 || A9_RC=$?
check "A9: one name that cannot be removed does not stop the others or fail under -e" \
  "0|init.gradle" \
  "${A9_RC}|$(list_dir "${DIR}")"

A10_RC=0
A10_OUT="$(bash --noprofile --norc -e -o pipefail -c '
  source "$1"
  P=$(render_credential_file "$2" netrc x)
  printf %s "$P"
' _ "${SCRIPT_DIR}/credential-files.sh" "${TEST_TMP}/no-such-dir" 2>/dev/null)" || A10_RC=$?
check "A10: a missing directory fails the render under -e with empty stdout" \
  "1|" \
  "$([ "${A10_RC}" -ne 0 ] && printf '1' || printf '0')|${A10_OUT}"

check "D1: action.yml has exactly one non-comment trap line and it is the step cleanup" \
  "1|1" \
  "$(grep -vE '^[[:space:]]*#' "${ACTION_YML}" | grep -cE '^[[:space:]]+trap ' || true)|$(grep -cE '^[[:space:]]+trap cleanup_step EXIT$' "${ACTION_YML}" || true)"

D2_ACTUAL=""
for name in maven-settings.xml init.gradle npmrc netrc; do
  D2_ACTUAL="${D2_ACTUAL}$(grep -cE "render_credential_file \"\\\$STEP_DIR\" ${name} " "${ACTION_YML}" || true) "
done
check "D2: action.yml renders each of the four names into the step directory exactly once" \
  "1 1 1 1 " \
  "${D2_ACTUAL}"

# shellcheck disable=SC2016 # the pattern matches a literal ${RUNNER_TEMP} path
check "D3: action.yml writes none of the four names straight into RUNNER_TEMP" \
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
         if (block !~ /step-cleanup\.sh/) ok = 0
         if (block !~ /cleanup_job/) ok = 0
         print ok ? "ok" : "incomplete"
       }' "${ACTION_YML}"
)"
check "D4: the always() cleanup step is present and last in action.yml" \
  "ok" \
  "${D4_ACTUAL}"

D5_ACTUAL="$(
  awk '/^[[:space:]]+trap cleanup_step EXIT$/ { t = NR }
       /render_credential_file / && !r { r = NR }
       END { print (t && r && t < r) ? "ok" : "order" }' "${ACTION_YML}"
)"
check "D5: the trap is installed before the first credential file is written" \
  "ok" \
  "${D5_ACTUAL}"

if [ "${fail}" -ne 0 ]; then
  echo "credential-files_test: FAILURES"
  exit 1
fi
echo "credential-files_test: all passed"
