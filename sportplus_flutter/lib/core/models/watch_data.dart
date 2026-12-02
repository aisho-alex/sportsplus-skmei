/// Снимок показателей, присланный часами.
class WatchData {
  const WatchData({
    required this.steps,
    required this.calories,
    required this.distanceMeters,
    required this.heartRate,
    required this.recordedAt,
  });

  final int steps;
  final int calories;
  final double distanceMeters;
  final int heartRate;
  final DateTime recordedAt;
}
