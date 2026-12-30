AGENTICA ?= agentica
ifeq ($(OS),Windows_NT)
PYTHON ?= python
else
PYTHON ?= python3
endif
IN_RUST = --locked --release --manifest-path rust/Cargo.toml

REPOSITORY = agentica-lang/agentica-gpui
NATIVE_GEN = deps/native-gen/cli.agc
SOURCES = src/gpui.agc examples/counter.agc $(wildcard test/fixtures/*.agc) examples/player/player.agc

.PHONY: deps build check source clippy unit rust-test player-test window window-test test player pack install-test name-release

deps:
	$(AGENTICA) install
	cd examples/player && $(AGENTICA) install

# Builds the Rust library into native/.
build: deps
	$(AGENTICA) $(NATIVE_GEN) build src/gpui.agc

check: source clippy

source: deps
	$(AGENTICA) fmt --check src test examples
	$(AGENTICA) $(NATIVE_GEN) build src/gpui.agc --check
	for file in $(SOURCES); do $(AGENTICA) check $$file || exit 1; done
	cd rust && cargo fmt --check

clippy: deps
	cargo clippy $(IN_RUST) --all-targets -- -D warnings

unit: rust-test player-test

rust-test: deps
	cargo test $(IN_RUST)

player-test: deps
	cd examples/player && $(AGENTICA) test test

window: build window-test

# With the library that is in native/. On Linux the windows are on a virtual display. On macOS and Windows they are
# on the screen, for some seconds, and test_window.py, which needs X11, does not run.
ifeq ($(OS),Windows_NT)
window-test: deps
	AGENTICA="$(AGENTICA)" $(PYTHON) test/test_after.py -v
	AGENTICA="$(AGENTICA)" $(PYTHON) test/test_windows.py -v
else ifeq ($(shell uname -s),Darwin)
window-test: deps
	AGENTICA="$(AGENTICA)" $(PYTHON) test/test_after.py -v
else
window-test: deps
	AGENTICA="$(AGENTICA)" test/hidden.sh $(PYTHON) test/test_after.py -v
	AGENTICA="$(AGENTICA)" test/hidden.sh $(PYTHON) test/test_window.py -v
endif

# The archive of the library that is in native/, for a release.
pack: deps
	$(PYTHON) tools/release.py pack dist

# An app that adds the package, with the archive in dist/ or the release that agentica.toml names.
ifeq ($(OS),Windows_NT)
install-test:
	AGENTICA="$(AGENTICA)" $(PYTHON) test/test_install.py -v
else ifeq ($(shell uname -s),Darwin)
install-test:
	AGENTICA="$(AGENTICA)" $(PYTHON) test/test_install.py -v
else
install-test:
	AGENTICA="$(AGENTICA)" test/hidden.sh $(PYTHON) test/test_install.py -v
endif

# In agentica.toml, the libraries of the release native-VERSION in place of the files of native/.
name-release:
	gh release download native-$(VERSION) --repo $(REPOSITORY) --pattern '*.tar.gz' --clobber --dir dist/native-$(VERSION)
	$(PYTHON) tools/release.py manifest https://github.com/$(REPOSITORY)/releases/download/native-$(VERSION) dist/native-$(VERSION)
	$(AGENTICA) update
	cd examples/player && $(AGENTICA) update
	$(PYTHON) tools/release.py locks

# The player on this desktop, for example: make player ARGS=Music
player: build
	$(AGENTICA) examples/player/player.agc $(ARGS)

test: check unit window
