import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Hygiene for the macOS sandbox entitlements (#126).
///
/// A repository-hygiene check with no `lib/` counterpart (CLAUDE.md §3).
/// No existing check covers the platform projects for it to sit beside, so
/// it lives under `test/macos/`, named after the project it reads.
///
/// With `com.apple.security.app-sandbox` on, every outgoing connection is
/// denied unless `com.apple.security.network.client` is granted. Nothing in
/// a Linux CI run or a browser preview notices when it goes missing: the app
/// builds, and every section on macOS ends in its error state.

const String _sandbox = 'com.apple.security.app-sandbox';
const String _networkClient = 'com.apple.security.network.client';
const String _networkServer = 'com.apple.security.network.server';
const String _allowJit = 'com.apple.security.cs.allow-jit';

/// The boolean entitlements a plist grants, keyed by entitlement name.
///
/// The entitlement files hold only `<key>` / `<true/>` / `<false/>` pairs; a
/// key followed by any other value type is a shape this test does not know
/// and fails on, rather than reading it as absent.
Map<String, bool> _readEntitlements(String path) {
  final file = File(path);
  expect(
    file.existsSync(),
    isTrue,
    reason: '$path not found — `flutter test` runs from the package root',
  );
  final source = file.readAsStringSync();

  final keys = RegExp(r'<key>([^<]+)</key>').allMatches(source).toList();
  final pairs = RegExp(
    r'<key>([^<]+)</key>\s*<(true|false)\s*/>',
  ).allMatches(source).toList();
  expect(
    pairs.length,
    keys.length,
    reason: '$path holds an entitlement whose value is not a boolean',
  );
  // A parse that reads nothing passes for the wrong reason.
  expect(pairs, isNotEmpty, reason: '$path grants no entitlements');

  return {for (final m in pairs) m.group(1)!: m.group(2) == 'true'};
}

void main() {
  group('macOS entitlements', () {
    test(
      'Release grants the sandbox and outgoing connections, nothing else',
      () {
        final granted = _readEntitlements('macos/Runner/Release.entitlements');

        expect(
          granted,
          {_sandbox: true, _networkClient: true},
          reason:
              'The shipped app needs network.client to reach any API. Release '
              'grants nothing beyond it: network.server and allow-jit exist '
              'for the Flutter debugger and stay in DebugProfile only.',
        );
      },
    );

    test(
      'DebugProfile grants outgoing connections beside the debugger ones',
      () {
        final granted = _readEntitlements(
          'macos/Runner/DebugProfile.entitlements',
        );

        expect(
          granted,
          {
            _sandbox: true,
            _allowJit: true,
            _networkClient: true,
            _networkServer: true,
          },
          reason:
              'network.server lets the Flutter debugger attach; it does not '
              'allow outgoing requests. Without network.client a debug run '
              'on macOS fails every request the way a release run would.',
        );
      },
    );
  });
}
