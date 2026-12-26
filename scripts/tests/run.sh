#!/bin/bash
# Runs the checks that need no app build: ./scripts/tests/run.sh
# First the layout and season arithmetic, then the site's page parsers on made-up pages (scripts/tests/parsing).
# The first run downloads the parsers' packages; later ones work offline.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
# The checks are a script (top-level code): it has to be the file named main.swift.
# Without -O: optimizing takes longer than the checks themselves.
cp scripts/tests/LayoutMathTests.swift "$OUT/main.swift"
swiftc VideoLib/Core/LayoutMath.swift VideoLib/Core/EpisodePlace.swift VideoLib/Core/SeasonAiring.swift VideoLib/Core/PlannedFolder.swift VideoLib/Core/SitePage.swift VideoLib/Core/SiteBan.swift VideoLib/Core/PremiumRule.swift VideoLib/Core/DownloadLine.swift VideoLib/Core/DownloadPath.swift VideoLib/Core/DownloadSearch.swift VideoLib/Core/DownloadFolders.swift VideoLib/Core/ViewingRule.swift VideoLib/Core/Recap.swift VideoLib/Core/Spreadsheet.swift VideoLib/Core/MyShowsFile.swift VideoLib/Core/ImportSyncRule.swift VideoLib/Core/ImportText.swift VideoLib/Core/ImportChoice.swift VideoLib/Core/ImportPace.swift VideoLib/Core/SentImport.swift VideoLib/Core/HistoryEdit.swift VideoLib/Core/DateChoice.swift VideoLib/Core/LateMarks.swift VideoLib/Core/ImportLink.swift VideoLib/Core/InFile.swift VideoLib/Core/SiteVoices.swift VideoLib/Core/ImportPart.swift VideoLib/Core/SameViewing.swift VideoLib/Core/LibraryRule.swift VideoLib/Core/LocalWatched.swift VideoLib/Core/SubtitleCues.swift VideoLib/Core/AccountShelf.swift VideoLib/Core/HistoryTrouble.swift VideoLib/Core/HistoryDays.swift VideoLib/Core/MonthGrid.swift VideoLib/Core/HistoryEntry.swift VideoLib/Core/HistorySearch.swift "$OUT/main.swift" -o "$OUT/tests"
"$OUT/tests" | tee "$OUT/layout.log"

# The parsers: the app's own files, copied beside the checks.
WORK=build/check/parsing-tests
SOURCES="$WORK/Sources/ParsingTests"
rm -rf "$WORK/Sources"
mkdir -p "$SOURCES"
cp scripts/tests/parsing/Package.swift "$WORK/"
cp scripts/tests/parsing/ParsingTests.swift "$SOURCES/"
cp VideoLib/Data/Parsing/*.swift VideoLib/Data/Utils/Utils.swift VideoLib/Data/Utils/Decrypt.swift \
  VideoLib/Core/Errors.swift VideoLib/Core/SiteBan.swift VideoLib/Core/EpisodePlace.swift VideoLib/Core/PremiumRule.swift VideoLib/Utils/URL.swift VideoLib/Utils/Array.swift "$SOURCES/"
ENTITIES=VideoLib/Domain/Entities
cp "$ENTITIES"/Movie/*.swift "$ENTITIES"/Person/*.swift "$ENTITIES"/Series/*.swift \
  "$ENTITIES"/{Named,Series,Bookmark,Comment,Likes,MoviesCollection,QuickInfo,SiteProfile,WebVTT}.swift "$SOURCES/"

# The app's package versions; put back only when they change, so a run without network has nothing to look up.
PINS=VideoLib.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
if ! cmp -s "$PINS" "$WORK/app-pins.json"; then
  cp "$PINS" "$WORK/Package.resolved"
  cp "$PINS" "$WORK/app-pins.json"
fi

swift build --package-path "$WORK"
"$(swift build --package-path "$WORK" --show-bin-path)/ParsingTests" | tee "$OUT/parsing.log"

# check.sh shows the last line.
echo "$(tail -1 "$OUT/layout.log"), разбор страниц: $(tail -1 "$OUT/parsing.log")"
