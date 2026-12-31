import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/models/ass_export_settings.dart';
import 'package:yuukilyrics/widgets/ass_color_gradient.dart';

void main() {
  const red = Color(0xFFFF0000);
  const blue = Color(0xFF0000FF);
  const stops = [
    AssColorStop(position: 0, color: red),
    AssColorStop(position: 0.5, color: blue),
  ];

  test('the last mille-feuille colour runs to the end', () {
    final gradient = assColorGradient(AssColorMode.millefeuille, stops);
    expect(gradient.colors, [red, red, blue, blue]);
    expect(gradient.stops, [0, 0.5, 0.5, 1]);
  });

  test('a gradient has one colour per stop', () {
    final gradient = assColorGradient(AssColorMode.gradient, stops);
    expect(gradient.colors, [red, blue]);
    expect(gradient.stops, [0, 0.5]);
  });

  test('a single stop fills everything', () {
    final gradient = assColorGradient(AssColorMode.gradient, [stops.first]);
    expect(gradient.colors, [red, red]);
    expect(gradient.stops, [0, 1]);
  });
}
