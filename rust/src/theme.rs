use gpui::{Rgba, Window, WindowAppearance, rgb};

#[derive(Clone, Copy)]
pub struct Theme {
    pub back: Rgba,
    pub panel: Rgba,
    pub control: Rgba,
    pub hover: Rgba,
    pub line: Rgba,
    pub text: Rgba,
    pub note: Rgba,
    pub accent: Rgba,
    pub accent_hover: Rgba,
    pub on_accent: Rgba,
}

impl Theme {
    pub fn of(window: &Window) -> Self {
        match window.appearance() {
            WindowAppearance::Light | WindowAppearance::VibrantLight => Theme {
                back: rgb(0xf6f6f7),
                panel: rgb(0xffffff),
                control: rgb(0xffffff),
                hover: rgb(0xececef),
                line: rgb(0xd9d9de),
                text: rgb(0x1c1c1f),
                note: rgb(0x6a6a73),
                accent: rgb(0x2f6fde),
                accent_hover: rgb(0x255fc4),
                on_accent: rgb(0xffffff),
            },
            WindowAppearance::Dark | WindowAppearance::VibrantDark => Theme {
                back: rgb(0x1b1b1e),
                panel: rgb(0x252529),
                control: rgb(0x2f2f34),
                hover: rgb(0x3a3a40),
                line: rgb(0x3f3f46),
                text: rgb(0xededf0),
                note: rgb(0x9d9da8),
                accent: rgb(0x3f7ef0),
                accent_hover: rgb(0x5a90f5),
                on_accent: rgb(0xffffff),
            },
        }
    }
}
