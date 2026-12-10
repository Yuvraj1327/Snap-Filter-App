/// Clockwise rotation (0/90/180/270) that makes a camera frame upright for
/// face detection. Follows Google's ML Kit camera guidance:
/// iOS frames only need the sensor orientation; on Android the device
/// orientation is compensated and differs for front vs back cameras.
int frameRotationDegrees({
  required int sensorOrientation,
  required int deviceOrientationDegrees,
  required bool isFrontCamera,
  required bool isAndroid,
}) {
  if (!isAndroid) return sensorOrientation % 360;
  return isFrontCamera
      ? (sensorOrientation + deviceOrientationDegrees) % 360
      : (sensorOrientation - deviceOrientationDegrees + 360) % 360;
}
