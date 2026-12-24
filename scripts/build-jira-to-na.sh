#!/bin/sh
# Builds dist/jira-to-na
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product jira-to-na
mkdir -p dist
# Replaced rather than overwritten, because macOS stops a signed program whose file was changed in place.
rm -f dist/jira-to-na
cp "$(swift build -c release --show-bin-path)/jira-to-na" dist/jira-to-na
echo "Built dist/jira-to-na"
