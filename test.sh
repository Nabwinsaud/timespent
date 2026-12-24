#!/bin/sh
# Command Line Tools ship the Testing framework outside the default search path; Xcode does not need this.
set -eu
cd "$(dirname "$0")"
dev=$(xcode-select -p)/Library/Developer
if [ -d "$dev/Frameworks/Testing.framework" ]; then
    set -- -Xswiftc -F -Xswiftc "$dev/Frameworks" -Xlinker -F -Xlinker "$dev/Frameworks" \
        -Xlinker -rpath -Xlinker "$dev/Frameworks" -Xlinker -rpath -Xlinker "$dev/usr/lib" "$@"
fi
swift test "$@"
