SHELL := /bin/bash

.PHONY: gen open test validate clean

gen:
	xcodegen generate

open:
	open Gnomad.xcodeproj

test:
	xcodebuild test -scheme Gnomad -destination 'platform=iOS Simulator,name=iPhone 16'

validate:
	cd ../.. && python3 scripts/validate_structure.py

clean:
	rm -rf Gnomad.xcodeproj build DerivedData
