#!/usr/bin/env bash
# Consistency check: the --inference-gateway-model flags in the SETUP.md
# step-3 bootstrap command must match (as a set) the keys under
# inference.gateway.models in repos.yaml and .fullsend/config.yaml.
# A mismatch means the docs drifted from the model policy (or vice versa).
set -euo pipefail

cd "$(dirname "$0")/.."

# Model IDs (the part before "=<api>") from the SETUP.md bootstrap command.
extract_setup_models() {
    grep -o -- '--inference-gateway-model [^ ]*' SETUP.md \
        | awk '{print $2}' | cut -d= -f1 | sort -u
}

# Keys of the gateway "models:" mapping in a YAML file: lines indented
# deeper than "models:" that are bare mapping keys (end with ":"),
# stopping at the first line indented no deeper than "models:" itself.
# Blank lines inside the block are skipped (they carry no indentation
# and must not end the scan).
extract_yaml_models() {
    awk '
        /^[[:space:]]*models:[[:space:]]*$/ {
            in_models = 1
            indent = match($0, /[^[:space:]]/) - 1
            next
        }
        in_models {
            if ($0 ~ /^[[:space:]]*$/) next
            line_indent = match($0, /[^[:space:]]/) - 1
            if (line_indent <= indent) {
                in_models = 0
                next
            }
            if ($0 ~ /^[[:space:]]*[^#[:space:]][^:]*:[[:space:]]*$/) {
                sub(/^[[:space:]]*/, "")
                sub(/:[[:space:]]*$/, "")
                print
            }
        }
    ' "$1" | sort -u
}

fail=0
setup_models="$(extract_setup_models)"

for f in repos.yaml .fullsend/config.yaml; do
    yaml_models="$(extract_yaml_models "$f")"
    only_in_setup="$(comm -23 <(printf '%s\n' "$setup_models") <(printf '%s\n' "$yaml_models"))"
    only_in_yaml="$(comm -13 <(printf '%s\n' "$setup_models") <(printf '%s\n' "$yaml_models"))"
    if test -n "$only_in_setup" || test -n "$only_in_yaml"; then
        fail=1
        echo "MISMATCH: SETUP.md bootstrap command vs $f"
        test -n "$only_in_setup" && echo "  only in SETUP.md:  $(echo "$only_in_setup" | tr '\n' ' ')"
        test -n "$only_in_yaml" && echo "  only in $f: $(echo "$only_in_yaml" | tr '\n' ' ')"
    else
        echo "OK: SETUP.md bootstrap models match $f"
    fi
done

if test "$fail" -ne 0; then
    echo "FAIL: model sets differ — update SETUP.md or the manifests."
    exit 1
fi
echo "PASS: SETUP.md bootstrap command matches inference.gateway.models."
