import 'dart:async';
import 'dart:math' as math;

import 'package:sensors_plus/sensors_plus.dart';

/// How the phone (and so the back camera) is held, from the accelerometer.
///
/// [pitchDeg] is the angle of the camera's optical axis below the horizon:
/// 0 when the phone is upright, positive when it is tilted to look down
/// (90 = lying flat, camera at the floor), negative when looking up.
class DevicePose {
  DevicePose._();
  static final DevicePose instance = DevicePose._();

  StreamSubscription<AccelerometerEvent>? _sub;
  double _gx = 0, _gy = 9.8, _gz = 0;
  DateTime? _last;
  int _users = 0;

  /// Null until the first sensor reading (or on a phone without one).
  double? get pitchDeg {
    if (_last == null) return null;
    return math.atan2(_gz, _gy) * 180 / math.pi;
  }

  /// Sideways tilt in degrees (0 = upright portrait).
  double? get rollDeg {
    if (_last == null) return null;
    return math.atan2(_gx, _gy) * 180 / math.pi;
  }

  void acquire() {
    _users++;
    _sub ??= accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
      // Low-pass so walking bounce does not swing the estimate.
      const a = 0.15;
      _gx = _gx * (1 - a) + e.x * a;
      _gy = _gy * (1 - a) + e.y * a;
      _gz = _gz * (1 - a) + e.z * a;
      _last = DateTime.now();
    }, onError: (_) {});
  }

  void release() {
    _users = math.max(0, _users - 1);
    if (_users == 0) {
      _sub?.cancel();
      _sub = null;
      _last = null;
    }
  }
}
