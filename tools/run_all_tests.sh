#!/usr/bin/env bash
# The one command for full verification. See tools/run_all_tests.py for the options.
exec python3 "$(dirname "${BASH_SOURCE[0]}")/run_all_tests.py" "$@"
