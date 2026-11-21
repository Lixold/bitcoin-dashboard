// Tests for the app lifecycle (#133): which states count as visible, and
// that the provider follows what Flutter reports.

import 'package:bitcoin_dashboard/core/lifecycle/app_lifecycle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/harness.dart';

void main() {
  group('showsContent', () {
    test('resumed and inactive are visible', () {
      // inactive is a desktop window without focus — still on screen.
      expect(AppLifecycleState.resumed.showsContent, isTrue);
      expect(AppLifecycleState.inactive.showsContent, isTrue);
    });

    test('hidden, paused and detached are not', () {
      expect(AppLifecycleState.hidden.showsContent, isFalse);
      expect(AppLifecycleState.paused.showsContent, isFalse);
      expect(AppLifecycleState.detached.showsContent, isFalse);
    });
  });

  group('appLifecycleProvider', () {
    testWidgets('follows the state the platform reports', (tester) async {
      reportLifecycle(tester, AppLifecycleState.resumed);
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(appLifecycleProvider), AppLifecycleState.resumed);

      reportLifecycle(tester, AppLifecycleState.paused);
      expect(container.read(appLifecycleProvider), AppLifecycleState.paused);

      reportLifecycle(tester, AppLifecycleState.resumed);
      expect(container.read(appLifecycleProvider), AppLifecycleState.resumed);
    });
  });
}
