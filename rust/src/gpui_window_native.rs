// The Rust side of `extern module "gpui_window"` in gpui.agc, made by native-gen.
// Do not edit it: change the .agc and make it again.

#[allow(unused_imports)]
use ::agentica_native::{DecodeError, Decoder, Encoder, Env, Mode, Module, Raise, ResourceArc, Term, sys, types};

#[derive(Clone, Debug, PartialEq)]
#[allow(clippy::type_complexity, clippy::upper_case_acronyms)]
pub struct Line {
    pub kind: i64,
    pub flags: i64,
    pub fills: bool,
    pub value: i64,
    pub children: i64,
    pub texts: Vec<String>,
}

impl<'a> Decoder<'a> for Line {
    fn type_name() -> String {
        "Line".to_string()
    }

    fn decode(term: Term<'a>) -> Result<Self, DecodeError> {
        Ok(Line {
            kind: term.decode_field::<Self, _>(0, 0, "kind")?,
            flags: term.decode_field::<Self, _>(0, 1, "flags")?,
            fills: term.decode_field::<Self, _>(0, 2, "fills")?,
            value: term.decode_field::<Self, _>(0, 3, "value")?,
            children: term.decode_field::<Self, _>(0, 4, "children")?,
            texts: term.decode_field::<Self, _>(0, 5, "texts")?,
        })
    }
}

impl Encoder for Line {
    fn encode<'b>(&self, env: Env<'b>) -> Term<'b> {
        env.make_struct(0, &[self.kind.encode(env), self.flags.encode(env), self.fills.encode(env), self.value.encode(env), self.children.encode(env), self.texts.encode(env)])
    }
}

#[derive(Clone, Debug, PartialEq)]
#[allow(clippy::type_complexity, clippy::upper_case_acronyms)]
pub struct Picture {
    pub key: String,
    pub shapes: Vec<Shape>,
}

impl<'a> Decoder<'a> for Picture {
    fn type_name() -> String {
        "Picture".to_string()
    }

    fn decode(term: Term<'a>) -> Result<Self, DecodeError> {
        Ok(Picture {
            key: term.decode_field::<Self, _>(1, 0, "key")?,
            shapes: term.decode_field::<Self, _>(1, 1, "shapes")?,
        })
    }
}

impl Encoder for Picture {
    fn encode<'b>(&self, env: Env<'b>) -> Term<'b> {
        env.make_struct(1, &[self.key.encode(env), self.shapes.encode(env)])
    }
}

#[derive(Clone, Debug, PartialEq)]
#[allow(clippy::type_complexity, clippy::upper_case_acronyms, clippy::large_enum_variant, clippy::enum_variant_names)]
pub enum Shape {
    Rect(f64, f64, f64, f64, f64, i64),
    Circle(f64, f64, f64, i64),
    Line(f64, f64, f64, f64, f64, i64),
    Polygon(Vec<f64>, i64),
}

impl<'a> Decoder<'a> for Shape {
    fn type_name() -> String {
        "Shape".to_string()
    }

    fn decode(term: Term<'a>) -> Result<Self, DecodeError> {
        match term.get_variant(2) {
            Some(0) => Ok(Shape::Rect(term.decode_payload::<Self, _>(2, "Rect", 0)?, term.decode_payload::<Self, _>(2, "Rect", 1)?, term.decode_payload::<Self, _>(2, "Rect", 2)?, term.decode_payload::<Self, _>(2, "Rect", 3)?, term.decode_payload::<Self, _>(2, "Rect", 4)?, term.decode_payload::<Self, _>(2, "Rect", 5)?)),
            Some(1) => Ok(Shape::Circle(term.decode_payload::<Self, _>(2, "Circle", 0)?, term.decode_payload::<Self, _>(2, "Circle", 1)?, term.decode_payload::<Self, _>(2, "Circle", 2)?, term.decode_payload::<Self, _>(2, "Circle", 3)?)),
            Some(2) => Ok(Shape::Line(term.decode_payload::<Self, _>(2, "Line", 0)?, term.decode_payload::<Self, _>(2, "Line", 1)?, term.decode_payload::<Self, _>(2, "Line", 2)?, term.decode_payload::<Self, _>(2, "Line", 3)?, term.decode_payload::<Self, _>(2, "Line", 4)?, term.decode_payload::<Self, _>(2, "Line", 5)?)),
            Some(3) => Ok(Shape::Polygon(term.decode_payload::<Self, _>(2, "Polygon", 0)?, term.decode_payload::<Self, _>(2, "Polygon", 1)?)),
            _ => Err(DecodeError::expected::<Self>()),
        }
    }
}

impl Encoder for Shape {
    fn encode<'b>(&self, env: Env<'b>) -> Term<'b> {
        match self {
            Shape::Rect(p0, p1, p2, p3, p4, p5) => env.make_enum(2, 0, &[p0.encode(env), p1.encode(env), p2.encode(env), p3.encode(env), p4.encode(env), p5.encode(env)]),
            Shape::Circle(p0, p1, p2, p3) => env.make_enum(2, 1, &[p0.encode(env), p1.encode(env), p2.encode(env), p3.encode(env)]),
            Shape::Line(p0, p1, p2, p3, p4, p5) => env.make_enum(2, 2, &[p0.encode(env), p1.encode(env), p2.encode(env), p3.encode(env), p4.encode(env), p5.encode(env)]),
            Shape::Polygon(p0, p1) => env.make_enum(2, 3, &[p0.encode(env), p1.encode(env)]),
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
#[allow(clippy::type_complexity, clippy::upper_case_acronyms, clippy::large_enum_variant, clippy::enum_variant_names)]
pub enum Said {
    Nothing,
    Closing,
    Used(i64, i64, i64, i64),
    Dropped(Vec<String>),
}

impl<'a> Decoder<'a> for Said {
    fn type_name() -> String {
        "Said".to_string()
    }

    fn decode(term: Term<'a>) -> Result<Self, DecodeError> {
        match term.get_variant(3) {
            Some(0) => Ok(Said::Nothing),
            Some(1) => Ok(Said::Closing),
            Some(2) => Ok(Said::Used(term.decode_payload::<Self, _>(3, "Used", 0)?, term.decode_payload::<Self, _>(3, "Used", 1)?, term.decode_payload::<Self, _>(3, "Used", 2)?, term.decode_payload::<Self, _>(3, "Used", 3)?)),
            Some(3) => Ok(Said::Dropped(term.decode_payload::<Self, _>(3, "Dropped", 0)?)),
            _ => Err(DecodeError::expected::<Self>()),
        }
    }
}

impl Encoder for Said {
    fn encode<'b>(&self, env: Env<'b>) -> Term<'b> {
        match self {
            Said::Nothing => env.make_enum(3, 0, &[]),
            Said::Closing => env.make_enum(3, 1, &[]),
            Said::Used(p0, p1, p2, p3) => env.make_enum(3, 2, &[p0.encode(env), p1.encode(env), p2.encode(env), p3.encode(env)]),
            Said::Dropped(p0) => env.make_enum(3, 3, &[p0.encode(env)]),
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
#[allow(clippy::type_complexity, clippy::upper_case_acronyms, clippy::large_enum_variant, clippy::enum_variant_names)]
pub enum Question {
    Files,
    Folder,
    Save(String, String),
}

impl<'a> Decoder<'a> for Question {
    fn type_name() -> String {
        "Question".to_string()
    }

    fn decode(term: Term<'a>) -> Result<Self, DecodeError> {
        match term.get_variant(4) {
            Some(0) => Ok(Question::Files),
            Some(1) => Ok(Question::Folder),
            Some(2) => Ok(Question::Save(term.decode_payload::<Self, _>(4, "Save", 0)?, term.decode_payload::<Self, _>(4, "Save", 1)?)),
            _ => Err(DecodeError::expected::<Self>()),
        }
    }
}

impl Encoder for Question {
    fn encode<'b>(&self, env: Env<'b>) -> Term<'b> {
        match self {
            Question::Files => env.make_enum(4, 0, &[]),
            Question::Folder => env.make_enum(4, 1, &[]),
            Question::Save(p0, p1) => env.make_enum(4, 2, &[p0.encode(env), p1.encode(env)]),
        }
    }
}

/// The functions of `extern module "gpui_window"`, which the module implements. A method fails
/// its call with `Err(Raise)`; an Agentica `Result` is the value inside `Ok`.
#[allow(clippy::type_complexity, clippy::too_many_arguments, clippy::needless_lifetimes)]
pub trait GpuiWindowNative {
    type Handle: Send + Sync + 'static;
    type Dialog: Send + Sync + 'static;
    fn open_window(env: Env<'_>, title: String, width: i64, height: i64) -> Result<Result<ResourceArc<Self::Handle>, String>, Raise>;
    /// Runs the loop of the window on the first thread of the process, which macOS needs for it. On Linux the loop
    /// already runs since `open_window` opened it, and this returns at once.
    fn run_loop(env: Env<'_>, window: ResourceArc<Self::Handle>) -> Result<(), Raise>;
    /// Waits until the loop has the window open, or gives the error it gave.
    fn wait_opened(env: Env<'_>, window: ResourceArc<Self::Handle>) -> Result<Result<(), String>, Raise>;
    /// The descriptor that can be read while `said` has something to give.
    fn signal(env: Env<'_>, window: ResourceArc<Self::Handle>) -> Result<i64, Raise>;
    /// Shows the tree, or the last one again when `lines` is none, and gives its version.
    fn show(env: Env<'_>, window: ResourceArc<Self::Handle>, lines: Option<Vec<Line>>, heard: i64) -> Result<Result<i64, String>, Raise>;
    /// Shows the shapes of these canvases, and the others stay as they are.
    fn paint(env: Env<'_>, window: ResourceArc<Self::Handle>, pictures: Vec<Picture>) -> Result<(), Raise>;
    fn said(env: Env<'_>, window: ResourceArc<Self::Handle>) -> Result<Result<Said, String>, Raise>;
    fn ask(env: Env<'_>, window: ResourceArc<Self::Handle>, question: Question) -> Result<Result<ResourceArc<Self::Dialog>, String>, Raise>;
    /// The descriptor that can be read once `answered` has the answer.
    fn answer_signal(env: Env<'_>, dialog: ResourceArc<Self::Dialog>) -> Result<i64, Raise>;
    fn answered(env: Env<'_>, dialog: ResourceArc<Self::Dialog>) -> Result<Result<Vec<String>, String>, Raise>;
}

unsafe extern "C" fn native_open_window<I: GpuiWindowNative>(
    env: *mut sys::an_env,
    argc: core::ffi::c_int,
    argv: *const sys::an_term,
) -> sys::an_term {
    // SAFETY: the VM calls it through the table of `module`, with its own env and arguments, in the
    // row's mode.
    unsafe {
        ::agentica_native::call(env, argc, argv, Mode::Dirty, types(), |env, args| {
            Ok(I::open_window(env, args.decode(0)?, args.decode(1)?, args.decode(2)?)?.encode(env))
        })
    }
}

unsafe extern "C" fn native_run_loop<I: GpuiWindowNative>(
    env: *mut sys::an_env,
    argc: core::ffi::c_int,
    argv: *const sys::an_term,
) -> sys::an_term {
    // SAFETY: the VM calls it through the table of `module`, with its own env and arguments, in the
    // row's mode.
    unsafe {
        ::agentica_native::call(env, argc, argv, Mode::Main, types(), |env, args| {
            Ok(I::run_loop(env, args.decode(0)?)?.encode(env))
        })
    }
}

unsafe extern "C" fn native_wait_opened<I: GpuiWindowNative>(
    env: *mut sys::an_env,
    argc: core::ffi::c_int,
    argv: *const sys::an_term,
) -> sys::an_term {
    // SAFETY: the VM calls it through the table of `module`, with its own env and arguments, in the
    // row's mode.
    unsafe {
        ::agentica_native::call(env, argc, argv, Mode::Dirty, types(), |env, args| {
            Ok(I::wait_opened(env, args.decode(0)?)?.encode(env))
        })
    }
}

unsafe extern "C" fn native_signal<I: GpuiWindowNative>(
    env: *mut sys::an_env,
    argc: core::ffi::c_int,
    argv: *const sys::an_term,
) -> sys::an_term {
    // SAFETY: the VM calls it through the table of `module`, with its own env and arguments, in the
    // row's mode.
    unsafe {
        ::agentica_native::call(env, argc, argv, Mode::Short, types(), |env, args| {
            Ok(I::signal(env, args.decode(0)?)?.encode(env))
        })
    }
}

unsafe extern "C" fn native_show<I: GpuiWindowNative>(
    env: *mut sys::an_env,
    argc: core::ffi::c_int,
    argv: *const sys::an_term,
) -> sys::an_term {
    // SAFETY: the VM calls it through the table of `module`, with its own env and arguments, in the
    // row's mode.
    unsafe {
        ::agentica_native::call(env, argc, argv, Mode::Short, types(), |env, args| {
            Ok(I::show(env, args.decode(0)?, args.decode(1)?, args.decode(2)?)?.encode(env))
        })
    }
}

unsafe extern "C" fn native_paint<I: GpuiWindowNative>(
    env: *mut sys::an_env,
    argc: core::ffi::c_int,
    argv: *const sys::an_term,
) -> sys::an_term {
    // SAFETY: the VM calls it through the table of `module`, with its own env and arguments, in the
    // row's mode.
    unsafe {
        ::agentica_native::call(env, argc, argv, Mode::Short, types(), |env, args| {
            Ok(I::paint(env, args.decode(0)?, args.decode(1)?)?.encode(env))
        })
    }
}

unsafe extern "C" fn native_said<I: GpuiWindowNative>(
    env: *mut sys::an_env,
    argc: core::ffi::c_int,
    argv: *const sys::an_term,
) -> sys::an_term {
    // SAFETY: the VM calls it through the table of `module`, with its own env and arguments, in the
    // row's mode.
    unsafe {
        ::agentica_native::call(env, argc, argv, Mode::Short, types(), |env, args| {
            Ok(I::said(env, args.decode(0)?)?.encode(env))
        })
    }
}

unsafe extern "C" fn native_ask<I: GpuiWindowNative>(
    env: *mut sys::an_env,
    argc: core::ffi::c_int,
    argv: *const sys::an_term,
) -> sys::an_term {
    // SAFETY: the VM calls it through the table of `module`, with its own env and arguments, in the
    // row's mode.
    unsafe {
        ::agentica_native::call(env, argc, argv, Mode::Short, types(), |env, args| {
            Ok(I::ask(env, args.decode(0)?, args.decode(1)?)?.encode(env))
        })
    }
}

unsafe extern "C" fn native_answer_signal<I: GpuiWindowNative>(
    env: *mut sys::an_env,
    argc: core::ffi::c_int,
    argv: *const sys::an_term,
) -> sys::an_term {
    // SAFETY: the VM calls it through the table of `module`, with its own env and arguments, in the
    // row's mode.
    unsafe {
        ::agentica_native::call(env, argc, argv, Mode::Short, types(), |env, args| {
            Ok(I::answer_signal(env, args.decode(0)?)?.encode(env))
        })
    }
}

unsafe extern "C" fn native_answered<I: GpuiWindowNative>(
    env: *mut sys::an_env,
    argc: core::ffi::c_int,
    argv: *const sys::an_term,
) -> sys::an_term {
    // SAFETY: the VM calls it through the table of `module`, with its own env and arguments, in the
    // row's mode.
    unsafe {
        ::agentica_native::call(env, argc, argv, Mode::Short, types(), |env, args| {
            Ok(I::answered(env, args.decode(0)?)?.encode(env))
        })
    }
}

/// The tables of the module: `agentica_native::export!(module::<Impl>());` with `Impl` the type that implements
/// `GpuiWindowNative`.
pub fn module<I: GpuiWindowNative>() -> Module {
    Module::new("gpui_window")
        .function("open_window", "(String, Int, Int) -> Result[Handle]", native_open_window::<I>, Mode::Dirty)
        .function("run_loop", "(Handle) -> Void", native_run_loop::<I>, Mode::Main)
        .function("wait_opened", "(Handle) -> Result[Void]", native_wait_opened::<I>, Mode::Dirty)
        .function("signal", "(Handle) -> Int", native_signal::<I>, Mode::Short)
        .function("show", "(Handle, Optional[List[Line]], Int) -> Result[Int]", native_show::<I>, Mode::Short)
        .function("paint", "(Handle, List[Picture]) -> Void", native_paint::<I>, Mode::Short)
        .function("said", "(Handle) -> Result[Said]", native_said::<I>, Mode::Short)
        .function("ask", "(Handle, Question) -> Result[Dialog]", native_ask::<I>, Mode::Short)
        .function("answer_signal", "(Dialog) -> Int", native_answer_signal::<I>, Mode::Short)
        .function("answered", "(Dialog) -> Result[List[String]]", native_answered::<I>, Mode::Short)
        .struct_type("Line", "kind: Int, flags: Int, fills: Bool, value: Int, children: Int, texts: List[String]")
        .struct_type("Picture", "key: String, shapes: List[Shape]")
        .enum_type("Shape", "Rect(Float, Float, Float, Float, Float, Int) | Circle(Float, Float, Float, Int) | Line(Float, Float, Float, Float, Float, Int) | Polygon(List[Float], Int)")
        .enum_type("Said", "Nothing | Closing | Used(Int, Int, Int, Int) | Dropped(List[String])")
        .enum_type("Question", "Files | Folder | Save(String, String)")
        .resource::<I::Handle>("Handle")
        .resource::<I::Dialog>("Dialog")
}
