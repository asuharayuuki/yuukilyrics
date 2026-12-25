/// Tells which native position events belong to the latest seek.
///
/// Native position events do not identify which seek produced them. While
/// dragging, events from older queued seeks still arrive, so events away from
/// the target are held back, but only until [settleTime] after the latest
/// seek command completed. An event that is still elsewhere by then is where
/// playback really is, for example because it started late, and rejecting it
/// forever would leave the clock offset until the next seek.
class SeekPositionFilter {
  static const tolerance = Duration(milliseconds: 250);
  static const settleTime = Duration(seconds: 1);

  final Duration Function() _now;
  Duration? _target;
  Duration? _completedAt;

  /// [now] is a monotonic clock, given in tests.
  SeekPositionFilter({Duration Function()? now}) : _now = now ?? _clock();

  static Duration Function() _clock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  /// The position the pending seek goes to, or null when none is pending.
  Duration? get target => _target;

  void begin(Duration target) {
    _target = target;
    _completedAt = null;
  }

  /// The latest seek command has completed.
  void complete() => _completedAt = _now();

  void cancel() {
    _target = null;
    _completedAt = null;
  }

  /// Whether to use the native [position] while [expected] is shown.
  bool accepts(Duration position, Duration expected) {
    if (_target == null) return true;
    final completedAt = _completedAt;
    if (completedAt == null) return false;
    if ((position - expected).abs() > tolerance &&
        _now() - completedAt < settleTime) {
      return false;
    }
    cancel();
    return true;
  }
}
