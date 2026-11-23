import 'package:bitcoin_dashboard/features/price/presentation/price_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';
import '../../../support/price_scene.dart';

/// The price screen in its data state, pinned as pixels.
///
/// These guard layout and tokens — spacing, sizes, colours, the order and
/// placement of elements — not typography: text renders in Ahem, the
/// default test font, so every glyph is a solid block. A green golden says
/// nothing about glyph shapes or how a real string wraps. CLAUDE.md §7
/// says how to regenerate and how to read a red one.
void main() {
  setUpTestHive();

  for (final brightness in Brightness.values) {
    for (final (name, size) in const [
      ('phone', TestView.tallPhone),
      ('desktop', TestView.tallDesktop),
    ]) {
      testWidgets('price screen, ${brightness.name}, $name', (tester) async {
        useView(tester, size);

        await pumpApp(
          tester,
          child: const PriceScreen(),
          brightness: brightness,
          now: priceSceneNow,
          overrides: priceSceneOverrides(),
        );
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(PriceScreen),
          matchesGoldenFile(
            'goldens/price_screen_${brightness.name}_$name.png',
          ),
        );
      });
    }
  }
}
