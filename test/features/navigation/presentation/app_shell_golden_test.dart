import 'package:bitcoin_dashboard/core/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';
import '../../../support/price_scene.dart';

/// The navigation shell around its home section, pinned as pixels.
///
/// At [TestView.tallPhone] the shell is the bottom bar, at
/// [TestView.tallDesktop] the drawer. The home section is rendered in its
/// data state from the same captures as the price golden, so a change in
/// the shell is not hidden behind a loading skeleton.
///
/// These guard layout and tokens, not typography: text renders in Ahem,
/// so every glyph is a solid block (CLAUDE.md §7).
void main() {
  setUpTestHive();

  for (final brightness in Brightness.values) {
    for (final (name, size) in const [
      ('phone', TestView.tallPhone),
      ('desktop', TestView.tallDesktop),
    ]) {
      testWidgets('app shell, ${brightness.name}, $name', (tester) async {
        useView(tester, size);

        final router = createAppRouter();
        addTearDown(router.dispose);

        await pumpRouterApp(
          tester,
          router: router,
          brightness: brightness,
          now: priceSceneNow,
          overrides: priceSceneOverrides(),
        );
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/app_shell_${brightness.name}_$name.png'),
        );
      });
    }
  }
}
