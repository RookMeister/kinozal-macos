#!/bin/bash
# Compiles the layout and season arithmetic with its checks and runs them (no app build needed): ./scripts/tests/run.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
# The checks are a script (top-level code): it has to be the file named main.swift.
cp scripts/tests/LayoutMathTests.swift "$OUT/main.swift"
swiftc -O VideoLib/Core/LayoutMath.swift VideoLib/Core/EpisodePlace.swift VideoLib/Core/SeasonAiring.swift VideoLib/Core/PlannedFolder.swift VideoLib/Core/SitePage.swift VideoLib/Core/DownloadLine.swift VideoLib/Core/DownloadPath.swift VideoLib/Core/ViewingRule.swift VideoLib/Core/LibraryRule.swift VideoLib/Core/LocalWatched.swift VideoLib/Core/SubtitleCues.swift "$OUT/main.swift" -o "$OUT/tests"
"$OUT/tests"
