#!/bin/bash
set -euo pipefail
SRC="/home/bud/modebi/"
DEST="bud-diaz@10.0.0.141:~/modebi/"
rsync -az --delete   --exclude '.git/'   --exclude 'apps/ios/Modebi.xcodeproj/'   --exclude 'apps/ios/build/'   --exclude '.build/'   --exclude 'target/'   "$SRC" "$DEST"
