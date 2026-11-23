import 'dart:ui' show Locale;

import 'package:bitcoin_dashboard/features/settings/data/device_locales_provider.dart';
import 'package:bitcoin_dashboard/features/settings/data/settings_controller.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';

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

    expect(settings.locale, const Locale('de', 'CH'));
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

    expect(settings.locale, const Locale('de', 'DE'));
    expect(settings.fiatCurrency, 'USD');
  });

  test('a stored language takes the device region for it (#154)', () async {
    await box().put('locale', 'de');

    final settings = _container(const [
      Locale('de', 'CH'),
    ]).read(settingsControllerProvider);

    expect(settings.locale, const Locale('de', 'CH'));
  });

  test('choosing a language stores it bare and shows it regional', () async {
    final container = _container(const [Locale('de', 'CH')]);
    final controller = container.read(settingsControllerProvider.notifier);

    await controller.setLocale(const Locale('en'));
    expect(
      container.read(settingsControllerProvider).locale,
      const Locale('en'),
    );

    await controller.setLocale(const Locale('de'));
    expect(
      container.read(settingsControllerProvider).locale,
      const Locale('de', 'CH'),
    );
    expect(box().get('locale'), 'de');
  });

  test('a stored region is read in upper case', () async {
    await box().put('locale', 'de-ch');

    final settings = _container(const [
      Locale('de', 'DE'),
    ]).read(settingsControllerProvider);

    expect(settings.locale, const Locale('de', 'CH'));
  });

  test('detection writes nothing to the box', () {
    _container(const [Locale('de', 'DE')]).read(settingsControllerProvider);
    expect(box().isEmpty, isTrue);
  });
}
