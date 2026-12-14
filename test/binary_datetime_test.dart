import 'dart:math';
import 'dart:typed_data';

import 'package:mysql_dart/mysql_protocol.dart';
import 'package:test/test.dart';

/// The binary DATE/DATETIME/TIMESTAMP value of [numOfBytes] (0, 4, 7 or 11)
/// bytes, as the server sends it in a prepared statement's row.
Uint8List _encode(
  int numOfBytes, {
  int year = 0,
  int month = 0,
  int day = 0,
  int hour = 0,
  int minute = 0,
  int second = 0,
  int microSecond = 0,
}) {
  final data = ByteData(1 + numOfBytes)..setUint8(0, numOfBytes);
  if (numOfBytes >= 4) {
    data
      ..setUint16(1, year, Endian.little)
      ..setUint8(3, month)
      ..setUint8(4, day);
  }
  if (numOfBytes >= 7) {
    data
      ..setUint8(5, hour)
      ..setUint8(6, minute)
      ..setUint8(7, second);
  }
  if (numOfBytes == 11) {
    data.setUint32(8, microSecond, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// The text of 4.0.1, built with padLeft, kept as the reference.
String _reference(
  int numOfBytes, {
  int year = 0,
  int month = 0,
  int day = 0,
  int hour = 0,
  int minute = 0,
  int second = 0,
  int microSecond = 0,
}) {
  if (numOfBytes == 0) return '0000-00-00 00:00:00';
  final result = StringBuffer()
    ..write('${year.toString().padLeft(4, '0')}-')
    ..write('${month.toString().padLeft(2, '0')}-')
    ..write('${day.toString().padLeft(2, '0')} ')
    ..write('${hour.toString().padLeft(2, '0')}:')
    ..write('${minute.toString().padLeft(2, '0')}:')
    ..write(second.toString().padLeft(2, '0'));
  if (numOfBytes == 11) {
    result.write('.${microSecond.toString().padLeft(6, '0')}');
  }
  return result.toString();
}

const _columnTypes = [
  mysqlColumnTypeDate,
  mysqlColumnTypeDateTime,
  mysqlColumnTypeTimestamp,
];

/// Decodes the value and expects the reference text and length.
void _check(
  int numOfBytes, {
  int year = 0,
  int month = 0,
  int day = 0,
  int hour = 0,
  int minute = 0,
  int second = 0,
  int microSecond = 0,
  List<int> columnTypes = const [mysqlColumnTypeDateTime],
}) {
  // A shorter value does not carry the time, or the microseconds.
  if (numOfBytes < 7) hour = minute = second = 0;
  if (numOfBytes < 11) microSecond = 0;
  final bytes = _encode(numOfBytes,
      year: year,
      month: month,
      day: day,
      hour: hour,
      minute: minute,
      second: second,
      microSecond: microSecond);
  final expected = _reference(numOfBytes,
      year: year,
      month: month,
      day: day,
      hour: hour,
      minute: minute,
      second: second,
      microSecond: microSecond);
  for (final columnType in columnTypes) {
    final (value, length) = parseBinaryColumnData(
      columnType,
      ByteData.sublistView(bytes),
      bytes,
      0,
    );
    expect(value, expected,
        reason: 'type $columnType, $numOfBytes bytes: $year-$month-$day '
            '$hour:$minute:$second.$microSecond');
    expect(length, bytes.length);
  }
}

void main() {
  group('binary DATE/DATETIME/TIMESTAMP decoding', () {
    test('each length the server sends: 0, 4, 7 and 11 bytes', () {
      for (final numOfBytes in [0, 4, 7, 11]) {
        _check(numOfBytes,
            year: 2024,
            month: 3,
            day: 9,
            hour: 7,
            minute: 5,
            second: 4,
            microSecond: 1200,
            columnTypes: _columnTypes);
      }
      final bytes = _encode(11,
          year: 2024,
          month: 3,
          day: 9,
          hour: 7,
          minute: 5,
          second: 4,
          microSecond: 1200);
      expect(
        parseBinaryColumnData(
          mysqlColumnTypeDateTime,
          ByteData.sublistView(bytes),
          bytes,
          0,
        ),
        ('2024-03-09 07:05:04.001200', 12),
      );
    });

    test('zero dates and the limits of each field', () {
      for (final numOfBytes in [0, 4, 7, 11]) {
        _check(numOfBytes, columnTypes: _columnTypes);
      }
      for (final numOfBytes in [4, 7, 11]) {
        for (final year in [0, 1, 9, 10, 99, 100, 999, 1000, 1970, 9999]) {
          _check(numOfBytes, year: year, month: 1, day: 1);
        }
        _check(numOfBytes,
            year: 9999,
            month: 12,
            day: 31,
            hour: 23,
            minute: 59,
            second: 59,
            microSecond: 999999);
      }
      for (final microSecond in [0, 1, 9, 10, 99999, 100000, 999999]) {
        _check(11,
            year: 2024,
            month: 1,
            day: 1,
            hour: 0,
            minute: 0,
            second: 0,
            microSecond: microSecond);
      }
    });

    test('fields wider than their column keep the 4.0.1 text', () {
      // Not sent by a server, but the text must not change.
      for (final numOfBytes in [4, 7, 11]) {
        _check(numOfBytes, year: 10000, month: 1, day: 1);
        _check(numOfBytes, year: 65535, month: 255, day: 255);
        _check(numOfBytes, year: 2024, month: 100, day: 1);
        _check(numOfBytes, year: 2024, month: 1, day: 100);
        _check(numOfBytes, year: 2024, month: 99, day: 99);
      }
      for (final numOfBytes in [7, 11]) {
        _check(numOfBytes, year: 2024, month: 1, day: 1, hour: 100);
        _check(numOfBytes, year: 2024, month: 1, day: 1, minute: 100);
        _check(numOfBytes, year: 2024, month: 1, day: 1, second: 255);
        _check(numOfBytes,
            year: 2024, month: 1, day: 1, hour: 99, minute: 99, second: 99);
      }
      for (final microSecond in [1000000, 9999999, 0xffffffff]) {
        _check(11, year: 2024, month: 1, day: 1, microSecond: microSecond);
      }
    });

    test('every year, month and day, and random times', () {
      final random = Random(20261214);
      for (final numOfBytes in [4, 7, 11]) {
        for (var year = 0; year <= 9999; year++) {
          _check(numOfBytes,
              year: year,
              month: random.nextInt(13),
              day: random.nextInt(32),
              hour: random.nextInt(24),
              minute: random.nextInt(60),
              second: random.nextInt(60),
              microSecond: random.nextInt(1000000));
        }
        for (var month = 0; month <= 12; month++) {
          for (var day = 0; day <= 31; day++) {
            _check(numOfBytes,
                year: random.nextInt(10000),
                month: month,
                day: day,
                hour: random.nextInt(24),
                minute: random.nextInt(60),
                second: random.nextInt(60),
                microSecond: random.nextInt(1000000));
          }
        }
        for (var hour = 0; hour <= 23; hour++) {
          for (var minute = 0; minute <= 59; minute++) {
            _check(numOfBytes,
                year: random.nextInt(10000),
                month: random.nextInt(13),
                day: random.nextInt(32),
                hour: hour,
                minute: minute,
                second: random.nextInt(60),
                microSecond: random.nextInt(1000000));
          }
        }
      }
    });

    test('random bytes in every field, in and out of range', () {
      final random = Random(4011);
      for (var i = 0; i < 100000; i++) {
        _check([4, 7, 11][random.nextInt(3)],
            year: random.nextInt(i.isEven ? 10000 : 65536),
            month: random.nextInt(i % 3 == 0 ? 256 : 100),
            day: random.nextInt(i % 5 == 0 ? 256 : 100),
            hour: random.nextInt(i % 7 == 0 ? 256 : 100),
            minute: random.nextInt(i % 11 == 0 ? 256 : 100),
            second: random.nextInt(i % 13 == 0 ? 256 : 100),
            microSecond: i % 17 == 0
                ? random.nextInt(1 << 32)
                : random.nextInt(1000000));
      }
    });
  });
}
