//! What GPUI does not do on macOS: it ends the loop of the app and leaves the process alive.

use std::sync::OnceLock;

use objc2::ffi::class_addMethod;
use objc2::runtime::{AnyClass, AnyObject, Imp, Sel};
use objc2::{MainThreadMarker, sel};
use objc2_app_kit::{NSApplication, NSEvent, NSEventModifierFlags, NSEventType};
use objc2_foundation::NSPoint;

static ON_TERMINATE: OnceLock<fn()> = OnceLock::new();

/// Calls `then` when the system wants the app to quit (the Dock, a logout), and the process does not end with it. Call
/// it before the app runs, as AppKit may look at the methods of the delegate only once.
pub fn on_terminate(then: fn()) {
    let Some(delegate) = AnyClass::get(c"GPUIApplicationDelegate") else { return };
    if ON_TERMINATE.set(then).is_err() {
        return;
    }
    let method: extern "C-unwind" fn(&AnyObject, Sel, &AnyObject) -> usize = should_terminate;
    // SAFETY: the runtime calls a method through its real type, which the encoding gives: an unsigned long from the
    // object, the selector and one more object.
    let method =
        unsafe { std::mem::transmute::<extern "C-unwind" fn(&AnyObject, Sel, &AnyObject) -> usize, Imp>(method) };
    let class = std::ptr::from_ref(delegate).cast_mut();
    // SAFETY: the class is registered, and the runtime takes new methods for such a class from any thread. GPUI has no
    // method of this name, and with one this would change nothing.
    unsafe { class_addMethod(class, sel!(applicationShouldTerminate:), method, c"Q@:@".as_ptr()) };
}

extern "C-unwind" fn should_terminate(_: &AnyObject, _: Sel, _: &AnyObject) -> usize {
    const CANCEL: usize = 0;
    if let Some(then) = ON_TERMINATE.get() {
        then();
    }
    CANCEL
}

/// Makes `run` of the app return. The loop looks only after an event, so it gets one.
pub fn stop() {
    let Some(main) = MainThreadMarker::new() else { return };
    let app = NSApplication::sharedApplication(main);
    app.stop(None);
    let event = NSEvent::otherEventWithType_location_modifierFlags_timestamp_windowNumber_context_subtype_data1_data2(
        NSEventType::ApplicationDefined,
        NSPoint::ZERO,
        NSEventModifierFlags::empty(),
        0.0,
        0,
        None,
        0,
        0,
        0,
    );
    if let Some(event) = event {
        app.postEvent_atStart(&event, true);
    }
}
