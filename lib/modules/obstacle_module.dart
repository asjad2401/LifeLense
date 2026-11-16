import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/commands.dart';
import '../core/i18n.dart';
import '../core/nav/pose.dart';
import '../core/settings.dart';
import '../core/speech/speaker.dart';
import '../core/vision/detection.dart';
import '../core/vision/frame.dart';
import '../core/vision/geometry.dart';
import '../core/vision/labels.dart';
import '../core/vision/labels_ur.dart';
import '../core/vision/vision_worker.dart';
import 'module.dart';

/// Half-width in meters of the walking corridor in front of the user
/// (shoulders plus a margin for the swing of the arms and the cane).
const double corridorHalfWidth = 0.45;

/// A ranked hazard in the current frame.
class Hazard {
  final Detection detection;
  final double? meters;
  final bool inPath;
  final double urgency; // 0..1

  /// Positive when the hazard is getting closer, in meters per second.
  final double approachSpeed;

  const Hazard(this.detection, this.meters, this.inPath, this.urgency, {this.approachSpeed = 0});
}

/// Whether a box at distance [meters] overlaps the walking corridor.
bool inWalkingPath(NormRect box, double? meters, CameraPose pose) {
  if (meters == null) return box.right > 0.3 && box.left < 0.7;
  final l = pose.lateralAt(box.left, meters), r = pose.lateralAt(box.right, meters);
  return l < corridorHalfWidth && r > -corridorHalfWidth;
}

/// Scores detections as walking hazards. Pure so it can be tested.
List<Hazard> rankHazards(List<Detection> dets, {CameraPose pose = const CameraPose()}) {
  final res = <Hazard>[];
  for (final d in dets) {
    if (!obstacleLabels.contains(d.label)) continue;
    final h = scoreHazard(d, pose: pose);
    if (h != null) res.add(h);
  }
  res.sort((a, b) => b.urgency.compareTo(a.urgency));
  return res;
}

/// Urgency of one detection, or null if it does not matter for walking.
Hazard? scoreHazard(Detection d, {CameraPose pose = const CameraPose(), double approachSpeed = 0, double? meters}) {
  final m = meters ?? estimateDistanceMeters(d, pose: pose);
  final moving = movingHazards.contains(d.label);
  final inPath = inWalkingPath(d.box, m, pose);
  double closeness;
  if (m != null) {
    // 1.0 at arm's length, fading to 0 at the range we care about.
    final range = moving ? 10.0 : 5.0;
    closeness = ((range - m) / (range - 0.8)).clamp(0.0, 1.0);
  } else {
    closeness = (d.box.area * 2).clamp(0.0, 1.0);
  }
  double urgency;
  if (inPath) {
    urgency = closeness;
  } else {
    // Beside the path only matters when it is close enough to brush.
    urgency = (m != null && m > 2.0) ? closeness * 0.25 : closeness * 0.55;
  }
  if (moving) urgency *= 1.25;
  if (approachSpeed > 0.4) urgency += math.min(0.25, approachSpeed * 0.12);
  urgency = urgency.clamp(0.0, 1.0);
  if (urgency < 0.15) return null;
  return Hazard(d, m, inPath, urgency, approachSpeed: approachSpeed);
}

class _Track {
  Detection det;
  int hits = 1;
  int misses = 0;
  double? meters;
  double approach = 0;
  DateTime seen;
  _Track(this.det, this.meters, this.seen);
}

/// Follows hazards across frames so that a single-frame false detection
/// does not trigger an alert, distances are smoothed, and an object that
/// is coming closer is flagged.
class HazardTracker {
  final List<_Track> _tracks = [];

  /// Detections must be seen this many times before they count, unless
  /// they are very close (a single frame is enough to say "stop").
  final int confirmHits;

  HazardTracker({this.confirmHits = 2});

  void reset() => _tracks.clear();

  List<Hazard> update(List<Detection> dets, DateTime now, {CameraPose pose = const CameraPose()}) {
    final relevant = dets.where((d) => obstacleLabels.contains(d.label)).toList();
    final used = <_Track>{};
    for (final d in relevant) {
      _Track? best;
      double bestScore = 0;
      for (final t in _tracks) {
        if (used.contains(t) || t.det.label != d.label) continue;
        final iou = t.det.box.iou(d.box);
        final dc = math.sqrt(math.pow(t.det.box.centerX - d.box.centerX, 2) +
            math.pow(t.det.box.centerY - d.box.centerY, 2));
        final double score = iou > 0.1 ? iou + 0.5 : (dc < 0.18 ? 0.5 - dc : 0.0);
        if (score > bestScore) {
          bestScore = score;
          best = t;
        }
      }
      final m = estimateDistanceMeters(d, pose: pose);
      if (best == null) {
        _tracks.add(_Track(d, m, now));
        used.add(_tracks.last);
        continue;
      }
      used.add(best);
      final dt = now.difference(best.seen).inMilliseconds / 1000.0;
      if (m != null && best.meters != null && dt > 0) {
        final smoothed = best.meters! * 0.5 + m * 0.5;
        final speed = (best.meters! - smoothed) / dt;
        best.approach = best.approach * 0.6 + speed * 0.4;
        best.meters = smoothed;
      } else {
        best.meters = m ?? best.meters;
      }
      best.det = d;
      best.hits++;
      best.misses = 0;
      best.seen = now;
    }
    for (final t in _tracks) {
      if (!used.contains(t)) t.misses++;
    }
    _tracks.removeWhere((t) => t.misses > 2 || now.difference(t.seen).inMilliseconds > 1500);

    final out = <Hazard>[];
    for (final t in _tracks) {
      if (t.misses > 0) continue;
      final veryClose = t.meters != null && t.meters! < 1.2 && t.det.confidence > 0.45;
      if (t.hits < confirmHits && !veryClose) continue;
      final h = scoreHazard(t.det, pose: pose, approachSpeed: t.approach, meters: t.meters);
      if (h != null) out.add(h);
    }
    out.sort((a, b) => b.urgency.compareTo(a.urgency));
    return out;
  }
}

/// Spoken phrase for a hazard: "Chair ahead, about 2 meters away".
String hazardPhrase(Hazard h, {bool clock = false}) {
  final d = h.detection;
  final dir = clock ? tr('at ${clockDirection(d.box.centerX)}', clockDirection(d.box.centerX)) : directionPhrase(d.box.centerX);
  final dist = h.meters != null ? '${tr(', ', '، ')}${distancePhrase(h.meters!)}' : '';
  final coming = h.approachSpeed > 0.6 ? tr(', coming closer', '، قریب آ رہا ہے') : '';
  return '${capitalize(objectName(d.label))} $dir$dist$coming';
}

/// Continuous obstacle alerts while walking: vibration strength follows
/// how close the nearest obstacle in your path is, and speech names it.
class ObstacleModule extends AssistModule {
  @override
  String get id => 'obstacles';
  @override
  String get title => tr('Obstacle alerts', 'رکاوٹ سے خبردار');
  @override
  IconData get icon => Icons.directions_walk;
  @override
  Color get color => const Color(0xFF5C1A0F);
  @override
  String get hint => tr(
      'Hold the phone in front of your chest, camera facing forward and tilted slightly down. I will vibrate and speak when something is in your way. Tap to check the path. Double tap to pause.',
      'فون کو سینے کے سامنے رکھیں، کیمرہ آگے کی طرف اور تھوڑا نیچے جھکا ہوا۔ راستے میں کچھ آیا تو میں تھرتھراؤں گا اور بتاؤں گا۔ راستہ جانچنے کے لیے ایک بار تھپتھپائیں۔ روکنے کے لیے دو بار تھپتھپائیں۔');
  @override
  String get help => tr(
      'Obstacle alerts watch the path ahead. Stronger vibration means closer. People, vehicles, animals, furniture and other common obstacles are named with their direction and distance, and "stop" is said when something is right in front of you. '
          'I use the tilt of the phone to judge distance, so hold it steadily at chest height. I warn you if the camera is covered, too dark, or pointing at the floor or the sky. '
          'This is an aid only: it does not see walls, steps, holes or glass, so keep using your cane or guide. Tap to hear whether the path is clear. Double tap to pause or resume.',
      'رکاوٹ موڈ آگے کے راستے پر نظر رکھتا ہے۔ تیز تھرتھراہٹ کا مطلب ہے چیز قریب ہے۔ لوگ، گاڑیاں، جانور، فرنیچر اور دوسری عام رکاوٹیں سمت اور فاصلے کے ساتھ بتائی جاتی ہیں، اور جب کوئی چیز بالکل سامنے ہو تو میں "رکیں" کہوں گا۔ '
          'فاصلہ جانچنے کے لیے میں فون کا جھکاؤ استعمال کرتا ہوں، اس لیے اسے سینے کی اونچائی پر سیدھا رکھیں۔ اگر کیمرہ ڈھکا ہو، بہت اندھیرا ہو، یا فون زمین یا آسمان کی طرف ہو تو میں بتا دوں گا۔ '
          'یہ صرف ایک مدد ہے: دیواریں، سیڑھیاں، گڑھے اور شیشہ نظر نہیں آتے، اس لیے اپنی چھڑی یا ساتھی کا استعمال جاری رکھیں۔ راستہ صاف ہے یا نہیں، سننے کے لیے ایک بار تھپتھپائیں۔ روکنے یا دوبارہ شروع کرنے کے لیے دو بار تھپتھپائیں۔');
  @override
  String get tapLabel => tr('Check the path', 'راستہ جانچیں');
  @override
  String get doubleTapLabel => paused ? tr('Resume alerts', 'دوبارہ شروع کریں') : tr('Pause alerts', 'روکیں');

  bool paused = false;
  List<Hazard> hazards = const [];
  final HazardTracker _tracker = HazardTracker();
  final Map<String, DateTime> _lastSpoken = {};
  DateTime _lastBuzz = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastPoseHint = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastDarkHint = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _darkSince;
  DateTime? _clearSince;
  bool _warnedSinceClear = false;
  double _aspect = 0.75;

  CameraPose get pose => CameraPose(
        pitchDeg: DevicePose.instance.pitchDeg,
        heightM: Settings.instance.cameraHeight,
        aspect: _aspect,
      );

  String get _watching => tr('Watching the path', 'راستے پر نظر ہے');
  String get _pausedText => tr('Paused', 'رکا ہوا');

  bool _poseHeld = false;

  @override
  Future<void> onEnter() async {
    if (!_poseHeld) {
      _poseHeld = true;
      DevicePose.instance.acquire();
    }
    cues.keepScreenOn(true);
    _tracker.reset();
    hazards = const [];
    status = paused ? _pausedText : _watching;
  }

  @override
  Future<void> onExit() async {
    if (_poseHeld) {
      _poseHeld = false;
      DevicePose.instance.release();
    }
    cues.keepScreenOn(false);
    hazards = const [];
  }

  @override
  Future<void> onFrame(NV21Frame frame) async {
    _aspect = frame.uprightWidth / frame.uprightHeight;
    final now = DateTime.now();

    // A covered lens or a dark room makes the detector blind; say so
    // instead of silently reporting a clear path.
    final luma = meanLuma(frame);
    if (luma < 22) {
      _darkSince ??= now;
      if (!paused && active && now.difference(_darkSince!).inMilliseconds > 1500) {
        hazards = const [];
        status = tr('Camera covered or too dark', 'کیمرہ ڈھکا ہوا ہے یا بہت اندھیرا ہے');
        if (now.difference(_lastDarkHint).inSeconds > 12) {
          _lastDarkHint = now;
          await say(
              tr('I cannot see. The camera may be covered, or it is too dark. Say "flashlight" to turn on the light.',
                  'مجھے کچھ نظر نہیں آ رہا۔ شاید کیمرہ ڈھکا ہوا ہے یا بہت اندھیرا ہے۔ روشنی کے لیے "ٹارچ" کہیں۔'),
              mode: SpeakMode.ifIdle);
        }
      }
      return;
    }
    _darkSince = null;

    final r = await VisionWorker.instance.run(frame, const VisionRequest(objects: true, objectConf: 0.3));
    final p = pose;
    hazards = _tracker.update(r.objects, DateTime.now(), pose: p);
    if (!active || paused) {
      notifyListeners();
      return;
    }

    if (await _poseHint(p, now)) return;

    if (hazards.isEmpty) {
      status = tr('Path looks clear', 'راستہ صاف لگتا ہے');
      _clearSince ??= now;
      if (_warnedSinceClear && now.difference(_clearSince!).inMilliseconds > 2500) {
        _warnedSinceClear = false;
        cues.tick();
        await say(tr('Path clear.', 'راستہ صاف ہے۔'), mode: SpeakMode.ifIdle);
      }
      return;
    }
    _clearSince = null;
    final top = hazards.first;
    final clock = Settings.instance.useClockDirections;
    status = hazardPhrase(top, clock: clock);

    // Haptics: only for things in the path, faster when closer.
    final buzzEvery = (900 - 600 * top.urgency).round();
    if (top.inPath && top.urgency > 0.3 && now.difference(_lastBuzz).inMilliseconds > buzzEvery) {
      _lastBuzz = now;
      cues.obstacle(top.urgency);
    }

    final urgent = top.inPath && top.meters != null && top.meters! < 1.3 && top.urgency > 0.8;
    final key = '${top.detection.label}-${directionWord(top.detection.box.centerX)}-${urgent ? 'u' : 'n'}';
    final last = _lastSpoken[key];
    final repeatAfter = urgent ? 2 : (top.urgency > 0.6 ? 4 : 7);
    if (top.urgency >= 0.35 && (last == null || now.difference(last).inSeconds >= repeatAfter)) {
      _lastSpoken[key] = now;
      _warnedSinceClear = true;
      final phrase = hazardPhrase(top, clock: clock);
      await say(urgent ? '${tr('Stop.', 'رکیں۔')} $phrase' : phrase,
          mode: urgent ? SpeakMode.interrupt : SpeakMode.ifIdle);
    }
  }

  /// Tells the user when the phone is held so the camera cannot see the
  /// path. Returns true when a hint was given.
  Future<bool> _poseHint(CameraPose p, DateTime now) async {
    final pitch = p.pitchDeg;
    if (pitch == null || now.difference(_lastPoseHint).inSeconds < 10) return false;
    String? hint;
    if (pitch > 60) {
      hint = tr('The phone is pointing at the floor. Raise it so the camera looks ahead.',
          'فون زمین کی طرف ہے۔ اسے اوپر اٹھائیں تاکہ کیمرہ سامنے دیکھے۔');
    } else if (pitch < -15) {
      hint = tr('The phone is pointing up. Tilt the top towards you a little.',
          'فون اوپر کی طرف ہے۔ اسے تھوڑا نیچے جھکائیں۔');
    }
    if (hint == null) return false;
    _lastPoseHint = now;
    status = hint;
    await say(hint, mode: SpeakMode.ifIdle);
    return true;
  }

  @override
  Future<void> onTap() async {
    if (hazards.isEmpty) {
      return say(tr('No obstacles detected ahead. Remember I cannot see walls, steps or holes.',
          'سامنے کوئی رکاوٹ نظر نہیں آئی۔ یاد رکھیں، مجھے دیواریں، سیڑھیاں اور گڑھے نظر نہیں آتے۔'));
    }
    final clock = Settings.instance.useClockDirections;
    final parts = hazards.take(3).map((h) => hazardPhrase(h, clock: clock)).toList();
    await say('${joinSpoken(parts)}.');
  }

  @override
  Future<void> onDoubleTap() async {
    paused = !paused;
    _tracker.reset();
    hazards = const [];
    status = paused ? _pausedText : _watching;
    await say(paused ? tr('Obstacle alerts paused.', 'رکاوٹ کی اطلاع روک دی گئی۔') : tr('Obstacle alerts on.', 'رکاوٹ کی اطلاع جاری ہے۔'));
  }

  @override
  Future<bool> handle(Command c) async {
    if (c.intent == VoiceIntent.obstacles) {
      if (paused) await onDoubleTap();
      await onTap();
      return true;
    }
    return false;
  }
}
