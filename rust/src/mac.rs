//! What GPUI does not do on macOS: it ends the loop of the app and leaves the process alive.

use std::sync::OnceLock;

use objc2::ffi::class_addMethod;
use objc2::runtime::{AnyClass, AnyObject, Imp, Sel};
use objc2::{MainThreadMarker, sel};
use objc2_app_kit::{NSApplication, NSEvent, NSEventModifierFlags, NSEventType, NSSavePanel, NSWorkspace};
use objc2_core_foundation::{CFArray, CFDictionary, CFNumber, CFRetained, CFString, CFType};
use objc2_core_graphics::{CGWindowListCopyWindowInfo, CGWindowListOption, kCGNullWindowID, kCGWindowOwnerPID};
use objc2_foundation::{NSNotificationCenter, NSPoint};

static ON_TERMINATE: OnceLock<fn()> = OnceLock::new();

/// Calls `then` when the system wants the app to quit (the Dock, a logout), and the process does not end with it. Call
/// it before the app runs, as AppKit may look at the methods of the delegate only once.
pub fn on_terminate(then: fn()) -> Result<(), &'static str> {
    let delegate = AnyClass::get(c"GPUIApplicationDelegate").ok_or("GPUI has no delegate for the app")?;
    ON_TERMINATE.set(then).map_err(|_| "the app has run already")?;
    let method: extern "C-unwind" fn(&AnyObject, Sel, &AnyObject) -> usize = should_terminate;
    // SAFETY: the runtime calls a method through its real type, which the encoding gives: an unsigned long from the
    // object, the selector and one more object.
    let method =
        unsafe { std::mem::transmute::<extern "C-unwind" fn(&AnyObject, Sel, &AnyObject) -> usize, Imp>(method) };
    let class = std::ptr::from_ref(delegate).cast_mut();
    // SAFETY: the class is registered, and the runtime takes new methods for such a class from any thread. The method
    // and its encoding agree.
    let added = unsafe { class_addMethod(class, sel!(applicationShouldTerminate:), method, c"Q@:@".as_ptr()) };
    // GPUI has the method then, and may end the process with it.
    if added.as_bool() { Ok(()) } else { Err("GPUI ends the app in a way of its own") }
}

extern "C-unwind" fn should_terminate(_: &AnyObject, _: Sel, _: &AnyObject) -> usize {
    const CANCEL: usize = 0;
    if let Some(then) = ON_TERMINATE.get() {
        then();
    }
    CANCEL
}

/// A dialog is no window of GPUI, which leaves it open.
pub fn close_dialogs() {
    let Some(main) = MainThreadMarker::new() else { return };
    let app = NSApplication::sharedApplication(main);
    for panel in app.windows().iter().filter_map(|window| window.downcast::<NSSavePanel>().ok()) {
        if !panel.isVisible() {
            continue;
        }
        // SAFETY: `cancel:` takes any sender, nil too.
        unsafe { panel.cancel(None) };
        panel.orderOut(None);
    }
}

/// Whether the system still shows a window of this process, also one that another package made. AppKit may say that a
/// window is closed before that.
pub fn on_screen() -> bool {
    let Some(windows) = CGWindowListCopyWindowInfo(CGWindowListOption::OptionOnScreenOnly, kCGNullWindowID) else {
        return false;
    };
    // SAFETY: the system says that the list has dictionaries, and that their keys are strings.
    let windows = unsafe { CFRetained::cast_unchecked::<CFArray<CFDictionary<CFString, CFType>>>(windows) };
    // SAFETY: a constant of the system, which never changes.
    let owner = unsafe { kCGWindowOwnerPID };
    let own = i64::from(std::process::id());
    windows.iter().any(|window| {
        let owner = window.get(owner).and_then(|owner| owner.downcast::<CFNumber>().ok());
        owner.and_then(|owner| owner.as_i64()) == Some(own)
    })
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

/// GPUI leaves its delegate, which panics without GPUI, to the next loop of the process. Call it when `run` returned.
pub fn forget_app() {
    let Some(main) = MainThreadMarker::new() else { return };
    let app = NSApplication::sharedApplication(main);
    let Some(delegate) = app.delegate() else { return };
    let delegate: &AnyObject = (*delegate).as_ref();
    for center in [NSNotificationCenter::defaultCenter(), NSWorkspace::sharedWorkspace().notificationCenter()] {
        // SAFETY: any object may be taken off, and this one is alive.
        unsafe { center.removeObserver(delegate) };
    }
    app.setDelegate(None);
}
