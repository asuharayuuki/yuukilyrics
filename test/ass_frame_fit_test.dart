import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/services/ass_frame_fit.dart';

void main() {
  const ass =
      'PlayResX: 1920\nPlayResY: 1080\n'
      r'Dialogue: 1,0:00:00.00,0:00:01.00,S,,0,0,0,,{\an5\pos(100.0,900.0)'
      r'\clip(0,800.5,10000,950)\t(0,10,\clip(0,0,0,0))\p1}m 0 0 l 5 5';

  test('leaves 16:9 and unknown shapes alone', () {
    for (final aspect in [16 / 9, 854 / 480, 1366 / 768, 0.0, double.nan]) {
      expect(AssFrameFit.apply(ass, aspect), ass);
    }
  });

  test('puts the layout at the bottom of a taller picture', () {
    expect(
      AssFrameFit.apply(ass, 4 / 3),
      'PlayResX: 1920\nPlayResY: 1440\n'
      r'Dialogue: 1,0:00:00.00,0:00:01.00,S,,0,0,0,,{\an5\pos(100.0,1260.0)'
      r'\clip(0.0,1160.5,10000.0,1310.0)'
      r'\t(0,10,\clip(0.0,360.0,0.0,360.0))\p1}m 0 0 l 5 5',
    );
  });

  test('centers the layout in a wider picture', () {
    final fitted = AssFrameFit.apply(ass, 64 / 27);
    expect(fitted, contains('PlayResX: 2560\nPlayResY: 1080'));
    expect(fitted, contains(r'\pos(420.0,900.0)'));
  });
}
