import 'dart:io';

/// Android gets the simplified, touch-first UI: fewer tools, bigger targets, one-tap export
/// presets, no tabs, batch or composition. Tests flip it to check that UI on desktop.
bool simpleUi = Platform.isAndroid;

/// Minimum touch target in screen pixels (Material: 48 for fingers; smaller is fine with a mouse).
double get touchTarget => simpleUi ? 48 : 24;
