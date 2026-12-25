AGENTICA ?= agentica
PYTHON ?= python3

NATIVE_GEN = deps/native-gen/cli.agc
SOURCES = src/gpui.agc examples/counter.agc test/fixtures/contract.agc test/fixtures/deep.agc test/fixtures/pictures.agc test/fixtures/flips.agc examples/player/player.agc

MINIAUDIO = examples/player/native/miniaudio.h
MINIAUDIO_COMMIT = 877ea4a7c2601c7b0f2a44e83dfac42e6470fea6
MINIAUDIO_SHA256 = 6b376c7fbb1352ba1e0e432ab66069b335ea9405e45cb6c30b97ef0f3c9c3e0e

.PHONY: deps build check unit window test

deps: $(MINIAUDIO)
	$(AGENTICA) install
	cd examples/player && $(AGENTICA) install

# miniaudio 0.11.26.
$(MINIAUDIO):
	curl -fsSL --retry 5 --retry-all-errors -o $@.part https://raw.githubusercontent.com/mackron/miniaudio/$(MINIAUDIO_COMMIT)/miniaudio.h
	echo "$(MINIAUDIO_SHA256)  $@.part" | sha256sum -c -
	mv $@.part $@

# Builds the Rust library into native/.
build: deps
	$(AGENTICA) $(NATIVE_GEN) build src/gpui.agc

check: deps
	$(AGENTICA) fmt --check src test examples
	$(AGENTICA) $(NATIVE_GEN) build src/gpui.agc --check
	$(AGENTICA) $(NATIVE_GEN) examples/player/sound.agc --output examples/player/native/sound_native.h --check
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
