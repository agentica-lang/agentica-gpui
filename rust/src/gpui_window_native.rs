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
#[allow(clippy::type_complexity, clippy::upper_case_acronyms, clippy::large_enum_variant, clippy::enum_variant_names)]
pub enum Said {
    Nothing,
    Closing,
    Used(i64, i64, i64, i64),
}

impl<'a> Decoder<'a> for Said {
    fn type_name() -> String {
        "Said".to_string()
    }

    fn decode(term: Term<'a>) -> Result<Self, DecodeError> {
        match term.get_variant(1) {
            Some(0) => Ok(Said::Nothing),
            Some(1) => Ok(Said::Closing),
            Some(2) => Ok(Said::Used(term.decode_payload::<Self, _>(1, "Used", 0)?, term.decode_payload::<Self, _>(1, "Used", 1)?, term.decode_payload::<Self, _>(1, "Used", 2)?, term.decode_payload::<Self, _>(1, "Used", 3)?)),
            _ => Err(DecodeError::expected::<Self>()),
        }
    }
}

impl Encoder for Said {
    fn encode<'b>(&self, env: Env<'b>) -> Term<'b> {
        match self {
            Said::Nothing => env.make_enum(1, 0, &[]),
            Said::Closing => env.make_enum(1, 1, &[]),
            Said::Used(p0, p1, p2, p3) => env.make_enum(1, 2, &[p0.encode(env), p1.encode(env), p2.encode(env), p3.encode(env)]),
        }
    }
}

/// The functions of `extern module "gpui_window"`, which the module implements. A method fails
/// its call with `Err(Raise)`; an Agentica `Result` is the value inside `Ok`.
#[allow(clippy::type_complexity, clippy::too_many_arguments, clippy::needless_lifetimes)]
pub trait GpuiWindowNative {
    type Window: Send + Sync + 'static;
    fn open_window(env: Env<'_>, title: String, width: i64, height: i64) -> Result<Result<ResourceArc<Self::Window>, String>, Raise>;
    /// The descriptor that can be read while `said` has something to give.
    fn signal(env: Env<'_>, window: ResourceArc<Self::Window>) -> Result<i64, Raise>;
    /// Shows the tree, or the last one again when `lines` is none, and gives its version.
    fn show(env: Env<'_>, window: ResourceArc<Self::Window>, lines: Option<Vec<Line>>, heard: i64) -> Result<Result<i64, String>, Raise>;
    fn said(env: Env<'_>, window: ResourceArc<Self::Window>) -> Result<Result<Said, String>, Raise>;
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

/// The tables of the module: `agentica_native::export!(module::<Impl>());` with `Impl` the type that implements
/// `GpuiWindowNative`.
pub fn module<I: GpuiWindowNative>() -> Module {
    Module::new("gpui_window")
        .function("open_window", "(String, Int, Int) -> Result[Window]", native_open_window::<I>, Mode::Dirty)
        .function("signal", "(Window) -> Int", native_signal::<I>, Mode::Short)
        .function("show", "(Window, Optional[List[Line]], Int) -> Result[Int]", native_show::<I>, Mode::Short)
        .function("said", "(Window) -> Result[Said]", native_said::<I>, Mode::Short)
        .struct_type("Line", "kind: Int, flags: Int, fills: Bool, value: Int, children: Int, texts: List[String]")
        .enum_type("Said", "Nothing | Closing | Used(Int, Int, Int, Int)")
        .resource::<I::Window>("Window")
}
