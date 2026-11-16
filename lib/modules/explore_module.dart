import 'package:flutter/material.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../core/camera/camera_service.dart';
import '../core/commands.dart';
import '../core/i18n.dart';
import '../core/settings.dart';
import '../core/speech/speaker.dart';
import '../core/vision/announcer.dart';
import '../core/vision/color_names.dart';
import '../core/vision/detection.dart';
import '../core/vision/frame.dart';
import '../core/vision/labels_ur.dart';
import '../core/vision/vision_worker.dart';
import 'module.dart';

/// Object recognition + scene description.
///
/// Live: announces objects as they come into view with their direction.
/// Tap: a full description of the scene (place type, objects with rough
/// distances, lighting, whether there is text to read).
class ExploreModule extends AssistModule {
  @override
  String get id => 'explore';
  @override
  String get title => tr('Explore', 'آس پاس دیکھیں');
  @override
  IconData get icon => Icons.visibility;
  @override
  Color get color => const Color(0xFF0F3D5C);
  @override
  String get hint => tr(
      'Point the camera around. I will name objects as they appear. Tap to describe the whole scene. Double tap to pause live announcements.',
      'کیمرہ ادھر ادھر گھمائیں۔ جو چیز نظر آئے گی میں اس کا نام بتاؤں گا۔ پورا منظر سننے کے لیے ایک بار تھپتھپائیں۔ مسلسل اعلانات روکنے کے لیے دو بار تھپتھپائیں۔');
  @override
  String get help => tr(
      'Explore mode recognizes about 80 kinds of everyday objects, such as people, chairs, cups, bottles, laptops, cars and animals, and tells you where they are: on your left, ahead, or on your right. Walls and doors are not recognized as objects. '
          'Tap once for a detailed scene description, including a guess of the kind of place, rough distances, the lighting, and whether there is text to read. '
          'Double tap to turn live announcements on or off.',
      'یہ موڈ روزمرہ کی تقریباً 80 قسم کی چیزیں پہچانتا ہے، جیسے لوگ، کرسیاں، کپ، بوتلیں، لیپ ٹاپ، گاڑیاں اور جانور، اور بتاتا ہے کہ وہ کہاں ہیں: آپ کے بائیں، سامنے یا دائیں۔ دیواریں اور دروازے پہچانے نہیں جاتے۔ '
          'پورے منظر کی تفصیل کے لیے ایک بار تھپتھپائیں، اس میں جگہ کا اندازہ، فاصلے، روشنی اور لکھائی کی موجودگی شامل ہے۔ '
          'مسلسل اعلانات بند یا شروع کرنے کے لیے دو بار تھپتھپائیں۔');
  @override
  String get tapLabel => tr('Describe scene', 'منظر بیان کریں');
  @override
  String get doubleTapLabel =>
      live ? tr('Pause live announcements', 'اعلانات روکیں') : tr('Resume live announcements', 'اعلانات شروع کریں');

  bool live = true;
  final _announcer = Announcer<Detection>();
  List<Detection> lastDetections = const [];
  ImageLabeler? _labeler;
  TextRecognizer? _textRecognizer;
  bool _describing = false;

  @override
  Future<void> onEnter() async {
    _announcer.reset();
    status = live ? tr('Looking…', 'دیکھ رہا ہوں…') : tr('Live announcements paused', 'اعلانات رکے ہوئے ہیں');
  }

  @override
  Future<void> onExit() async {
    await _labeler?.close();
    _labeler = null;
    await _textRecognizer?.close();
    _textRecognizer = null;
  }

  @override
  Future<void> onFrame(NV21Frame frame) async {
    if (_describing) return;
    final r = await VisionWorker.instance.run(frame, const VisionRequest(objects: true, objectConf: 0.45));
    lastDetections = r.objects;
    if (!active || _describing) return;
    status = r.objects.isEmpty ? tr('Nothing recognized', 'کچھ پہچانا نہیں گیا') : describeDetections(r.objects);
    if (!live) return;
    final byLabel = <String, (Detection, String)>{};
    for (final d in r.objects) {
      final prev = byLabel[d.label];
      if (prev == null || d.box.area > prev.$1.box.area) {
        byLabel[d.label] = (d, directionWord(d.box.centerX));
      }
    }
    final news = _announcer.update(byLabel, DateTime.now());
    if (news.isNotEmpty) {
      final phrase = news.take(3).map((d) => '${objectName(d.label)} ${_dir(d.box.centerX)}').join(tr(', ', '، '));
      cues.tick();
      await say(phrase, mode: SpeakMode.ifIdle);
    }
  }

  String _dir(double cx) => Settings.instance.useClockDirections
      ? tr('at ${clockDirection(cx)}', clockDirection(cx))
      : directionPhrase(cx);

  @override
  Future<void> onTap() => describeScene();

  @override
  Future<void> onDoubleTap() async {
    live = !live;
    _announcer.reset();
    status = live ? tr('Looking…', 'دیکھ رہا ہوں…') : tr('Live announcements paused', 'اعلانات رکے ہوئے ہیں');
    await say(live
        ? tr('Live announcements on.', 'مسلسل اعلانات جاری ہیں۔')
        : tr('Live announcements paused. Tap to describe the scene.', 'اعلانات روک دیے گئے۔ منظر سننے کے لیے تھپتھپائیں۔'));
  }

  @override
  Future<bool> handle(Command c) async {
    switch (c.intent) {
      case VoiceIntent.describeScene:
        await describeScene();
        return true;
      case VoiceIntent.whatsAhead:
        await whatsAhead();
        return true;
      default:
        return false;
    }
  }

  Future<void> whatsAhead() async {
    final frame = await CameraService.instance.nextFrame();
    if (frame == null) return say(cameraNotReady);
    final r = await VisionWorker.instance.run(frame, const VisionRequest(objects: true, objectConf: 0.4));
    if (r.objects.isEmpty) {
      return say(tr('I do not recognize any objects. Try tapping for a full scene description.',
          'مجھے کوئی چیز پہچان میں نہیں آئی۔ پورے منظر کی تفصیل کے لیے تھپتھپائیں۔'));
    }
    await say(_withDistances(r.objects));
  }

  String _withDistances(List<Detection> dets) {
    final sorted = [...dets]..sort((a, b) => b.box.area.compareTo(a.box.area));
    final parts = <String>[];
    final seen = <String>{};
    for (final d in sorted) {
      if (!seen.add(d.label)) continue;
      final dist = estimateDistanceMeters(d);
      final count = dets.where((x) => x.label == d.label).length;
      final noun = countedName(d.label, count);
      parts.add('$noun ${_dir(d.box.centerX)}${dist != null ? '${tr(', ', '، ')}${distancePhrase(dist)}' : ''}');
      if (parts.length >= 6) break;
    }
    return '${joinSpoken(parts)}.';
  }

  Future<void> describeScene() async {
    if (_describing) return;
    _describing = true;
    status = tr('Describing…', 'بیان کر رہا ہوں…');
    cues.confirm();
    try {
      final cam = CameraService.instance;
      final frame = await cam.nextFrame();
      if (frame == null) {
        await say(cameraNotReady);
        return;
      }
      final input = cam.toInputImage(frame);
      _labeler ??= ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: 0.6));
      _textRecognizer ??= TextRecognizer(script: TextRecognitionScript.latin);
      final results = await Future.wait([
        VisionWorker.instance.run(frame, const VisionRequest(objects: true, objectConf: 0.35)),
        _labeler!.processImage(input),
        _textRecognizer!.processImage(input),
      ]);
      final objects = (results[0] as VisionResult).objects;
      final labels = results[1] as List<ImageLabel>;
      final text = results[2] as RecognizedText;
      final luma = meanLuma(frame);
      final description = composeSceneDescription(
        objects: objects,
        labels: labels.map((l) => (l.label, l.confidence)).toList(),
        textWordCount: text.text.split(RegExp(r'\s+')).where((w) => w.length > 1).length,
        luma: luma,
        dominant: dominantColors(sampleRegion(frame, NormRect.full, 16), k: 3),
        clock: Settings.instance.useClockDirections,
      );
      status = description;
      await log('scene', description);
      await say(description);
    } catch (e) {
      await say(tr('Sorry, I could not describe the scene.', 'معاف کیجیے، میں منظر بیان نہیں کر سکا۔'));
    } finally {
      _describing = false;
    }
  }
}

/// Urdu names for the ML Kit scene labels that describe a place.
const Map<String, String> placeWordsUrdu = {
  'room': 'کمرہ',
  'kitchen': 'باورچی خانہ',
  'bathroom': 'غسل خانہ',
  'bedroom': 'سونے کا کمرہ',
  'office': 'دفتر',
  'classroom': 'کلاس روم',
  'restaurant': 'ریستوران',
  'shop': 'دکان',
  'store': 'دکان',
  'street': 'گلی',
  'road': 'سڑک',
  'building': 'عمارت',
  'sky': 'آسمان',
  'garden': 'باغ',
  'park': 'پارک',
  'beach': 'ساحل',
  'stairs': 'سیڑھیاں',
  'hallway': 'راہداری',
  'mosque': 'مسجد',
  'market': 'بازار',
  'car': 'گاڑی',
  'bus': 'بس',
  'train': 'ریل گاڑی',
  'desk': 'میز',
  'couch': 'صوفہ',
  'bed': 'بستر',
  'tree': 'درخت',
  'grass': 'گھاس',
  'water': 'پانی',
  'snow': 'برف',
  'night': 'رات',
  'city': 'شہر',
  'house': 'گھر',
  'window': 'کھڑکی',
  'door': 'دروازہ',
  'curtain': 'پردہ',
  'wall': 'دیوار',
  'ceiling': 'چھت',
  'floor': 'فرش',
  'shelf': 'الماری',
  'table': 'میز',
};

/// Urdu light level phrase.
String _lightUr(double luma) {
  if (luma < 25) return 'بہت اندھیرا';
  if (luma < 60) return 'مدھم روشنی';
  if (luma < 140) return 'درمیانی روشنی';
  if (luma < 200) return 'اچھی روشنی';
  return 'بہت تیز روشنی';
}

/// Builds a natural spoken scene description from offline model outputs.
String composeSceneDescription({
  required List<Detection> objects,
  required List<(String, double)> labels,
  required int textWordCount,
  required double luma,
  required List<ColorShare> dominant,
  bool clock = false,
}) {
  final ur = L10n.isUrdu;
  final sentences = <String>[];
  final objectLabels = objects.map((o) => o.label.toLowerCase()).toSet();
  // Labels that describe the place rather than repeat detected objects.
  final placeWords = placeWordsUrdu.keys.toSet();
  final sceneLabels =
      labels.where((l) => !objectLabels.contains(l.$1.toLowerCase())).map((l) => l.$1.toLowerCase()).toList();
  final places = sceneLabels.where(placeWords.contains).take(3).toList();
  // ML Kit labels are English only; in Urdu just mention places we can name.
  final others = ur ? <String>[] : sceneLabels.where((l) => !placeWords.contains(l)).take(3).toList();
  if (places.isNotEmpty) {
    sentences.add(ur
        ? 'یہ ${joinSpoken(places.map((p) => placeWordsUrdu[p]!).toList())} لگتا ہے۔'
        : 'This looks like ${joinSpoken(places.map((p) => withArticle(p)).toList())}.');
  } else if (others.isNotEmpty) {
    sentences.add('I think I see ${joinSpoken(others)}.');
  }
  if (objects.isNotEmpty) {
    final sorted = [...objects]..sort((a, b) => b.box.area.compareTo(a.box.area));
    final parts = <String>[];
    final seen = <String>{};
    for (final d in sorted) {
      if (!seen.add(d.label)) continue;
      final n = objects.where((x) => x.label == d.label).length;
      final noun = countedName(d.label, n);
      final dir = clock ? tr('at ${clockDirection(d.box.centerX)}', clockDirection(d.box.centerX)) : directionPhrase(d.box.centerX);
      final dist = estimateDistanceMeters(d);
      parts.add('$noun $dir${dist != null && parts.length < 3 ? '${tr(', ', '، ')}${distancePhrase(dist)}' : ''}');
      if (parts.length >= 6) break;
    }
    sentences.add(ur
        ? '${joinSpoken(parts)} ہے۔'
        : 'There ${objects.length == 1 ? 'is' : 'are'} ${joinSpoken(parts)}.');
  } else if (places.isEmpty && others.isEmpty) {
    sentences.add(tr('I cannot make out anything specific.', 'مجھے کوئی خاص چیز سمجھ نہیں آ رہی۔'));
  }
  if (places.isNotEmpty && others.isNotEmpty && objects.length < 3) {
    sentences.add('I also notice ${joinSpoken(others.take(2).toList())}.');
  }
  final main = dominant.isNotEmpty ? colorName(dominant.first.color.name) : null;
  sentences.add(ur
      ? '${_lightUr(luma)} ہے${main != null ? '، اور زیادہ تر رنگ $main ہے' : ''}۔'
      : 'The lighting is ${lightLevel(luma)}${main != null ? ', and the main color is $main' : ''}.');
  if (textWordCount >= 3) {
    sentences.add(textWordCount > 25
        ? tr('There is a lot of text here; use the text reader to read it.', 'یہاں کافی لکھائی ہے؛ پڑھنے کے لیے متن موڈ استعمال کریں۔')
        : tr('There is some text visible.', 'کچھ لکھائی نظر آ رہی ہے۔'));
  }
  return sentences.join(' ');
}
