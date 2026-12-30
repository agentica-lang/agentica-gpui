//! The lines of a tree, as `pkg/ui/wire` numbers them, back into a tree.

use std::hash::{DefaultHasher, Hash, Hasher};

use gpui::SharedString;

use crate::gpui_window_native::Line;

const ENABLED: i64 = 1;
const STRONG: i64 = 2;
const MIDDLE: i64 = 4;
const END: i64 = 8;

/// GPUI draws a tree by recursion. One this deep takes under 2 MiB of the stack on Linux, and `test_after.py` draws it
/// with 4 MiB on macOS, where the main thread has 8.
const DEEPEST: usize = 200;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Kind {
    Row,
    Col,
    Box,
    Spacer,
    Scroll,
    Text,
    Button,
    Toggle,
    Checkbox,
    Choice,
    Slider,
    Progress,
    Field,
    Web,
    Image,
    IconButton,
    Canvas,
}

const KINDS: [Kind; 17] = [
    Kind::Row,
    Kind::Col,
    Kind::Box,
    Kind::Spacer,
    Kind::Scroll,
    Kind::Text,
    Kind::Button,
    Kind::Toggle,
    Kind::Checkbox,
    Kind::Choice,
    Kind::Slider,
    Kind::Progress,
    Kind::Field,
    Kind::Web,
    Kind::Image,
    Kind::IconButton,
    Kind::Canvas,
];

impl Kind {
    fn texts(self) -> usize {
        match self {
            Kind::Scroll | Kind::Text | Kind::Button | Kind::Toggle | Kind::Checkbox => 1,
            Kind::Web | Kind::Image | Kind::IconButton | Kind::Canvas => 2,
            Kind::Field => 3,
            Kind::Row | Kind::Col | Kind::Box | Kind::Spacer | Kind::Choice | Kind::Slider | Kind::Progress => 0,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Align {
    Start,
    Middle,
    End,
}

/// A widget. `number` is the place of its line, which its events carry. `place` names it from one tree to the next: the
/// same kind in the same place of the tree, and the same key for a scroll.
#[derive(Clone, Debug, PartialEq)]
pub struct Node {
    pub kind: Kind,
    pub number: i64,
    pub place: u64,
    pub enabled: bool,
    pub strong: bool,
    pub align: Align,
    pub fills: bool,
    pub value: i64,
    pub texts: Vec<SharedString>,
    pub children: Vec<Node>,
}

impl Node {
    /// The keys of the canvases in it.
    pub fn canvases(&self) -> Vec<SharedString> {
        fn collect(node: &Node, keys: &mut Vec<SharedString>) {
            if node.kind == Kind::Canvas {
                keys.push(node.texts[0].clone());
            }
            node.children.iter().for_each(|child| collect(child, keys));
        }
        let mut keys = Vec::new();
        collect(self, &mut keys);
        keys
    }
}

pub fn tree(lines: Vec<Line>) -> Result<Node, String> {
    let mut lines = (0..).zip(lines);
    let root = node(&mut lines, 0, 0, 1)?;
    match lines.next() {
        Some((number, _)) => Err(format!("line {number} is outside the tree")),
        None => Ok(root),
    }
}

fn node(lines: &mut impl Iterator<Item = (i64, Line)>, parent: u64, index: i64, depth: usize) -> Result<Node, String> {
    if depth > DEEPEST {
        return Err(format!("the tree is deeper than {DEEPEST}"));
    }
    let (number, line) = lines.next().ok_or("the tree ends before its last widget")?;
    let kind = usize::try_from(line.kind).ok().and_then(|at| KINDS.get(at)).copied();
    let kind = kind.ok_or_else(|| format!("line {number} has the unknown kind {}", line.kind))?;
    if line.texts.len() < kind.texts() {
        return Err(format!("line {number} has {} texts, and a {kind:?} needs {}", line.texts.len(), kind.texts()));
    }

    let mut place = DefaultHasher::new();
    (parent, index, kind).hash(&mut place);
    if kind == Kind::Scroll {
        line.texts[0].hash(&mut place);
    }
    let place = place.finish();

    Ok(Node {
        kind,
        number,
        place,
        enabled: line.flags & ENABLED != 0,
        strong: line.flags & STRONG != 0,
        align: match line.flags {
            flags if flags & MIDDLE != 0 => Align::Middle,
            flags if flags & END != 0 => Align::End,
            _ => Align::Start,
        },
        fills: line.fills,
        value: line.value,
        children: (0..line.children).map(|index| node(lines, place, index, depth + 1)).collect::<Result<_, _>>()?,
        texts: line.texts.into_iter().map(SharedString::from).collect(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn line(kind: i64, children: i64, texts: &[&str]) -> Line {
        let texts = texts.iter().map(|text| text.to_string()).collect();
        Line { kind, flags: 0, fills: false, value: 0, children, texts }
    }

    #[test]
    fn numbers_each_widget_by_its_line() {
        let lines = vec![
            line(1, 3, &[]),
            line(0, 1, &[]),
            line(5, 0, &["a title"]),
            Line { flags: ENABLED | STRONG, ..line(6, 0, &["Go"]) },
            Line { flags: ENABLED, value: 250, fills: true, ..line(10, 0, &[]) },
        ];
        let root = tree(lines).unwrap();

        let numbers: Vec<_> = root.children.iter().map(|child| (child.number, child.kind)).collect();
        assert_eq!(numbers, [(1, Kind::Row), (3, Kind::Button), (4, Kind::Slider)]);
        assert_eq!(root.children[0].children[0].texts, ["a title"]);
        assert!(root.children[1].enabled && root.children[1].strong);
        assert_eq!((root.children[2].value, root.children[2].fills), (250, true));
    }

    #[test]
    fn keeps_the_place_of_a_widget_until_its_kind_or_the_key_above_it_changes() {
        let place = |key: &str, before: i64, kind: i64| {
            let lines = vec![line(4, 1, &[key]), line(1, 2, &[]), line(before, 0, &["x"]), line(kind, 0, &["y"])];
            tree(lines).unwrap().children[0].children[1].place
        };
        assert_eq!(place("list", 5, 7), place("list", 6, 7));
        assert_ne!(place("list", 5, 7), place("list", 5, 8));
        assert_ne!(place("list", 5, 7), place("other", 5, 7));
    }

    #[test]
    fn refuses_lines_that_are_not_one_tree() {
        assert!(tree(vec![]).is_err());
        assert!(tree(vec![line(1, 2, &[]), line(3, 0, &[])]).is_err());
        assert!(tree(vec![line(3, 0, &[]), line(3, 0, &[])]).is_err());
        assert!(tree(vec![line(17, 0, &[])]).is_err());
        assert!(tree(vec![line(-1, 0, &[])]).is_err());
        assert!(tree(vec![line(6, 0, &[])]).is_err());

        let nested = |depth: usize| {
            let mut lines: Vec<_> = (1..depth).map(|_| line(2, 1, &[])).collect();
            lines.push(line(3, 0, &[]));
            tree(lines)
        };
        assert!(nested(DEEPEST).is_ok());
        assert_eq!(nested(DEEPEST + 1), Err("the tree is deeper than 200".to_string()));
    }
}
