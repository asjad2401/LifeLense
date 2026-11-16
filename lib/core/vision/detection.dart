import 'dart:math' as math;
import 'dart:typed_data';

import '../i18n.dart';
import 'frame.dart';
import 'geometry.dart';
import 'labels_ur.dart';

/// One detected object, with its box in normalized upright coordinates.
class Detection {
  final int classId;
  final String label;
  final double confidence;
  final NormRect box;

  const Detection(this.classId, this.label, this.confidence, this.box);

  Map<String, Object> toMessage() => {'c': classId, 'l': label, 'p': confidence, 'b': box.toList()};

  static Detection fromMessage(Map m) => Detection(
        m['c'] as int,
        m['l'] as String,
        (m['p'] as num).toDouble(),
        NormRect.fromList(m['b'] as List),
      );

  @override
  String toString() => 'Detection($label ${confidence.toStringAsFixed(2)} $box)';
}

/// Decodes a YOLOv8/YOLO11 TFLite head output of shape [1, 4 + nc, N] where
/// the first four rows are cx, cy, w, h in model-input pixels.
List<Detection> decodeYolo(
  Float32List out,
  int numClasses,
  int numAnchors,
  List<String> labels,
  LetterboxInfo lb, {
  double confThreshold = 0.35,
  double iouThreshold = 0.45,
  bool classAgnosticNms = false,
  int maxDetections = 30,
}) {
  final candidates = <Detection>[];
  for (int i = 0; i < numAnchors; i++) {
    double best = 0;
    int bestC = -1;
    for (int c = 0; c < numClasses; c++) {
      final s = out[(4 + c) * numAnchors + i];
      if (s > best) {
        best = s;
        bestC = c;
      }
    }
    if (best < confThreshold) continue;
    final cx = out[i], cy = out[numAnchors + i];
    final w = out[2 * numAnchors + i], h = out[3 * numAnchors + i];
    final box = lb.toUpright(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2);
    if (box.area <= 0) continue;
    candidates.add(Detection(bestC, labels[bestC], best, box));
  }
  return nonMaxSuppression(candidates,
      iouThreshold: iouThreshold, classAgnostic: classAgnosticNms, maxDetections: maxDetections);
}

List<Detection> nonMaxSuppression(
  List<Detection> dets, {
  double iouThreshold = 0.45,
  bool classAgnostic = false,
  int maxDetections = 30,
}) {
  final sorted = [...dets]..sort((a, b) => b.confidence.compareTo(a.confidence));
  final kept = <Detection>[];
  for (final d in sorted) {
    var suppressed = false;
    for (final k in kept) {
      if ((classAgnostic || k.classId == d.classId) && k.box.iou(d.box) > iouThreshold) {
        suppressed = true;
        break;
      }
    }
    if (!suppressed) {
      kept.add(d);
      if (kept.length >= maxDetections) break;
    }
  }
  return kept;
}

/// Horizontal direction key for a point in normalized x. These keys are
/// language-neutral identifiers; use [directionPhrase] for speech.
String directionWord(double cx) {
  if (cx < 0.2) return 'far left';
  if (cx < 0.4) return 'left';
  if (cx <= 0.6) return 'ahead';
  if (cx <= 0.8) return 'right';
  return 'far right';
}

/// Clock-face direction for a point in normalized x, given the horizontal
/// field of view of the upright image (about 40-50 degrees on phones).
String clockDirection(double cx, {double hfovDeg = 48}) {
  final deg = (cx - 0.5) * hfovDeg;
  final hour = (12 + (deg / 30).round()) % 12;
  final h = hour == 0 ? 12 : hour;
  return tr("$h o'clock", '$h بجے کی سمت');
}

/// Spoken phrase for a direction, e.g. "on your left" / "ahead".
String directionPhrase(double cx) {
  switch (directionWord(cx)) {
    case 'far left':
      return tr('on your far left', 'آپ کے بالکل بائیں');
    case 'left':
      return tr('on your left', 'آپ کے بائیں');
    case 'right':
      return tr('on your right', 'آپ کے دائیں');
    case 'far right':
      return tr('on your far right', 'آپ کے بالکل دائیں');
    default:
      return tr('ahead', 'سامنے');
  }
}

/// Estimated distance in meters to [d], or null if unknown. See
/// [estimateDistance] for how the cues are combined.
double? estimateDistanceMeters(Detection d, {CameraPose pose = const CameraPose()}) =>
    estimateDistance(d.label, d.box, pose: pose);

/// "about 2 meters away" style phrasing.
String distancePhrase(double meters) {
  if (meters < 1) return tr('very close', 'بہت قریب');
  if (meters < 1.5) return tr('about 1 meter away', 'تقریباً ایک میٹر دور');
  if (meters > 10) return tr('far away', 'کافی دور');
  final m = meters.round();
  return tr('about $m meters away', 'تقریباً $m میٹر دور');
}

/// Object name with its count in the active language: "a chair",
/// "2 people", "کرسی", "2 لوگ".
String countedName(String label, int n) {
  if (L10n.isUrdu) return n == 1 ? objectName(label) : '$n ${objectPluralUr(label)}';
  return n == 1 ? withArticle(label) : '$n ${pluralize(label)}';
}

/// Groups detections by label and describes them with counts and
/// directions, e.g. "2 people ahead, a chair on your left".
String describeDetections(List<Detection> dets, {int maxItems = 6}) {
  if (dets.isEmpty) return '';
  final byLabel = <String, List<Detection>>{};
  for (final d in dets) {
    byLabel.putIfAbsent(d.label, () => []).add(d);
  }
  final entries = byLabel.entries.toList()
    ..sort((a, b) {
      // Bigger (closer) things first.
      final aa = a.value.map((d) => d.box.area).reduce(math.max);
      final bb = b.value.map((d) => d.box.area).reduce(math.max);
      return bb.compareTo(aa);
    });
  final parts = <String>[];
  for (final e in entries.take(maxItems)) {
    final n = e.value.length;
    final meanX = e.value.map((d) => d.box.centerX).reduce((a, b) => a + b) / n;
    parts.add('${countedName(e.key, n)} ${directionPhrase(meanX)}');
  }
  return joinSpoken(parts);
}

String withArticle(String noun) {
  if (L10n.isUrdu) return objectName(noun);
  const vowels = 'aeiou';
  return '${vowels.contains(noun[0].toLowerCase()) ? 'an' : 'a'} $noun';
}

String pluralize(String noun) {
  if (L10n.isUrdu) return objectPluralUr(noun);
  const irregular = {
    'person': 'people',
    'mouse': 'mice',
    'knife': 'knives',
    'sheep': 'sheep',
    'skis': 'skis',
    'scissors': 'scissors',
    'wine glass': 'wine glasses',
    'bus': 'buses',
    'couch': 'couches',
    'bench': 'benches',
    'sandwich': 'sandwiches',
    'toothbrush': 'toothbrushes',
  };
  if (irregular.containsKey(noun)) return irregular[noun]!;
  if (noun.endsWith('s') || noun.endsWith('x') || noun.endsWith('ch')) {
    return '${noun}es';
  }
  return '${noun}s';
}

/// "a, b and c" / "a، b اور c".
String joinSpoken(List<String> parts) {
  if (parts.isEmpty) return '';
  if (parts.length == 1) return parts.first;
  final and = tr(' and ', ' اور ');
  final sep = tr(', ', '، ');
  return '${parts.sublist(0, parts.length - 1).join(sep)}$and${parts.last}';
}

/// Capitalizes the first letter (no-op for Urdu).
String capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
