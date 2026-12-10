/// Decides how often a full-screen ad may appear: at most one per [everyPhotos]
/// saved photos and one per [minInterval]. Pure logic, so the pacing is testable.
class InterstitialPolicy {
  InterstitialPolicy({
    required this.everyPhotos,
    required this.minInterval,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final int everyPhotos;
  final Duration minInterval;
  final DateTime Function() _clock;

  int _photosSinceAd = 0;
  DateTime? _lastShown;

  void recordPhoto() => _photosSinceAd++;

  bool get shouldShow {
    if (everyPhotos <= 0) return false; // disabled
    if (_photosSinceAd < everyPhotos) return false;
    final last = _lastShown;
    return last == null || _clock().difference(last) >= minInterval;
  }

  void markShown() {
    _photosSinceAd = 0;
    _lastShown = _clock();
  }
}
