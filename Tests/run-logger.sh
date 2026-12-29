#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library -D LOGGER_REGRESSION_TESTS \
  lara/classes/Logger.swift Tests/LoggerRegression.swift -o "$out/logger-tests"
"$out/logger-tests"
