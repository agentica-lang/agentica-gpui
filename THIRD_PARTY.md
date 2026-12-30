# Third-party code

This repository holds no code of others. These come with a build:

| What | Used by | License |
|---|---|---|
| [GPUI](https://github.com/zed-industries/gpui) 0.3.0 | the package | Apache-2.0 |
| The crates of GPUI, listed in `rust/Cargo.lock` | the package | MIT, Apache-2.0, BSD, Zlib and similar; `option-ext` is MPL-2.0. On Linux `wayland-protocols-plasma` has code made from `blur.xml` of KDE, which is LGPL-2.1-or-later, copyright 2015 Martin Gräßlin and 2015 Marco Martin |
| `agentica-native`, of [native-gen](https://github.com/agentica-lang/packages/tree/main/native-gen) 0.7.0 | the package | MIT |
| [`audio`](https://www.agentica-lang.com/packages/audio/) 0.1.0, with [miniaudio](https://github.com/mackron/miniaudio) 0.11.26 | `examples/player` only | MIT; public domain or MIT-0 |

The archives of a release carry the notices of the crates that are in the library, in `NOTICES.txt` and `NOTICES-rust-library.html`, which `make pack` collects.
