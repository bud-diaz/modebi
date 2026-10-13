SHELL := /bin/bash

.PHONY: gen open test validate clean

gen:
	xcodegen generate

open:
	open Modebi.xcodeproj

test:
	xcodebuild test -scheme Modebi -destination 'platform=iOS Simulator,name=iPhone 16'

validate:
	cd ../.. && python3 scripts/validate_structure.py

clean:
	rm -rf Modebi.xcodeproj build DerivedData
