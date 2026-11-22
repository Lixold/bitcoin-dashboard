import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `core/` holds what more than one feature uses, so it depends on no
/// feature (#140). The router is the one exception: it is the wiring that
/// puts each feature's screen into its shell branch, and wiring has to
/// name what it wires.
void main() {
  test('no file under lib/core/ outside the router imports a feature', () {
    final importOfFeature = RegExp(
      r'''^import\s+['"](?:package:bitcoin_dashboard/|(?:\.\./)+)features/''',
      multiLine: true,
    );

    final offenders = <String>[
      for (final entity in Directory('lib/core').listSync(recursive: true))
        if (entity is File &&
            entity.path.endsWith('.dart') &&
            !entity.path.startsWith('lib/core/router/') &&
            importOfFeature.hasMatch(entity.readAsStringSync()))
          entity.path,
    ];

    expect(offenders, isEmpty);
  });
}
