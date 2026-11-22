import 'dart:ui' show Locale;

import 'package:bitcoin_dashboard/features/settings/data/device_locales_provider.dart';
import 'package:bitcoin_dashboard/features/settings/data/settings_controller.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import '../../../support/test_hive.dart';

ProviderContainer _container(List<Locale> device) {
  final container = ProviderContainer(
    overrides: [deviceLocalesProvider.overrideWithValue(device)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  setUpTestHive(inMemory: true, clearBetweenTests: true);

  Box<String> box() => Hive.box<String>(SettingsController.boxName);

  test('with nothing stored, the device locale decides', () {
    final settings = _container(const [
      Locale('de', 'CH'),
    ]).read(settingsControllerProvider);

    expect(settings.locale, const Locale('de'));
    expect(settings.fiatCurrency, 'CHF');
    expect(settings.themeMode, ThemeMode.system);
  });

  test('a stored language and currency win over the device locale', () async {
    await box().put('locale', 'en');
    await box().put('fiatCurrency', 'GBP');

    final settings = _container(const [
      Locale('de', 'DE'),
    ]).read(settingsControllerProvider);

    expect(settings.locale, const Locale('en'));
    expect(settings.fiatCurrency, 'GBP');
  });

  test('each field falls back on its own', () async {
    await box().put('fiatCurrency', 'USD');

    final settings = _container(const [
      Locale('de', 'DE'),
    ]).read(settingsControllerProvider);

    expect(settings.locale, const Locale('de'));
    expect(settings.fiatCurrency, 'USD');
  });

  test('detection writes nothing to the box', () {
    _container(const [Locale('de', 'DE')]).read(settingsControllerProvider);
    expect(box().isEmpty, isTrue);
  });
}
