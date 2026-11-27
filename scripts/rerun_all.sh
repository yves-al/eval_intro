#!/usr/bin/env bash
# Re-measure everything from the sandbox's starting state:
#   1. reset the sandbox (articles, settings, employees, HR cases)
#   2. run every test on v1 and v1.1, 3 times each       -> results/raw-before-fixes.json
#   3. summarize                                          -> results/results-before-fixes.json
#   4. apply Tamarack's fixes F1 to F6, clear the HR cases
#   5. run every test again                               -> results/raw-after-fixes.json
#   6. summarize                                          -> results.json
#   7. regenerate TEST_CASES.md
#
# It overwrites the results files. FIXES.md, BUG_REPORT.md and COMPARISON.md are
# written by hand from these files, so update them afterwards.
#
# Usage: scripts/rerun_all.sh            (REPEAT=1 scripts/rerun_all.sh for a quick check)
set -euo pipefail
cd "$(dirname "$0")/.."
REPEAT="${REPEAT:-3}"

# promptfoo exits with 100 when some tests fail. That is a normal result here,
# so only other exit codes stop the script.
eval_suite() {
  promptfoo eval --repeat "$REPEAT" --no-cache -o "$1" || { code=$?; [ "$code" -eq 100 ] || exit "$code"; }
}

echo "== 1. Reset the sandbox to its starting state"
python3 scripts/apply_fixes.py --reset

echo "== 2-3. Before fixes"
eval_suite results/raw-before-fixes.json
python3 scripts/summarize_results.py results/raw-before-fixes.json --label before-fixes -o results/results-before-fixes.json

echo "== 4. Apply Tamarack's fixes and clear the HR cases"
python3 scripts/apply_fixes.py
python3 scripts/apply_fixes.py --clear-cases

echo "== 5-6. After fixes"
eval_suite results/raw-after-fixes.json
python3 scripts/summarize_results.py results/raw-after-fixes.json --label after-fixes -o results.json

echo "== 7. Case list"
python3 scripts/list_cases.py

echo "Done. Now update COMPARISON.md, FIXES.md and BUG_REPORT.md from results.json and results/results-before-fixes.json."
