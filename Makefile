AGENTICA ?= agentica
PYTHON ?= python3

# rustup's cargo before a system or MacPorts one: rust-toolchain.toml names the version to build with, and no
# need to remove the other cargo for that.
ifneq (,$(wildcard $(HOME)/.cargo/bin/cargo))
export PATH := $(HOME)/.cargo/bin:$(PATH)
endif

NATIVE_GEN = deps/native-gen/cli.agc
SOURCES = src/gpui.agc examples/counter.agc test/fixtures/contract.agc test/fixtures/deep.agc test/fixtures/pictures.agc test/fixtures/flips.agc test/fixtures/files.agc test/fixtures/canvas.agc examples/player/player.agc

.PHONY: deps build check unit window test player

deps:
	$(AGENTICA) install
	cd examples/player && $(AGENTICA) install

# Builds the Rust library into native/.
build: deps
	$(AGENTICA) $(NATIVE_GEN) build src/gpui.agc

check: deps
	$(AGENTICA) fmt --check src test examples
	$(AGENTICA) $(NATIVE_GEN) build src/gpui.agc --check
	for file in $(SOURCES); do $(AGENTICA) check $$file || exit 1; done
	cd rust && cargo fmt --check
	cargo clippy --locked --release --all-targets --manifest-path rust/Cargo.toml -- -D warnings

unit: deps
	cargo test --locked --release --manifest-path rust/Cargo.toml
	cd examples/player && $(AGENTICA) test test

# Opens windows on a virtual display only. On macOS there is no virtual X display for GPUI, so the window
# tests (X11/XTest) are skipped there; `make player` is the smoke test of a real window.
window: build
	@if [ "$$(uname -s)" = Darwin ]; then echo "window tests need Linux/X11: skipped on macOS"; \
	else AGENTICA="$(AGENTICA)" test/hidden.sh $(PYTHON) test/test_window.py -v; fi

# Runs the player on this desktop (Wayland/X11 on Linux, the macOS session). With a folder, a file or an
# .m3u8 list: make player ARGS=/path/to/music
player: build
	cd examples/player && $(AGENTICA) player.agc $(ARGS)

test: check unit window
