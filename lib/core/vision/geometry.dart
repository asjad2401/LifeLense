import 'dart:math' as math;

import 'frame.dart';

/// What we know about the camera when a frame was taken.
class CameraPose {
  /// Angle of the optical axis below the horizon in degrees (positive =
  /// looking down). Null when the phone has no accelerometer reading.
  final double? pitchDeg;

  /// Height of the camera above the floor in meters (chest height when
  /// the phone is held in front of the body).
  final double heightM;

  /// Vertical field of view of the upright (portrait) image in degrees.
  /// Phone main cameras are about 60-67 degrees along the long side.
  final double vfovDeg;

  /// Upright image width / height (portrait frames are < 1).
  final double aspect;

  const CameraPose({this.pitchDeg, this.heightM = 1.25, this.vfovDeg = 63, this.aspect = 0.75});

  double get tanHalfV => math.tan(vfovDeg * math.pi / 360);
  double get tanHalfH => tanHalfV * aspect;

  /// Angle below the horizon (degrees) of normalized image row [y].
  double depressionAt(double y) {
    final below = math.atan((y - 0.5) * 2 * tanHalfV) * 180 / math.pi;
    return (pitchDeg ?? 0) + below;
  }

  /// Distance along the floor to the point seen at image row [y], or null
  /// if that row is at or above the horizon.
  double? groundDistanceAt(double y) {
    if (pitchDeg == null) return null;
    final a = depressionAt(y);
    if (a < 1.5) return null;
    return heightM / math.tan(a * math.pi / 180);
  }

  /// Sideways offset in meters, at distance [d], of normalized column [x]
  /// (negative = left of the camera axis).
  double lateralAt(double x, double d) => d * (x - 0.5) * 2 * tanHalfH;
}

/// Rough real-world heights in meters for common COCO classes.
const Map<String, double> typicalHeights = {
  'person': 1.65,
  'bicycle': 1.0,
  'car': 1.5,
  'motorcycle': 1.1,
  'bus': 3.0,
  'truck': 3.0,
  'traffic light': 0.9,
  'fire hydrant': 0.7,
  'stop sign': 0.75,
  'parking meter': 1.3,
  'bench': 0.85,
  'dog': 0.6,
  'cat': 0.3,
  'horse': 1.6,
  'cow': 1.4,
  'chair': 0.9,
  'couch': 0.85,
  'potted plant': 0.6,
  'bed': 0.6,
  'dining table': 0.75,
  'toilet': 0.75,
  'tv': 0.6,
  'refrigerator': 1.75,
  'suitcase': 0.65,
  'backpack': 0.5,
  'umbrella': 0.9,
  'bottle': 0.25,
  'cup': 0.1,
  'laptop': 0.25,
  'oven': 0.9,
  'sink': 0.3,
  'skateboard': 0.12,
};

/// Classes that do not stand on the floor, so the bottom of their box
/// says nothing about their distance.
const Set<String> offGroundClasses = {
  'traffic light',
  'stop sign',
  'tv',
  'sink',
  'umbrella',
  'backpack',
  'bottle',
  'cup',
  'laptop',
  'clock',
  'kite',
  'bird',
  'airplane',
};

/// Estimates the distance in meters to an object with box [box] and class
/// [label].
///
/// Combines three cues, because each fails in a different case:
///  * ground contact: the bottom of the box, the camera height and its
///    tilt give the distance along the floor (needs the bottom visible);
///  * apparent height versus the typical height of the class (needs the
///    whole object visible);
///  * when the bottom is cut off by the frame - which is exactly what
///    happens with close obstacles - the top edge, the class height and
///    the camera height still pin it down, and the distance at the bottom
///    of the frame is an upper bound.
///
/// The old estimate used apparent height only, so a chair one meter away
/// with only its backrest in view looked small and therefore "far away".
double? estimateDistance(String label, NormRect box, {CameraPose pose = const CameraPose()}) {
  final h = box.height;
  if (h <= 0.01) return null;
  final realH = typicalHeights[label];
  final cutTop = box.top < 0.02;
  final cutBottom = box.bottom > 0.98;
  final onGround = !offGroundClasses.contains(label);

  double? pinhole() => realH == null ? null : realH / (h * 2 * pose.tanHalfV);

  final upperBounds = <double>[];
  double? estimate;

  if (!cutBottom) {
    final g = onGround ? pose.groundDistanceAt(box.bottom) : null;
    final p = cutTop ? null : pinhole();
    if (cutTop && realH != null) upperBounds.add(pinhole()!);
    if (g != null && p != null) {
      estimate = math.exp(0.6 * math.log(g) + 0.4 * math.log(p));
    } else {
      estimate = g ?? p;
    }
  } else {
    // Bottom cut off: the object is closer than what the bottom of the
    // frame shows, and its apparent height is a lower bound on its true
    // height.
    if (onGround) {
      final ub = pose.groundDistanceAt(1.0);
      if (ub != null) upperBounds.add(ub);
    }
    if (realH != null) upperBounds.add(pinhole()!);
    if (!cutTop && realH != null && pose.pitchDeg != null) {
      final dh = realH - pose.heightM;
      final a = pose.depressionAt(box.top);
      if (dh.abs() > 0.25 && a.abs() > 2) {
        if (dh < 0 && a > 0) estimate = -dh / math.tan(a * math.pi / 180);
        if (dh > 0 && a < 0) estimate = dh / math.tan(-a * math.pi / 180);
      }
    }
  }

  if (upperBounds.isNotEmpty) {
    final ub = upperBounds.reduce(math.min);
    estimate = estimate == null ? ub * 0.8 : math.min(estimate, ub);
  }
  if (estimate == null) {
    // Unknown class size and no floor contact: only a very big box says
    // something (it is right in front of the camera).
    if (h > 0.8 || box.area > 0.5) return 0.6;
    return null;
  }
  return estimate.clamp(0.3, 40.0);
}
