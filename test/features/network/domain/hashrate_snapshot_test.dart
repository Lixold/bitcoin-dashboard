import 'dart:convert';
import 'dart:io';

import 'package:bitcoin_dashboard/features/network/domain/hashrate_snapshot.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_trend.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';

const String _fixture = 'mempool-space-hashrate-1m.json';

final DateTime _observedAt = DateTime.utc(2026, 11, 21, 14, 52);

/// 2026-11-01 00:00 UTC, in seconds.
const int _start = 1793491200;

HashrateSnapshot _parse(Map<String, dynamic> json) =>
    HashrateSnapshot.fromJson(json, observedAt: _observedAt);

/// A body of daily points with the given hashrates, one day apart, and
/// [current] as `currentHashrate`.
Map<String, dynamic> _body(List<num> hashrates, {num? current}) => {
  'hashrates': <Object?>[
    for (var i = 0; i < hashrates.length; i++)
      <String, Object?>{
        'timestamp': _start + i * 86400,
        'avgHashrate': hashrates[i],
      },
  ],
  'currentHashrate': current ?? hashrates.last,
  'currentDifficulty': 1.348e14,
  'difficulty': <Object>[],
};

/// The same body, written as raw JSON with every hashrate spelled as
/// [literal] and decoded the way dio decodes it.
Map<String, dynamic> _bodyWithLiteral(String literal) {
  final points = [
    for (var i = 0; i < hashrateMinimumPoints; i++)
      '{"timestamp":${_start + i * 86400},"avgHashrate":$literal}',
  ];
  return jsonDecode(
        '{"hashrates":[${points.join(',')}],"currentHashrate":$literal}',
      )
      as Map<String, dynamic>;
}

void main() {
  group('the captured payload of 2026-11-21', () {
    final snapshot = _parse(loadJsonFixture(_fixture));

    test('carries both literal forms, so the capture tests the trap', () {
      final raw = File('test/support/fixtures/$_fixture').readAsStringSync();
      expect(RegExp(r'"avgHashrate":\d{19,}[,}]').hasMatch(raw), isTrue);
      expect(RegExp(r'"avgHashrate":[\d.]+e\+\d+').hasMatch(raw), isTrue);
    });

    test('reads the current reading in H/s', () {
      expect(snapshot.currentHashrate / hashesPerExahash, closeTo(1060.6, 0.1));
    });

    test('averages the two weeks of complete days before the last point', () {
      expect(snapshot.lastWeekAverage / hashesPerExahash, closeTo(1009.1, 0.1));
      expect(
        snapshot.previousWeekAverage / hashesPerExahash,
        closeTo(929.9, 0.1),
      );
      expect(snapshot.lastWeekStart, DateTime.utc(2026, 11, 14));
      expect(snapshot.lastWeekEnd, DateTime.utc(2026, 11, 20));
      expect(snapshot.previousWeekStart, DateTime.utc(2026, 11, 7));
      expect(snapshot.previousWeekEnd, DateTime.utc(2026, 11, 13));
    });

    test('reads +8.5 % and rose', () {
      expect(snapshot.changePercent, closeTo(8.51, 0.01));
      expect(snapshot.shownChangePercent, 8.5);
      expect(snapshot.trend.key, HashrateTrend.rose);
      expect(snapshot.observedAt, _observedAt);
    });
  });

  group('every literal form reads as the same number', () {
    test('a digit-only integer beyond 64 bits', () {
      final snapshot = _parse(_bodyWithLiteral('1000000000000000000000'));
      expect(snapshot.currentHashrate, 1e21);
      expect(snapshot.lastWeekAverage, 1e21);
    });

    test('an exponent float', () {
      final snapshot = _parse(_bodyWithLiteral('1.0e+21'));
      expect(snapshot.currentHashrate, 1e21);
      expect(snapshot.lastWeekAverage, 1e21);
    });

    test('an integer that still fits 64 bits arrives as int and reads too', () {
      final snapshot = _parse(_bodyWithLiteral('900000000000000000'));
      expect(snapshot.currentHashrate, 9e17);
      expect(snapshot.previousWeekAverage, 9e17);
    });
  });

  group('the trend arithmetic (decision 1)', () {
    test('compares the mean of the last seven complete days with the seven '
        'before', () {
      final snapshot = _parse(
        _body([...List.filled(7, 1.0e21), ...List.filled(7, 1.1e21), 1.1e21]),
      );
      expect(snapshot.changePercent, closeTo(10.0, 1e-9));
      expect(snapshot.shownChangePercent, 10.0);
    });

    test('takes means, not the ends of the window', () {
      final snapshot = _parse(
        _body([
          ...[0.9e21, 1.1e21, 1.0e21, 1.0e21, 1.0e21, 1.0e21, 1.0e21],
          ...[1.0e21, 1.0e21, 1.0e21, 1.0e21, 1.0e21, 1.0e21, 0.9e21],
          1.0e21,
        ]),
      );
      expect(snapshot.previousWeekAverage, closeTo(1.0e21, 1e6));
      expect(snapshot.lastWeekAverage, closeTo(6.9e21 / 7, 1e6));
    });

    test('drops the last point: the current day may be partial', () {
      final base = [...List.filled(14, 1.0e21)];
      final low = _parse(_body([...base, 0.5e21], current: 1.0e21));
      final high = _parse(_body([...base, 2.0e21], current: 1.0e21));
      expect(low.changePercent, 0);
      expect(high.changePercent, 0);
    });

    test('reads only the last fifteen points of a longer window', () {
      final snapshot = _parse(
        _body([
          ...List.filled(16, 5.0e20),
          ...List.filled(7, 1.0e21),
          ...List.filled(7, 0.95e21),
          0.95e21,
        ]),
      );
      expect(snapshot.changePercent, closeTo(-5.0, 1e-9));
      expect(snapshot.trend.key, HashrateTrend.fell);
    });
  });

  group('rejects a payload that no longer matches the contract', () {
    test('fewer than fifteen points', () {
      expect(
        () => _parse(_body(List.filled(14, 1.0e21))),
        throwsFormatException,
      );
    });

    test('points not one day apart', () {
      final json = _body(List.filled(15, 1.0e21));
      ((json['hashrates'] as List)[7] as Map)['timestamp'] =
          _start + 7 * 86400 + 3600;
      expect(() => _parse(json), throwsFormatException);
    });

    test('points in descending order', () {
      final json = _body(List.filled(15, 1.0e21));
      json['hashrates'] = (json['hashrates'] as List).reversed.toList();
      expect(() => _parse(json), throwsFormatException);
    });

    test('a current reading beyond a factor of three of the last week', () {
      final hashrates = List<num>.filled(15, 1.0e21);
      expect(
        () => _parse(_body(hashrates, current: 3.1e21)),
        throwsFormatException,
      );
      expect(
        () => _parse(_body(hashrates, current: 0.32e21)),
        throwsFormatException,
      );
      expect(_parse(_body(hashrates, current: 2.9e21)).currentHashrate, 2.9e21);
    });

    test('a hashrate that is missing, a string, zero or negative', () {
      for (final bad in <Object?>[null, '1e21', 0, -1e21]) {
        final json = _body(List.filled(15, 1.0e21));
        ((json['hashrates'] as List)[3] as Map)['avgHashrate'] = bad;
        expect(() => _parse(json), throwsFormatException, reason: '$bad');
      }
      final json = _body(List.filled(15, 1.0e21))..remove('currentHashrate');
      expect(() => _parse(json), throwsFormatException);
    });

    test('a series that is not a list of objects', () {
      expect(
        () => _parse({'hashrates': 'none', 'currentHashrate': 1e21}),
        throwsFormatException,
      );
      final json = _body(List.filled(15, 1.0e21));
      (json['hashrates'] as List)[0] = 1e21;
      expect(() => _parse(json), throwsFormatException);
    });
  });
}
