
#!/usr/bin/env bash
# Five-phase CI quality gate

failures=0

pass() { echo "[PASS] $1"; }
fail() {
  echo "[FAIL] $1"
  failures=$((failures + 1))
}

check_structure() {
  echo "== Phase 1: Structure =="

  for d in batches scripts tests/sample_batches; do
    if [[ -d "$d" ]]; then
      pass "directory '$d' exists"
    else
      fail "directory '$d' is missing"
    fi
  done

  if [[ -f tests/expected_output.txt ]]; then
    pass "expected_output.txt exists"
  else
    fail "expected_output.txt is missing"
  fi
}

check_scripts() {
  echo "== Phase 2: Script hygiene & syntax =="

  for script in scripts/*.sh; do
    if [[ ! -f "$script" ]]; then
      fail "No scripts found"
      break
    fi

    first_line="$(head -n 1 "$script")"

    if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
      pass "$script has valid shebang"
    else
      fail "$script has invalid shebang"
    fi

    if [[ -x "$script" ]]; then
      pass "$script is executable"
    else
      fail "$script is not executable"
    fi

    if bash -n "$script"; then
      pass "$script passes bash -n"
    else
      fail "$script has syntax errors"
    fi
  done
}

check_secrets() {
  echo "== Phase 3: Secret scan =="

  local hits
  hits="$(grep -rnE --exclude="check_ledger.sh" \
    '(CARD_NUMBER=|CVV=|SECRET_KEY=)' batches/ scripts/ 2>/dev/null)"

  if [[ -z "$hits" ]]; then
    pass "No leaked secrets found"
  else
    fail "Possible leaked secrets found"
    printf '%s\n' "$hits"
  fi
}

check_batches() {
  echo "== Phase 4: CSV schema =="

  local filepath tx_id category status amount extra

  for filepath in batches/*.csv; do
    if [[ ! -f "$filepath" ]]; then
      fail "No CSV files found"
      break
    fi

    if [[ -s "$filepath" ]]; then
      pass "$filepath is not empty"
    else
      fail "$filepath is empty"
      continue
    fi

    while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id" ]]; do
      [[ -z "$tx_id" ]] && continue

      if [[ -z "$category" || -z "$amount" || -n "$extra" ]]; then
        fail "$filepath: row '$tx_id' does not have exactly 4 columns"
        continue
      fi

      if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        fail "$filepath: invalid status '$status'"
      fi

      if [[ ! "$amount" =~ ^[0-9]+$ ]] || (( amount <= 0 )); then
        fail "$filepath: invalid amount '$amount'"
      fi
    done < "$filepath"
  done
}

check_functional_test() {
  echo "== Phase 5: Functional test =="

  local out
  if out="$(diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt)"; then
    pass "Generated report matches expected output"
  else
    fail "Generated report does not match expected output"
    printf '%s\n' "$out"
  fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

echo "==============================="

if (( failures == 0 )); then
  echo "RESULT: ALL CHECKS PASSED!"
  exit 0
fi

echo "RESULT: ${failures} CHECK(S) FAILED!"
exit 1
