#!/usr/bin/env python3
from pathlib import Path

runbook = """# Modebi RDP Engine Spike Runbook

Run this on the t640 Hackintosh console session after syncing `/home/bud/modebi` to `~/modebi`.

## Goal

Determine whether the current iOS scaffold can be generated/built and prepare the next step for a real RDP engine adapter. This does not vendor FreeRDP yet; it establishes the Xcode baseline first so RDP integration failures are not mixed with scaffold failures.

## Commands

```bash
cd "$HOME/modebi/apps/ios"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

command -v xcodegen || { echo "xcodegen missing"; exit 1; }
xcodegen generate

xcodebuild -list -project Modebi.xcodeproj

set -o pipefail
xcodebuild   -project Modebi.xcodeproj   -scheme Modebi   -configuration Debug   -destination 'platform=iOS Simulator,name=iPhone 16'   test 2>&1 | tee modebi-rdp-adapter-contract.log
```

## Record back into `docs/rdp-spike.md`

- Xcode version.
- XcodeGen version.
- Whether project generation succeeded.
- Whether `RDPClientContractTests` and `ConnectionCoordinatorTests` compile/pass.
- Any Swift compile errors before beginning FreeRDP/vendor work.
"""
print(runbook)
