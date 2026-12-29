#!/bin/sh
# Runs the tests. Command Line Tools ship Testing.framework outside the default search path, so point at it.
# Pass a filter to run part of the suite: scripts/test.sh PDFTests
set -eu
cd "$(dirname "$0")/.."
DEV=$(xcode-select -p)
# One test at a time. Vision blocks the Swift thread it is called on while it waits for another one, so on a machine with
# few cores, tests that run together can take every thread and hang.
FILTER="--no-parallel ${1:+--filter $1}"
if [ -d "$DEV/Library/Developer/Frameworks/Testing.framework" ]; then
    F="$DEV/Library/Developer/Frameworks"
    L="$DEV/Library/Developer/usr/lib"
    exec swift test $FILTER -Xswiftc "-F$F" -Xlinker "-F$F" -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L"
fi
exec swift test $FILTER
