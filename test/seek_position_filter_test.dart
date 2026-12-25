import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/services/seek_position_filter.dart';

void main() {
  const target = Duration(seconds: 30);
  late Duration now;
  late SeekPositionFilter filter;

  setUp(() {
    now = Duration.zero;
    filter = SeekPositionFilter(now: () => now);
  });

  test('accepts everything when no seek is pending', () {
    expect(filter.accepts(Duration.zero, target), isTrue);
  });

  test('holds back events of older seeks', () {
    filter.begin(target);
    expect(filter.accepts(target, target), isFalse);
    filter.complete();
    expect(filter.accepts(const Duration(seconds: 5), target), isFalse);
    expect(filter.accepts(target, target), isTrue);
    expect(filter.target, isNull);
  });

  test('corrects the clock when playback starts late after a seek', () {
    filter
      ..begin(target)
      ..complete();
    // The shown position has moved on while the player was still loading.
    now = const Duration(milliseconds: 600);
    expect(filter.accepts(target, target + now), isFalse);
    now = const Duration(milliseconds: 1100);
    expect(
      filter.accepts(target + const Duration(milliseconds: 500), target + now),
      isTrue,
    );
  });

  test('a new seek starts over', () {
    filter
      ..begin(Duration.zero)
      ..complete();
    now = const Duration(seconds: 5);
    filter.begin(target);
    expect(filter.accepts(Duration.zero, target), isFalse);
  });
}
