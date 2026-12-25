//! Draws a tree and turns the mouse into events.

use std::collections::HashMap;
use std::sync::Arc;

use gpui::{
    App, Bounds, Context, CursorStyle, DispatchPhase, Div, ElementId, Entity, FontWeight, Hitbox, HitboxBehavior,
    MouseButton, MouseDownEvent, MouseMoveEvent, Pixels, Render, SharedString, Stateful, Window, canvas, div, fill,
    point, prelude::*, px, relative, size,
};

use crate::link::{Link, Picture};
use crate::theme::Theme;
use crate::tree::{Align, Kind, Node};

const STEPS: f32 = 1000.0;
const KNOB: Pixels = px(14.0);
const RAIL: Pixels = px(4.0);

/// What the user did with a widget, until the app has answered the value with this number.
struct Held {
    serial: i64,
    value: i64,
}

pub struct View {
    link: Arc<Link>,
    picture: Option<Picture>,
    held: HashMap<u64, Held>,
    dragged: Option<u64>,
}

/// A widget of the tree that is on the screen, for its events.
#[derive(Clone, Copy)]
struct Target {
    version: i64,
    number: i64,
    place: u64,
}

impl View {
    pub fn new(link: Arc<Link>) -> Self {
        View { link, picture: None, held: HashMap::new(), dragged: None }
    }

    pub fn show(&mut self, picture: Picture) {
        self.held.retain(|_, held| held.serial > picture.heard);
        self.picture = Some(picture);
    }

    fn change(&mut self, target: Target, value: i64, cx: &mut Context<Self>) {
        let serial = self.link.change(target.version, target.number, value);
        self.held.insert(target.place, Held { serial, value });
        cx.notify();
    }

    /// The mouse gives many moves for one step of a slider, and only a new value is said.
    fn slide(&mut self, target: Target, shown: i64, value: i64, cx: &mut Context<Self>) {
        if self.held.get(&target.place).map_or(shown, |held| held.value) != value {
            self.change(target, value, cx);
        }
    }

    fn value(&self, node: &Node) -> i64 {
        self.held.get(&node.place).map_or(node.value, |held| held.value)
    }
}

impl Render for View {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let theme = Theme::of(window);
        let page = div().size_full().p_4().bg(theme.back).text_color(theme.text).text_sm();
        let page = page
            .on_mouse_up(MouseButton::Left, cx.listener(|view, _, _, _| view.dragged = None))
            .on_mouse_up_out(MouseButton::Left, cx.listener(|view, _, _, _| view.dragged = None));
        let Some(Picture { root, version, .. }) = self.picture.clone() else { return page };
        let painter = Painter { view: self, theme, version, entity: cx.entity() };
        let fills = root.fills || matches!(root.kind, Kind::Col | Kind::Scroll | Kind::Web);
        let widget = painter.widget(&root).min_h_0();
        page.flex().flex_col().child(if fills { widget.flex_1() } else { widget })
    }
}

struct Painter<'a> {
    view: &'a View,
    theme: Theme,
    version: i64,
    entity: Entity<View>,
}

impl Painter<'_> {
    fn widget(&self, node: &Node) -> Stateful<Div> {
        let shell = div().id(ElementId::Integer(node.place)).min_w_0();
        match node.kind {
            Kind::Row => shell.flex().items_center().gap_3().children(self.row(node)),
            Kind::Col => shell.flex().flex_col().gap_3().children(self.column(node)),
            Kind::Box => {
                let panel = shell.flex().flex_col().p_4().rounded_lg().border_1();
                panel
                    .border_color(self.theme.line)
                    .bg(self.theme.panel)
                    .children(self.column(node).into_iter().map(|child| child.flex_auto()))
            }
            Kind::Spacer => shell,
            Kind::Scroll => {
                let inside = div().flex().flex_col().flex_none().children(self.column(node));
                shell.flex().flex_col().overflow_y_scroll().child(inside)
            }
            Kind::Text => self.text(shell, node),
            Kind::Button => self.button(shell, node),
            Kind::Toggle => self.toggle(shell, node),
            Kind::Checkbox => self.checkbox(shell, node),
            Kind::Choice => self.choice(shell, node),
            Kind::Slider => {
                let shell = shell.min_w(px(80.0)).h(px(24.0)).child(self.slider(node));
                shell.when(!node.enabled, |shell| shell.opacity(0.5))
            }
            Kind::Progress => {
                let rail = div().w_full().h(RAIL).rounded_full().bg(self.theme.line);
                let done = div().h_full().rounded_full().bg(self.theme.accent).w(relative(share(node.value)));
                shell.min_w(px(80.0)).h(px(24.0)).flex().items_center().child(rail.child(done))
            }
            Kind::Field => self.missing(shell, "Text fields are not supported yet"),
            Kind::Web => self.missing(shell, "Web pages are not supported yet"),
        }
    }

    /// Each one as wide as it needs, and the last one gives way when they do not fit.
    fn row(&self, node: &Node) -> Vec<Stateful<Div>> {
        let last = node.children.len().saturating_sub(1);
        let part = |(at, child): (usize, &Node)| {
            let widget = self.widget(child);
            let widget = match child.kind {
                Kind::Col | Kind::Box | Kind::Scroll => widget.self_stretch(),
                _ => widget,
            };
            match child.kind {
                _ if child.fills => widget.flex_1(),
                Kind::Slider | Kind::Progress | Kind::Field | Kind::Web => widget.flex_1(),
                _ if at < last => widget.flex_none(),
                _ => widget,
            }
        };
        node.children.iter().enumerate().map(part).collect()
    }

    /// Each one with the whole width.
    fn column(&self, node: &Node) -> Vec<Stateful<Div>> {
        let part = |child: &Node| match child.kind {
            _ if child.fills => self.widget(child).flex_1().min_h_0(),
            Kind::Web => self.widget(child).flex_1().min_h_0(),
            _ => self.widget(child).flex_none(),
        };
        node.children.iter().map(part).collect()
    }

    fn text(&self, shell: Stateful<Div>, node: &Node) -> Stateful<Div> {
        let shell = match node.value {
            1 => shell.text_xl().font_weight(FontWeight::SEMIBOLD),
            2 => shell.text_xs().text_color(self.theme.note),
            _ => shell,
        };
        let shell = match node.align {
            Align::Start => shell,
            Align::Middle => shell.text_center(),
            Align::End => shell.text_right(),
        };
        shell.truncate().child(node.texts[0].clone())
    }

    fn missing(&self, shell: Stateful<Div>, text: &'static str) -> Stateful<Div> {
        shell.truncate().text_xs().text_color(self.theme.note).child(text)
    }

    fn button(&self, shell: Stateful<Div>, node: &Node) -> Stateful<Div> {
        let theme = self.theme;
        let (back, over, text, line) = match node.strong {
            true => (theme.accent, theme.accent_hover, theme.on_accent, theme.accent),
            false => (theme.control, theme.hover, theme.text, theme.line),
        };
        let button = shell
            .flex()
            .flex_col()
            .justify_center()
            .px_3()
            .py_1()
            .rounded_md()
            .border_1()
            .border_color(line)
            .bg(back)
            .text_color(text);
        let label = div().truncate().text_center().child(node.texts[0].clone());
        let (view, target) = (self.entity.clone(), self.target(node));
        usable(button.child(label), node, move |button| {
            button.hover(move |style| style.bg(over)).on_click(move |_, _, cx| {
                view.read(cx).link.press(target.version, target.number);
            })
        })
    }

    fn toggle(&self, shell: Stateful<Div>, node: &Node) -> Stateful<Div> {
        let on = self.view.value(node) != 0;
        let knob = div().size(px(16.0)).rounded_full().bg(self.theme.on_accent);
        let switch = div().flex_none().w(px(36.0)).h(px(20.0)).p(px(2.0)).rounded_full().flex();
        let switch = match on {
            true => switch.justify_end().bg(self.theme.accent),
            false => switch.bg(self.theme.note),
        };
        let label = div().truncate().child(node.texts[0].clone());
        let shell = shell.flex().items_center().justify_between().gap_3().child(label).child(switch.child(knob));
        usable(shell, node, |shell| self.sends(shell, node, i64::from(!on)))
    }

    fn checkbox(&self, shell: Stateful<Div>, node: &Node) -> Stateful<Div> {
        let on = self.view.value(node) != 0;
        let mark = div().flex_none().size(px(18.0)).rounded_sm().border_1().flex().items_center().justify_center();
        let mark = match on {
            true => mark.border_color(self.theme.accent).bg(self.theme.accent).text_color(self.theme.on_accent),
            false => mark.border_color(self.theme.note).bg(self.theme.control),
        };
        let label = div().truncate().child(node.texts[0].clone());
        let shell = shell.flex().items_center().gap_2().child(mark.text_xs().when(on, |mark| mark.child("✓")));
        usable(shell.child(label), node, |shell| self.sends(shell, node, i64::from(!on)))
    }

    fn choice(&self, shell: Stateful<Div>, node: &Node) -> Stateful<Div> {
        let theme = self.theme;
        let picked = self.view.value(node);
        let option = |(index, text): (i64, &SharedString)| {
            let option = div().id(ElementId::Integer(index as u64)).min_w_0().flex_auto().px_3().py_1().rounded_md();
            let label = div().truncate().text_center().child(text.clone());
            let option = option.flex().flex_col().justify_center().child(label);
            let option = match index == picked {
                true => option.bg(theme.accent).text_color(theme.on_accent),
                false => option,
            };
            if !node.enabled {
                return option;
            }
            let option = option.when(index != picked, |option| option.hover(move |style| style.bg(theme.hover)));
            self.sends(option.cursor_pointer(), node, index)
        };
        let options = shell.flex().gap_1().p_1().rounded_lg().border_1().border_color(theme.line).bg(theme.control);
        options.when(!node.enabled, |options| options.opacity(0.5)).children((0..).zip(&node.texts).map(option))
    }

    fn slider(&self, node: &Node) -> impl IntoElement + use<> {
        let theme = self.theme;
        let (view, target, enabled) = (self.entity.clone(), self.target(node), node.enabled);
        let value = self.view.value(node);
        let paint = move |bounds: Bounds<Pixels>, hitbox: Hitbox, window: &mut Window, _: &mut App| {
            let (start, width) = (bounds.left() + KNOB / 2.0, bounds.size.width - KNOB);
            let (middle, reach) = (bounds.center().y, width * share(value));
            let rail = |width| Bounds::new(point(start, middle - RAIL / 2.0), size(width, RAIL));
            let knob = Bounds::new(point(bounds.left() + reach, middle - KNOB / 2.0), size(KNOB, KNOB));
            window.paint_quad(fill(rail(width), theme.line).corner_radii(RAIL / 2.0));
            window.paint_quad(fill(rail(reach), theme.accent).corner_radii(RAIL / 2.0));
            window.paint_quad(fill(knob, theme.accent).corner_radii(KNOB / 2.0));
            if !enabled {
                return;
            }

            window.set_cursor_style(CursorStyle::PointingHand, &hitbox);
            let at = move |x: Pixels| (((x - start) / width).clamp(0.0, 1.0) * STEPS).round() as i64;
            let shown = view.clone();
            window.on_mouse_event(move |event: &MouseDownEvent, phase, window, cx| {
                if phase == DispatchPhase::Bubble && event.button == MouseButton::Left && hitbox.is_hovered(window) {
                    shown.update(cx, |view, cx| {
                        view.dragged = Some(target.place);
                        view.slide(target, value, at(event.position.x), cx);
                    });
                }
            });
            window.on_mouse_event(move |event: &MouseMoveEvent, phase, _, cx| {
                if phase != DispatchPhase::Bubble || view.read(cx).dragged != Some(target.place) {
                    return;
                }
                // The window manager can take the release, and then a move with no button is the first news of it.
                view.update(cx, |view, cx| match event.dragging() {
                    true => view.slide(target, value, at(event.position.x), cx),
                    false => view.dragged = None,
                });
            });
        };
        canvas(|bounds, window, _| window.insert_hitbox(bounds, HitboxBehavior::Normal), paint).size_full()
    }

    fn sends(&self, widget: Stateful<Div>, node: &Node, value: i64) -> Stateful<Div> {
        let (view, target) = (self.entity.clone(), self.target(node));
        widget.on_click(move |_, _, cx| view.update(cx, |view, cx| view.change(target, value, cx)))
    }

    fn target(&self, node: &Node) -> Target {
        Target { version: self.version, number: node.number, place: node.place }
    }
}

fn usable(widget: Stateful<Div>, node: &Node, use_it: impl FnOnce(Stateful<Div>) -> Stateful<Div>) -> Stateful<Div> {
    match node.enabled {
        true => use_it(widget.cursor_pointer()),
        false => widget.opacity(0.5),
    }
}

fn share(value: i64) -> f32 {
    value.clamp(0, 1000) as f32 / STEPS
}
