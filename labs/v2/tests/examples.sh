#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
for file in examples/{stamp,weekly,archive}.conf; do
    bash plan.sh "$file" >/dev/null
    echo "PASS $file"
done
