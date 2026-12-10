/// Keeps face analysis from starving the UI on slower devices: the minimum gap
/// between processed frames grows when processing is slow and shrinks back when
/// the device keeps up. Default target is ~15 analysed frames per second.
class AdaptiveThrottle {
  AdaptiveThrottle({
    this.minInterval = const Duration(milliseconds: 66),
    this.maxInterval = const Duration(milliseconds: 250),
  }) : _interval = minInterval;

  final Duration minInterval;
  final Duration maxInterval;
  Duration _interval;
  DateTime? _lastStart;

  Duration get interval => _interval;

  /// Whether a frame arriving at [now] should be processed.
  bool shouldProcess(DateTime now) =>
      _lastStart == null || now.difference(_lastStart!) >= _interval;

  void started(DateTime now) => _lastStart = now;

  /// Report how long processing took; adapts the interval.
  void finished(Duration processingTime) {
    if (processingTime > _interval) {
      final grown = _interval + const Duration(milliseconds: 20);
      _interval = grown > maxInterval ? maxInterval : grown;
    } else if (processingTime < _interval * 0.5 && _interval > minInterval) {
      final shrunk = _interval - const Duration(milliseconds: 10);
      _interval = shrunk < minInterval ? minInterval : shrunk;
    }
  }
}
