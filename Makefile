AGENTICA ?= agentica
PYTHON ?= python3

NATIVE_GEN = deps/native-gen/cli.agc
SOURCES = src/gpui.agc examples/counter.agc test/fixtures/contract.agc test/fixtures/deep.agc test/fixtures/pictures.agc test/fixtures/flips.agc test/fixtures/files.agc test/fixtures/canvas.agc examples/player/player.agc

.PHONY: deps build check unit window test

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

# Opens windows on a virtual display only.
window: build
	AGENTICA="$(AGENTICA)" test/hidden.sh $(PYTHON) test/test_window.py -v

test: check unit window
