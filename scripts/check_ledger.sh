#!/usr/bin/env bash
set -u

failures=0

check_structure() {
  local ok=1
  for d in "batches" "scripts" "tests/sample_batches"; do
    if [[ ! -d "$d" ]]; then
      echo "[FAIL] Missing required directory: $d" >&2
      ok=0
    fi
  done
  if [[ ! -f "tests/expected_output.txt" ]]; then
    echo "[FAIL] Missing required file: tests/expected_output.txt" >&2
    ok=0
  fi
  if (( ok == 1 )); then
    echo "[PASS] Phase 1: Structure check passed."
  else
    failures=$((failures + 1))
  fi
}

check_scripts() {
  local ok=1
  local script first_line
  shopt -s nullglob
  for script in scripts/*.sh; do
    first_line=$(head -n 1 "$script" || true)
    if [[ "$first_line" != "#!/usr/bin/env bash" && "$first_line" != "#!/bin/bash" ]]; then
      echo "[FAIL] Invalid shebang in $script: $first_line" >&2
      ok=0
    fi
    if [[ ! -x "$script" ]]; then
      echo "[FAIL] Script is not executable: $script" >&2
      ok=0
    fi
    if ! bash -n "$script"; then
      echo "[FAIL] Syntax error in $script" >&2
      ok=0
    fi
  done
  shopt -u nullglob
  if (( ok == 1 )); then
    echo "[PASS] Phase 2: Script hygiene & syntax check passed."
  else
    failures=$((failures + 1))
  fi
}

check_secrets() {
  local matches
  matches=$(grep -rnE --exclude="check_ledger.sh" '(CARD_NUMBER=|CVV=|SECRET_KEY=)' batches/ scripts/ 2>/dev/null || true)
  if [[ -n "$matches" ]]; then
    echo "[FAIL] Potential secret detected:" >&2
    echo "$matches" >&2
    failures=$((failures + 1))
  else
    echo "[PASS] Phase 3: Secret scan passed."
  fi
}

check_batches() {
  local ok=1
  local file tx_id category status amount extra line_num
  shopt -s nullglob
  for file in batches/*.csv; do
    if [[ ! -s "$file" ]]; then
      echo "[FAIL] Batch file is empty: $file" >&2
      ok=0
      continue
    fi
    line_num=0
    while IFS=, read -r tx_id category status amount extra; do
      line_num=$((line_num + 1))
      if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
        echo "[FAIL] Invalid column count/format in $file line $line_num" >&2
        ok=0
        continue
      fi
      if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        echo "[FAIL] Invalid STATUS '$status' in $file line $line_num" >&2
        ok=0
      fi
      if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
        echo "[FAIL] Invalid AMOUNT '$amount' in $file line $line_num" >&2
        ok=0
      fi
    done < "$file"
  done
  shopt -u nullglob
  if (( ok == 1 )); then
    echo "[PASS] Phase 4: CSV schema validation passed."
  else
    failures=$((failures + 1))
  fi
}

check_functional_test() {
  if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
    echo "[PASS] Phase 5: Functional test passed."
  else
    echo "[FAIL] Phase 5: Functional test diff mismatch." >&2
    failures=$((failures + 1))
  fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if (( failures == 0 )); then
  echo "RESULT: ALL CHECKS PASSED!"
  exit 0
else
  echo "RESULT: $failures CHECK(S) FAILED!" >&2
  exit 1
fi
