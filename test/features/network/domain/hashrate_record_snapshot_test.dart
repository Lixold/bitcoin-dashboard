import 'dart:convert';
import 'dart:io';

import 'package:bitcoin_dashboard/features/network/domain/hashrate_record.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_record_snapshot.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _observed = DateTime.utc(2026, 11, 22, 8, 27);

/// The capture of 2026-11-22, decoded by `dart:convert` from its own
/// bytes, so the 21-digit integer literals reach the parser as Dart
/// decodes them.
Map<String, dynamic> _capturedJson() =>
    jsonDecode(
          File(
            'test/support/fixtures/mempool-space-hashrate-all.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

HashrateRecordSnapshot _parse(Map<String, dynamic> json) =>
    HashrateRecordSnapshot.fromJson(json, observedAt: _observed);

/// 2025-01-01 00:00 UTC, in seconds: where the synthetic series start.
const int _start = 1735689600;
const int _day = 86400;

/// A body of [literals] — each value written into the JSON text exactly
/// as given, so a test controls the literal form the parser sees — one day
/// apart from [_start], unless [timestamps] says otherwise.
Map<String, dynamic> _body(
  List<String> literals, {
  List<int>? timestamps,
  String currentHashrate = '1e21',
}) {
  final points = [
    for (var i = 0; i < literals.length; i++)
      '{"timestamp":${timestamps?[i] ?? _start + i * _day},'
          '"avgHashrate":${literals[i]}}',
  ];
  return jsonDecode(
        '{"hashrates":[${points.join(',')}],'
        '"difficulty":[],"currentHashrate":$currentHashrate,'
        '"currentDifficulty":1}',
      )
      as Map<String, dynamic>;
}

/// [count] days at [eh] EH/s, as exponent literals.
List<String> _flat(int count, double eh) => [
  for (var i = 0; i < count; i++) '${eh}e18',
];

void main() {
  group('the captured payload', () {
    late HashrateRecordSnapshot snapshot;
    setUpAll(() => snapshot = _parse(_capturedJson()));

    test('takes the current week from the last seven complete days', () {
      // The capture's last point is 2026-11-22, the day it was taken.
      expect(snapshot.currentStart, DateTime.utc(2026, 11, 15));
      expect(snapshot.currentEnd, DateTime.utc(2026, 11, 21));
      expect(
        snapshot.currentAverage / hashesPerExahash,
        closeTo(1032.70, 0.01),
      );
    });

    test('finds the record week that ended on 2025-10-19', () {
      expect(snapshot.recordStart, DateTime.utc(2025, 10, 13));
      expect(snapshot.recordEnd, DateTime.utc(2025, 10, 19));
      expect(snapshot.recordAverage / hashesPerExahash, closeTo(1153.33, 0.01));
    });

    test('reads 10.5 % below the record', () {
      expect(snapshot.distancePercent, closeTo(-10.46, 0.01));
      expect(snapshot.shownDistancePercent, -10.5);
      expect(snapshot.band.key, HashrateRecord.belowRecord);
    });

    test('stamps the reading with the fetch time', () {
      expect(snapshot.observedAt, _observed);
    });
  });

  group('literal forms', () {
    // 1,000 days at 500 EH/s, then the current week and a partial day
    // written in the form under test.
    Map<String, dynamic> withTail(String literal) =>
        _body([..._flat(1000, 500), for (var i = 0; i < 8; i++) literal]);

    test('a digit-only integer beyond 2^63 − 1', () {
      final json = withTail('1000000000000000000000');
      final last = (json['hashrates'] as List).last as Map<String, dynamic>;
      expect(last['avgHashrate'], isA<double>());
      expect(_parse(json).currentAverage, 1e21);
    });

    test('a digit-only integer within 2^63 − 1', () {
      final json = withTail('900000000000000000');
      final last = (json['hashrates'] as List).last as Map<String, dynamic>;
      expect(last['avgHashrate'], isA<int>());
      // currentHashrate stays within a factor of three of the week.
      json['currentHashrate'] = 9e17;
      expect(_parse(json).currentAverage, 9e17);
    });

    test('an exponent float', () {
      expect(_parse(withTail('1.2e+21')).currentAverage, 1.2e21);
    });

    test('a plain float', () {
      final json = withTail('128186.9764519788');
      json['currentHashrate'] = 128186.9764519788;
      expect(_parse(json).currentAverage, closeTo(128186.976, 0.001));
    });
  });

  group('the arithmetic', () {
    test('drops the final, partial day', () {
      // The last point would lift the week to the record if it counted.
      final snapshot = _parse(
        _body([..._flat(1000, 500), ..._flat(7, 1000), '9000e18']),
      );
      expect(snapshot.currentAverage, 1000e18);
    });

    test('the record is a 7-day mean, not a single day', () {
      // One spike of 3,000 EH/s in an otherwise flat 500.
      final literals = _flat(1008, 500)..[200] = '3000e18';
      final snapshot = _parse(_body(literals));
      expect(snapshot.recordAverage, closeTo((6 * 500 + 3000) / 7 * 1e18, 1e6));
    });

    test('names the day the record window ended', () {
      final literals = _flat(1008, 500);
      for (var i = 300; i < 307; i++) {
        literals[i] = '800e18';
      }
      final snapshot = _parse(_body(literals));
      expect(snapshot.recordAverage, closeTo(800e18, 1e6));
      expect(
        snapshot.recordEnd,
        DateTime.fromMillisecondsSinceEpoch(
          (_start + 306 * _day) * 1000,
          isUtc: true,
        ),
      );
    });

    test('skips a window across an irregular gap', () {
      // The first two points sit 20,695 s apart, as in 2009. A window
      // that would span them is not seven consecutive days, so the high
      // first point does not set the record.
      final literals = ['5000e18', ..._flat(1007, 500)];
      final timestamps = [
        _start - 20695,
        for (var i = 0; i < 1007; i++) _start + i * _day,
      ];
      final snapshot = _parse(_body(literals, timestamps: timestamps));
      expect(snapshot.recordAverage, closeTo(500e18, 1e6));
    });

    test('accepts the zero days of the early series', () {
      final snapshot = _parse(_body(['0', '0', ..._flat(1006, 500)]));
      expect(snapshot.recordAverage, closeTo(500e18, 1e6));
    });

    test('the current week can be the record', () {
      final snapshot = _parse(_body([..._flat(1000, 500), ..._flat(8, 900)]));
      expect(snapshot.recordEnd, snapshot.currentEnd);
      expect(snapshot.distancePercent, 0);
      expect(snapshot.band.key, HashrateRecord.atRecord);
    });

    test('a tie keeps the later week as the record', () {
      final literals = [..._flat(1000, 500), ..._flat(8, 500)];
      final snapshot = _parse(_body(literals, currentHashrate: '5e20'));
      expect(snapshot.recordEnd, snapshot.currentEnd);
    });

    test('3.0 % below the record still reads at the record', () {
      final snapshot = _parse(_body([..._flat(1000, 1000), ..._flat(8, 970)]));
      expect(snapshot.shownDistancePercent, -3.0);
      expect(snapshot.band.key, HashrateRecord.atRecord);
    });

    test('3.1 % below the record reads below it', () {
      final snapshot = _parse(_body([..._flat(1000, 1000), ..._flat(8, 969)]));
      expect(snapshot.shownDistancePercent, -3.1);
      expect(snapshot.band.key, HashrateRecord.belowRecord);
    });
  });

  group('rejects a payload that no longer matches the contract', () {
    test('fewer than 1,000 points', () {
      expect(() => _parse(_body(_flat(999, 1000))), throwsFormatException);
    });

    test('timestamps that do not ascend', () {
      final timestamps = [for (var i = 0; i < 1008; i++) _start + i * _day];
      timestamps[100] = timestamps[99];
      expect(
        () => _parse(_body(_flat(1008, 1000), timestamps: timestamps)),
        throwsFormatException,
      );
    });

    test('a gap among the last eight points', () {
      final timestamps = [for (var i = 0; i < 1008; i++) _start + i * _day];
      timestamps[1007] += _day;
      expect(
        () => _parse(_body(_flat(1008, 1000), timestamps: timestamps)),
        throwsFormatException,
      );
    });

    test('a currentHashrate three times the week', () {
      expect(
        () => _parse(_body(_flat(1008, 1000), currentHashrate: '3.01e21')),
        throwsFormatException,
      );
    });

    test('a currentHashrate a third of the week', () {
      expect(
        () => _parse(_body(_flat(1008, 1000), currentHashrate: '3.3e20')),
        throwsFormatException,
      );
    });

    test('a negative hashrate', () {
      final literals = _flat(1008, 1000)..[10] = '-1';
      expect(() => _parse(_body(literals)), throwsFormatException);
    });

    test('a hashrate that is not a number', () {
      final literals = _flat(1008, 1000)..[10] = '"1e21"';
      expect(() => _parse(_body(literals)), throwsFormatException);
    });

    test('a missing currentHashrate', () {
      final json = _body(_flat(1008, 1000))..remove('currentHashrate');
      expect(() => _parse(json), throwsFormatException);
    });

    test('a series that is not a list', () {
      expect(
        () => _parse({'hashrates': <String, dynamic>{}, 'currentHashrate': 1}),
        throwsFormatException,
      );
    });

    test('a fractional timestamp', () {
      final json = _body(_flat(1008, 1000));
      ((json['hashrates'] as List)[5] as Map<String, dynamic>)['timestamp'] =
          1.5;
      expect(() => _parse(json), throwsFormatException);
    });
  });
}
