# Android terminal enhancements inspired by Termux

This fork's branch `android-terminal-termux-enhancements` ports terminal
behavior from termux-app (`termux-app/termux-shared` and `termux-app/app`) to
RustDesk's mobile Flutter terminal. The remote terminal protocol and Rust core
are unchanged.

## Features

### Zoom and font size

Termux zooms the terminal with pinch gestures (`onScale`, thresholds 0.9/1.1,
font size changes by 2) and with Ctrl+Alt+`+`/`-`. This fork ports both:

- Two-finger pinch on the terminal resizes the font without stealing
  single-finger taps, scrolling or selection (`TerminalPinchZoom`).
- Hardware shortcuts Ctrl+Alt+`+`/`-` zoom in/out; Ctrl+Alt+`V` pastes.
- Extra-key tool row has `A-` / `A+` buttons.
- Font size is clamped to 6..48, persisted in local option
  `terminal-font-size`, and resizes the remote PTY through xterm's resize path.

### Copy and paste

Termux shows a selection action mode (copy / paste / more) and supports large
extra-key paste buttons. This fork adds:

- A floating selection toolbar on Android with copy, paste and dismiss actions.
- Always-visible `Copy` / `Paste` keys in the terminal tool row. `Copy` copies
  the selection, or the current line when nothing is selected.
- Back clears an active selection before closing the terminal session.
- Ctrl+Alt+`V` paste shortcut, matching Termux.
- Existing bracketed-paste and OSC 52 clipboard protections remain intact.

### Extra keyboard list

Ports the core behavior of Termux `ExtraKeysView` / `ExtraKeysInfo`:

- Long-press repeat for navigation keys (`↑ ↓ ← → PgUp PgDn Bksp Del`), 400 ms
  delay and 80 ms interval.
- Ctrl/Alt/Shift tap toggles a one-shot modifier; long-press pins/unpins the
  modifier, mirroring Termux `SpecialButtonState`.
- Swipe-up popup keys on `TerminalExtraKeyButton`.
- Local option `terminal-extra-keys` accepts Termux's JSON matrix syntax:
  strings or `{key|macro, display, popup}` objects, Termux aliases
  (`ESCAPE`, `CONTROL`, `PAGEUP`, `BACKSLASH`, ...), macros such as
  `CTRL c`, and repeatable keys. Example:

  ```json
  [
    ["ESC", "/", {"key": "-", "popup": "|"}, "HOME", "UP", "END", "PGUP"],
    ["TAB", "CTRL", "ALT", "LEFT", "DOWN", "RIGHT", "PGDN"],
    [{"macro": "CTRL c", "display": "Ctrl+C"}, "A-", "A+", "COPY", "PASTE"]
  ]
  ```

- Built-in tool row: `A-`, `A+`, `Copy`, `Paste` (always visible when terminal
  extra keys are enabled).

### Volume keys as Ctrl / Alt

Termux maps volume-down to Ctrl and volume-up to Fn/Alt for non-alphabetic
input devices. This fork maps volume-down to Ctrl and volume-up to Alt:

- `MainActivity.dispatchKeyEvent()` intercepts the keys only while the terminal
  page requests it and ignores alphabetic external keyboards, forwarding
  `{key, action}` over the existing `mChannel`.
- Controllable via local option `enable-terminal-volume-keys` (default on)
  and Mobile Settings -> Enhancements.

### Bell feedback

Termux `BellHandler` vibrates on terminal bell with a 150 ms minimum gap. The
mobile terminal now forwards `Terminal.onBell` through `TerminalBellThrottle`
to haptic feedback. Controllable via local option `enable-terminal-bell`
(default on) and Mobile Settings -> Enhancements.

### Keep screen on

Termux keeps the screen on while the terminal is active. The mobile terminal
page uses `WakelockManager`, following RustDesk's
`keep-awake-during-outgoing-sessions` option, and releases the lock on dispose.

## Changed files

- `flutter/android/app/src/main/kotlin/com/carriez/flutter_hbb/MainActivity.kt`
- `flutter/lib/mobile/pages/terminal_page.dart`
- `flutter/lib/mobile/pages/settings_page.dart`
- `flutter/lib/mobile/pages/server_page.dart`
- `flutter/lib/mobile/terminal_enhancements.dart`
- `flutter/lib/mobile/terminal_extra_key_button.dart`
- `flutter/lib/mobile/terminal_extra_keys.dart`
- `flutter/lib/mobile/terminal_keyboard_utils.dart`
- `flutter/lib/mobile/terminal_pinch_zoom.dart`
- `flutter/lib/mobile/terminal_selection_toolbar.dart`
- `flutter/lib/models/input_modifier_utils.dart`
- `flutter/lib/models/terminal_model.dart`
- `flutter/lib/consts.dart`
- `flutter/test/terminal_enhancements_test.dart`
- `src/lang/*.rs` (new settings labels; Chinese translation in `cn.rs`)

## Tests

```sh
cd flutter
flutter test test/terminal_enhancements_test.dart \
  test/terminal_keyboard_utils_test.dart \
  test/terminal_model_lifecycle_test.dart \
  test/input_modifier_utils_test.dart
```

Full `flutter test` requires the gitignored Flutter Rust Bridge files
(`flutter/lib/generated_bridge.dart`, `src/bridge_generated*.rs`), normally
restored from CI artifacts or generated with
`flutter_rust_bridge_codegen`.
