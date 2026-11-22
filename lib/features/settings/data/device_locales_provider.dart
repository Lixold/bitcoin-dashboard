import 'dart:ui' show Locale;

import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The device's preferred locales, most preferred first, as the platform
/// reports them at the moment the settings are first read.
///
/// A provider rather than a direct read so a test can hand the settings a
/// German or a Japanese device without a platform channel. It reads the
/// binding's dispatcher rather than `PlatformDispatcher.instance`, so a
/// widget test's `tester.platformDispatcher.localesTestValue` reaches it
/// too. It is read once when the settings build; a locale change on the
/// device while the app runs does not re-derive the defaults (#136).
final deviceLocalesProvider = Provider<List<Locale>>(
  (ref) => WidgetsBinding.instance.platformDispatcher.locales,
);
