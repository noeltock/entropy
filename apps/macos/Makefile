export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
SKILL = ../../skills/entropy
APP = dist/Entropy.app
B = $(APP)/Contents
SWIFTC = xcrun swiftc -target $(shell uname -m)-apple-macosx26.0 -parse-as-library -whole-module-optimization -num-threads 4 -import-objc-header Sources/Allocation.h dist/Allocation.o
CORE = $(wildcard Sources/Diagnostic*.swift) Sources/Model.swift Sources/Dialogs.swift $(wildcard Sources/Cleanup*.swift)
.PHONY: build test smoke
dist/Allocation.o: Sources/Allocation.c Sources/Allocation.h
	mkdir -p dist
	xcrun clang -O2 -Wall -c $< -o $@
build: dist/Allocation.o
	mkdir -p $(B)/MacOS $(B)/Helpers $(B)/Resources/scripts $(B)/Resources/references
	cp Info.plist $(B)/
	cp Art/Entropy.icns $(B)/Resources/
	cp $(SKILL)/scripts/entropy.sh $(B)/Resources/scripts/
	cp $(SKILL)/references/culprits.tsv $(B)/Resources/references/
	/usr/bin/plutil -replace EntropyRevision -string "$$(git rev-parse --short HEAD 2>/dev/null || echo local)" $(B)/Info.plist
	$(SWIFTC) $(CORE) CLI/Main.swift -o $(B)/Helpers/entropy
	$(SWIFTC) Sources/*.swift -o $(B)/MacOS/Entropy
	codesign --force --sign - $(B)/Helpers/entropy
	codesign --force --sign - $(APP)
	codesign --verify --deep --strict $(APP)
test: fixture-tools
	$(SWIFTC) -D ENTROPY_FIXTURE $(CORE) Sources/Charts.swift Sources/Map.swift Sources/Review.swift Sources/Inspector.swift Tests/Check.swift -o dist/Fixture/Helpers/Check
	bash Tests/fixture.sh test
smoke: build fixture-tools
	$(B)/Helpers/entropy --help
	bash Tests/fixture.sh smoke

.PHONY: fixture fixture-tools
fixture-tools: dist/Allocation.o
	mkdir -p dist/Fixture/Helpers dist/Fixture/Resources/scripts
	cp $(SKILL)/scripts/entropy.sh dist/Fixture/Resources/scripts/
	$(SWIFTC) -D ENTROPY_FIXTURE $(CORE) CLI/Main.swift -o dist/Fixture/Helpers/entropy
fixture: fixture-tools
	$(SWIFTC) -D ENTROPY_FIXTURE $(CORE) Tests/Execute.swift -o dist/Fixture/Helpers/TestCleanup
	bash Tests/fixture.sh move

.PHONY: install install-check
install: build
	bash install.sh install
install-check:
	bash install.sh check

.PHONY: test-dialogs
test-dialogs: dist/Allocation.o
	$(SWIFTC) $(CORE) Tests/Approval.swift -o dist/ApprovalCheck
	dist/ApprovalCheck
