import 'dart:math' as math;

/// The One Euro filter (Casiez et al., CHI 2012): a low-pass filter whose cut-off rises with the
/// signal's speed. Slow movement is smoothed hard (no jitter on a still face); fast movement passes
/// almost unfiltered (no lag when the head turns). Used on every placement value of a tracked face.
class OneEuroFilter {
  OneEuroFilter({this.minCutoff = 1.0, this.beta = 4.0, this.dCutoff = 1.0});

  /// Cut-off (Hz) at rest: lower = smoother when still.
  final double minCutoff;

  /// How fast the cut-off rises with speed: higher = less lag when moving.
  final double beta;

  /// Cut-off (Hz) of the speed estimate.
  final double dCutoff;

  double? _x;
  double _dx = 0;
  double? _t;

  static double _alpha(double cutoff, double dt) {
    final tau = 1 / (2 * math.pi * cutoff);
    return 1 / (1 + tau / dt);
  }

  /// Filters [x] measured at time [t] (seconds, monotonic).
  double filter(double x, double t) {
    final prevX = _x;
    final prevT = _t;
    if (prevX == null || prevT == null) {
      _x = x;
      _t = t;
      return x;
    }
    final dt = t - prevT;
    if (dt <= 1e-6) return prevX; // same instant: nothing new to learn
    final rawSpeed = (x - prevX) / dt;
    _dx += _alpha(dCutoff, dt) * (rawSpeed - _dx);
    final cutoff = minCutoff + beta * _dx.abs();
    final out = prevX + _alpha(cutoff, dt) * (x - prevX);
    _x = out;
    _t = t;
    return out;
  }

  void reset() {
    _x = null;
    _t = null;
    _dx = 0;
  }
}
