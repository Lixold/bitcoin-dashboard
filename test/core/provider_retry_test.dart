// MIT License — Copyright (c) 2026 Lixold
//
// Repository-hygiene check for CLAUDE.md §2: every asynchronous provider
// states its retry cadence or declines one. Riverpod's default retries a
// failed provider ten times and holds it on AsyncLoading meanwhile, so a
// provider that inherits it silently hides its error state and multiplies
// its requests (#135). This test makes the rule enforced, not remembered.
//
// Scope: FutureProvider, StreamProvider, AsyncNotifierProvider and
// StreamNotifierProvider — the kinds whose failure is a network failure
// the reader has to see. Synchronous providers that build a client or
// read a box are out of scope: a throw there is a programming error, not
// a reading.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final RegExp _asyncProvider = RegExp(
  r'\b(FutureProvider|StreamProvider|AsyncNotifierProvider|'
  r'StreamNotifierProvider)((?:\s*\.(?:autoDispose|family))*)',
);

/// One provider constructor call found in a source file.
class ProviderCall {
  const ProviderCall(this.file, this.line, this.text);

  final String file;
  final int line;
  final String text;

  /// True when `retry:` is one of the call's own arguments. Only the
  /// top level of the argument list counts: a `retry:` inside the body —
  /// in a comment, a string or a nested call — does not declare the
  /// provider's retry.
  bool get declaresRetry =>
      RegExp(r'\bretry\s*:').hasMatch(_topLevelArguments(text));

  @override
  String toString() => '$file:$line';
}

/// Returns the index past the comment or string literal starting at [i],
/// or [i] itself when none starts there.
int _skipNonCode(String src, int i) {
  if (src.startsWith('//', i)) {
    final end = src.indexOf('\n', i);
    return end < 0 ? src.length : end;
  }
  if (src.startsWith('/*', i)) {
    final end = src.indexOf('*/', i + 2);
    return end < 0 ? src.length : end + 2;
  }
  final c = src[i];
  if (c == "'" || c == '"') {
    final quote = src.startsWith(c * 3, i) ? c * 3 : c;
    var j = i + quote.length;
    while (j < src.length && !src.startsWith(quote, j)) {
      j += src[j] == r'\' ? 2 : 1;
    }
    return j + quote.length;
  }
  return i;
}

/// The characters of [call] that sit directly in its outermost argument
/// list, with everything nested, quoted or commented out removed.
String _topLevelArguments(String call) {
  final out = StringBuffer();
  var depth = 0;
  var i = 0;
  while (i < call.length) {
    final skipped = _skipNonCode(call, i);
    if (skipped != i) {
      i = skipped;
      continue;
    }
    final c = call[i];
    if ('([{'.contains(c)) depth++;
    if (')]}'.contains(c)) depth--;
    if (depth == 1 && !'([{'.contains(c)) out.write(c);
    i++;
  }
  return out.toString();
}

/// Returns the index just past the bracket that closes the one at [open],
/// skipping string literals and comments. -1 when it never closes.
int _closing(String src, int open, String opener, String closer) {
  var depth = 0;
  var i = open;
  while (i < src.length) {
    final skipped = _skipNonCode(src, i);
    if (skipped != i) {
      i = skipped;
      continue;
    }
    final c = src[i];
    if (c == opener) depth++;
    if (c == closer) {
      depth--;
      if (depth == 0) return i + 1;
    }
    i++;
  }
  return -1;
}

/// Finds every asynchronous provider constructor call in [src]. A bare
/// type annotation (`FutureProvider<int> x = …`) is not a call and is
/// skipped.
List<ProviderCall> findAsyncProviderCalls(String file, String src) {
  final calls = <ProviderCall>[];
  for (final match in _asyncProvider.allMatches(src)) {
    var i = match.end;
    while (i < src.length && src[i].trim().isEmpty) {
      i++;
    }
    if (i < src.length && src[i] == '<') {
      i = _closing(src, i, '<', '>');
      if (i < 0) continue;
    }
    if (i >= src.length || src[i] != '(') continue;
    final end = _closing(src, i, '(', ')');
    if (end < 0) continue;
    final line = '\n'.allMatches(src.substring(0, match.start)).length + 1;
    calls.add(ProviderCall(file, line, src.substring(match.start, end)));
  }
  return calls;
}

void main() {
  group('findAsyncProviderCalls', () {
    test('flags a provider that inherits the default retry', () {
      const src = '''
final a = FutureProvider.autoDispose<Map<String, int>>((ref) async {
  return {'(': 1};
});
''';
      final calls = findAsyncProviderCalls('a.dart', src);
      expect(calls, hasLength(1));
      expect(calls.single.declaresRetry, isFalse);
    });

    test('accepts a provider that declares retry after its body', () {
      const src = '''
final b = StreamProvider.autoDispose<int>((ref) {
  // a comment with a ) in it
  return const Stream<int>.empty();
}, retry: _decline);
''';
      final calls = findAsyncProviderCalls('b.dart', src);
      expect(calls, hasLength(1));
      expect(calls.single.declaresRetry, isTrue);
    });

    test('does not read a retry: in the body of the next provider', () {
      const src = '''
final c = FutureProvider<int>((ref) async => 1);
final d = FutureProvider<int>((ref) async => 2, retry: _decline);
''';
      final calls = findAsyncProviderCalls('c.dart', src);
      expect(calls.map((c) => c.declaresRetry), [false, true]);
    });

    test('follows a modifier chain broken across lines', () {
      const src = '''
final f = FutureProvider.autoDispose
    .family<int, String>((ref, key) async => 1);
''';
      final calls = findAsyncProviderCalls('f.dart', src);
      expect(calls, hasLength(1));
      expect(calls.single.declaresRetry, isFalse);
    });

    test('does not count a retry: inside the provider body', () {
      const src = '''
final g = FutureProvider<int>((ref) async {
  // retry: handled elsewhere
  final options = Options(retry: 3);
  return 'retry: 1'.length;
});
''';
      final calls = findAsyncProviderCalls('g.dart', src);
      expect(calls.single.declaresRetry, isFalse);
    });

    test('skips type annotations that are not constructor calls', () {
      const src = 'late final FutureProvider<int> e;';
      expect(findAsyncProviderCalls('e.dart', src), isEmpty);
    });
  });

  test('every asynchronous provider in lib/ states its retry', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !f.path.contains('${Platform.pathSeparator}generated'))
        .where((f) => !f.path.endsWith('.g.dart'))
        .where((f) => !f.path.endsWith('.freezed.dart'));

    final calls = [
      for (final f in files)
        ...findAsyncProviderCalls(f.path, f.readAsStringSync()),
    ];

    // Guards the scan itself: a pattern that matches nothing would pass
    // vacuously. The app has nine asynchronous providers today.
    expect(calls.length, greaterThanOrEqualTo(9));

    final silent = calls.where((c) => !c.declaresRetry).toList();
    expect(
      silent,
      isEmpty,
      reason:
          'Pass `retry:` with a cadence, or decline with a function that '
          'returns null (CLAUDE.md §2).',
    );
  });
}
