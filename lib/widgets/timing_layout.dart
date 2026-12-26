import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The waveform above the lyrics above the controls.
///
/// Controls that open, as the reading editor does when a character is
/// selected, take their room from the end of the lyrics only. The waveform
/// keeps its height, so the character stays under the finger that pressed it.
class TimingLayout extends StatelessWidget {
  final Widget waveform;
  final Widget lyrics;
  final List<Widget> controls;

  /// The height of [controls] while none of them is opened.
  final double fixedHeight;

  const TimingLayout({
    super.key,
    required this.waveform,
    required this.lyrics,
    required this.controls,
    required this.fixedHeight,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, screen) {
      final wantedHeight = math.max(0, screen.maxHeight - fixedHeight) * 2 / 7;
      return Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, area) => Column(
                children: [
                  SizedBox(
                    height: math.min(wantedHeight, area.maxHeight / 2),
                    child: waveform,
                  ),
                  Expanded(child: lyrics),
                ],
              ),
            ),
          ),
          ...controls,
        ],
      );
    },
  );
}
