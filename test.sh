#!/bin/bash
# Runs the test suite. The explicit plugin path works around an intermittent
# "plugin for module 'TestingMacros' not found" with the Command Line Tools toolchain.
set -euo pipefail
cd "$(dirname "$0")"
PLUGINS="$(dirname "$(xcrun --find swift)")/../lib/swift/host/plugins/testing"
exec swift test -Xswiftc -plugin-path -Xswiftc "$PLUGINS" "$@"
