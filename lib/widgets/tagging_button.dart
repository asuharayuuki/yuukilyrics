import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/l10n.dart';
import '../services/lyrics_state_service.dart';
import '../services/media_player_service.dart';

class TaggingButton extends StatefulWidget {
  static const double height = 80;

  final LyricsStateService lyricsState;
  final MediaPlayerService mediaPlayer;

  const TaggingButton({
    super.key,
    required this.lyricsState,
    required this.mediaPlayer,
  });

  @override
  State<TaggingButton> createState() => _TaggingButtonState();
}

class _TaggingButtonState extends State<TaggingButton> {
  Duration? _tapDownTime; // Cache the press-down moment's playback position
  bool _hapticOnRelease = false;

  bool get _supportsHaptics =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  void _lightImpact() {
    if (_supportsHaptics && widget.lyricsState.hapticFeedbackEnabled) {
      HapticFeedback.lightImpact();
    }
  }

  void _finishTaggingPress() {
    if (_tapDownTime != null) {
      if (_hapticOnRelease) _lightImpact();
      // Release records End Tag (if applicable) and ALWAYS advances the cursor
      widget.lyricsState.recordEndTag(
        widget.mediaPlayer.position,
        forceInsert: false,
      );
    }
    _tapDownTime = null;
    _hapticOnRelease = false;
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;

    return ListenableBuilder(
      listenable: widget.lyricsState,
      builder: (context, child) {
        final active = widget.lyricsState.activeCursor != null;
        return Container(
          width: double.infinity,
          height: TaggingButton.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              colors: active
                  ? [color, Color.lerp(color, Colors.black, 0.2)!]
                  : [Colors.grey.shade700, Colors.grey.shade800],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: color.withAlpha(100),
                      blurRadius: 20,
                      spreadRadius: 2,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : [
                    BoxShadow(
                      color: Colors.black.withAlpha(60),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTapDown: (_) {
                if (widget.lyricsState.activeCursor == null) return;
                // Immediate playback position capture and timestamp recording
                final position = widget.mediaPlayer.position;
                if (!widget.lyricsState.canRecordAt(position)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(context.l10n.taggingTimeTooLate)),
                  );
                  return;
                }
                _tapDownTime = position;
                _hapticOnRelease = widget.lyricsState.activeCursorHasEndTag;
                _lightImpact();
                widget.lyricsState.recordTimestamp(
                  _tapDownTime!,
                  advance: false,
                );
              },
              onTapUp: (_) => _finishTaggingPress(),
              onTapCancel: _finishTaggingPress,
              onTap: () {}, // Required to trigger material splash
              child: Center(
                child: Text(
                  'Ciallo～(∠・ω< )⌒★',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
