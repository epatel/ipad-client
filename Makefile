SHELL := bash

info: menu select

menu:
	echo "1 make start                - start Claude Code with the iPad connected"
	echo "2 make device               - build the app and install it on the connected iPad"
	echo "3 make pair                 - show the QR code that pairs the iPad with this Mac"
	echo "4 make test                 - test the server and the app (iPad not needed)"
	echo "5 make e2e                  - test server and app together in the simulator"
	echo "6 make install              - make the iPad available in all your projects"
	echo "7 make uninstall            - undo make install"
	echo "8 make board DIR=<folder>   - show designs from a folder in a browser, without Claude"
	echo "9 make tools                - agent tools: local changes and updates"
	echo "10 make tools_update        - update the agent tools, then show what changed"
	echo "11 make update_phony        - update .PHONY in Makefile"

# Runs the choice directly, not through a pipe: Claude Code needs the terminal as its stdin.
select:
	read -p ">>> " P ; CMD=$$("$(MAKE)" --no-print-directory menu | grep "^$$P " | cut -d ' ' -f2-3) ; $$CMD

.SILENT:

.PHONY: info menu select start device pair test test_mac test_app e2e board install uninstall tools tools_update update_phony 

SIMULATOR ?= iPad Pro 13-inch (M5)
XCODEBUILD := xcodebuild -quiet -project ipad/ClaudeDraw.xcodeproj -scheme ClaudeDraw -derivedDataPath ipad/build
TEST_APP := $(XCODEBUILD) test -destination 'platform=iOS Simulator,name=$(SIMULATOR)'

start:
	claude --dangerously-load-development-channels server:ipad

# Through Xcode's window, because the command line tools can't install on iPadOS 16.
device:
	[ -f ipad/Signing.local.xcconfig ] || { echo "First choose your signing team: see README.md"; exit 1; }
	osascript ipad/run-on-ipad.applescript "$$(xcode-select -p | sed 's|/Contents/.*||')" "$(CURDIR)/ipad/ClaudeDraw.xcodeproj"

pair:
	uv run --quiet --script mac/pair.py $(if $(NEW),--new)

test: test_mac test_app

test_mac:
	cd mac && uv run --quiet --no-project --python 3.13 --with 'pydantic>=2' python -m unittest

test_app:
	$(TEST_APP) -only-testing:Tests

e2e:
	uv run --quiet --no-project --python 3.13 python mac/e2e.py $(TEST_APP) -only-testing:UITests

board:
	[ -n "$(DIR)" ] || { echo "Give a folder: make board DIR=designs"; exit 1; }
	PYTHONPATH=mac uv run --quiet --no-project --python 3.13 python -m board "$(DIR)"

SKILL := $(HOME)/.claude/skills/design-board

# User scope: one registration that works in every project. Run again if this folder moves.
install:
	for tool in uv claude; do \
		command -v $$tool >/dev/null || { echo "$$tool is not installed"; exit 1; }; \
	done
	claude mcp remove --scope user ipad >/dev/null 2>&1 || true
	claude mcp add --scope user ipad -- uv run --quiet --script "$(CURDIR)/mac/server.py"
	mkdir -p "$(dir $(SKILL))"
	if [ -e "$(SKILL)" ] && [ ! -L "$(SKILL)" ]; then \
		echo "Kept your own skill $(SKILL)"; \
	else \
		ln -sfn "$(CURDIR)/.claude/skills/design-board" "$(SKILL)"; \
	fi
	echo
	echo "Installed. Start Claude Code in any project with:"
	echo "  claude --dangerously-load-development-channels server:ipad"
	echo "and say: let's talk on the iPad"

uninstall:
	claude mcp remove --scope user ipad
	[ ! -L "$(SKILL)" ] || rm "$(SKILL)"

tools:
	command -v ast >/dev/null || { echo "ast is not installed: see https://epatel.github.io/ai-setup-tool/"; exit 1; }
	ast status

tools_update:
	command -v ast >/dev/null || { echo "ast is not installed: see https://epatel.github.io/ai-setup-tool/"; exit 1; }
	ast update
	git diff --stat

update_phony:
	echo "##### Updating .PHONY targets #####"
	targets=$$(grep -E '^[a-zA-Z_][a-zA-Z0-9_-]*:' Makefile | grep -v '=' | cut -d: -f1 | tr '\n' ' '); \
	sed -i.bak "s/^\.PHONY:.*/.PHONY: $$targets/" Makefile && \
	echo "Updated .PHONY: $$targets" && \
	rm -f Makefile.bak
