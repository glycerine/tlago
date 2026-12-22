#!/usr/bin/env bash
# Run from any directory. Keep Lake and its workers on the repository CPU set.
set -euo pipefail
cd "$(dirname "$0")"
taskset -c 0-7 lake build
# Check each module in a separate process. EE.lean contains only imports
# and #print axioms commands, so all declarations are under EE/.
for file in EE/*.lean; do
    module="${file%.lean}"
    taskset -c 0-7 lake env leanchecker -v "${module//\//.}"
done
