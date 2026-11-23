import 'dart:ui' show Locale;

import 'package:bitcoin_dashboard/features/settings/data/device_locales_provider.dart';
import 'package:bitcoin_dashboard/features/settings/data/settings_controller.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_hive.dart';

/// The settings an installed copy wrote with `hive` 2.2.3 survive the
/// switch to `hive_ce` (#139): the box file is read as it lies on disk.
void main() {
  setUpTestHive(seedFrom: legacyBoxFixtures);

  test('settings written by hive 2.2.3 are read unchanged', () {
    final container = ProviderContainer(
      overrides: [
        // A device that suggests none of the stored values, so each one
        // can only have come from the box.
        deviceLocalesProvider.overrideWithValue(const [Locale('en', 'US')]),
      ],
    );
    addTearDown(container.dispose);

    final settings = container.read(settingsControllerProvider);

    expect(settings.locale, const Locale('de'));
    expect(settings.themeMode, ThemeMode.dark);
    expect(settings.fiatCurrency, 'CHF');
  });
}
