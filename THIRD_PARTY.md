# Third-party code

This repository holds no code of others. These come with a build:

| What | Used by | License |
|---|---|---|
| [GPUI](https://github.com/zed-industries/gpui) 0.3.0 | the package | Apache-2.0 |
| The crates of GPUI, listed in `rust/Cargo.lock` | the package | MIT, Apache-2.0, BSD, Zlib and similar; `option-ext` is MPL-2.0 |
| `agentica-native`, of [native-gen](https://github.com/agentica-lang/packages/tree/main/native-gen) 0.6.0 | the package | MIT |
| [miniaudio](https://github.com/mackron/miniaudio) 0.11.26 | `examples/player` only | public domain or MIT-0 |

`make deps` downloads miniaudio by commit and checks its SHA-256; its license is at the end of `miniaudio.h`. Who gives
away a built library has to add the notices of the crates that are in it.
