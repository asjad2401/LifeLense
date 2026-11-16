// ignore_for_file: avoid_print
// Monte-Carlo comparison of the obstacle distance estimators.
//
//   dart run tools/sim_distance.dart
//
// Objects of known class are placed on the floor at known distances in
// front of a phone held at chest height. Their bounding boxes are produced
// with a pinhole camera model (including the box being cut off by the
// frame edges, which is what happens to close obstacles), perturbed with
// realistic errors (true phone height and tilt, sensor tilt noise, object
// height variation, box jitter), and fed to:
//   * the original estimator (apparent height only), and
//   * the pose-aware estimator in lib/core/vision/geometry.dart.
// Prints median absolute error per distance and how often a truly close
// obstacle (< 1.5 m) is reported as close, which is what drives "Stop".
import 'dart:math' as math;

import 'package:vision_assist/core/vision/frame.dart';
import 'package:vision_assist/core/vision/geometry.dart';

/// The estimator before this change (apparent height only).
double? oldEstimate(String label, NormRect box, {double vfovDeg = 65}) {
  final realH = typicalHeights[label];
  final h = box.height;
  if (h <= 0.01) return null;
  final focal = 0.5 / math.tan(vfovDeg * math.pi / 360);
  final touchesEdge = box.top < 0.02 || box.bottom > 0.98;
  if (realH == null) return h > 0.8 ? 0.5 : null;
  final dist = realH * focal / h;
  if (touchesEdge && h > 0.85) return math.min(dist, 0.8);
  return dist;
}

double gauss(math.Random r) {
  final u1 = r.nextDouble().clamp(1e-9, 1.0), u2 = r.nextDouble();
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
}

void main() {
  final rnd = math.Random(42);
  const classes = {'person': 0.08, 'chair': 0.10, 'car': 0.08, 'dog': 0.25, 'bench': 0.10, 'potted plant': 0.3};
  const distances = [0.75, 1.0, 1.5, 2.0, 3.0, 4.0, 5.0];
  const vfov = 63.0;
  const trials = 4000;
  final tanHalf = math.tan(vfov * math.pi / 360);

  double yOf(double z, double d, double heightM, double pitchDeg) {
    final below = math.atan((heightM - z) / d) * 180 / math.pi; // below horizon
    final rel = (below - pitchDeg) * math.pi / 180;
    return 0.5 + math.tan(rel) / (2 * tanHalf);
  }

  print('Distance estimator simulation ($trials trials per distance, vFOV $vfov deg)');
  print('Errors: true phone height 1.25 +/- 0.12 m (app assumes 1.25), tilt U(0,30) deg,');
  print('tilt sensor noise 3 deg, object height +/- class sd, box edges +/- 1.5% jitter.\n');
  print('dist | old median abs err | new median abs err | old no-estimate | new no-estimate');
  final closeOld = <bool>[], closeNew = <bool>[];
  final farOld = <bool>[], farNew = <bool>[];
  for (final d in distances) {
    final eOld = <double>[], eNew = <double>[];
    int missOld = 0, missNew = 0;
    for (int t = 0; t < trials; t++) {
      final label = classes.keys.elementAt(rnd.nextInt(classes.length));
      final h = typicalHeights[label]! * (1 + classes[label]! * gauss(rnd));
      final camH = 1.25 + 0.12 * gauss(rnd);
      final pitch = rnd.nextDouble() * 30;
      final measuredPitch = pitch + 3 * gauss(rnd);
      var top = yOf(h, d, camH, pitch), bottom = yOf(0, d, camH, pitch);
      if (bottom < 0 || top > 1) continue; // not in view at all
      top = (top + 0.015 * gauss(rnd)).clamp(0.0, 1.0);
      bottom = (bottom + 0.015 * gauss(rnd)).clamp(0.0, 1.0);
      if (bottom - top < 0.02) continue;
      final box = NormRect(0.4, top, 0.6, bottom);
      final o = oldEstimate(label, box);
      final n = estimateDistance(label, box, pose: CameraPose(pitchDeg: measuredPitch, heightM: 1.25, vfovDeg: vfov));
      if (o == null) {
        missOld++;
      } else {
        eOld.add((o - d).abs());
      }
      if (n == null) {
        missNew++;
      } else {
        eNew.add((n - d).abs());
      }
      if (d < 1.5) {
        closeOld.add(o != null && o < 1.5);
        closeNew.add(n != null && n < 1.5);
      }
      if (d >= 3) {
        farOld.add(o != null && o < 1.5);
        farNew.add(n != null && n < 1.5);
      }
    }
    double med(List<double> v) {
      if (v.isEmpty) return double.nan;
      v.sort();
      return v[v.length ~/ 2];
    }

    print('${d.toStringAsFixed(2).padLeft(4)} | ${med(eOld).toStringAsFixed(2).padLeft(18)} | '
        '${med(eNew).toStringAsFixed(2).padLeft(18)} | ${missOld.toString().padLeft(15)} | ${missNew.toString().padLeft(15)}');
  }
  double rate(List<bool> v) => v.isEmpty ? double.nan : v.where((x) => x).length / v.length;
  print('\nTruly close (< 1.5 m) reported as close: old ${(rate(closeOld) * 100).toStringAsFixed(1)}%, '
      'new ${(rate(closeNew) * 100).toStringAsFixed(1)}%');
  print('Far (>= 3 m) wrongly reported as close: old ${(rate(farOld) * 100).toStringAsFixed(1)}%, '
      'new ${(rate(farNew) * 100).toStringAsFixed(1)}%');
}
