import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import '../core/camera/camera_service.dart';
import '../core/commands.dart';
import '../core/i18n.dart';
import '../core/speech/speaker.dart';
import '../core/storage/store.dart';
import '../core/vision/announcer.dart';
import '../core/vision/detection.dart';
import '../core/vision/embedding.dart';
import '../core/vision/frame.dart';
import '../core/vision/vision_worker.dart';
import 'module.dart';

/// A face found in a frame and, if known, who it is.
class SeenFace {
  final NormRect box;
  final String? name;
  final double score;
  const SeenFace(this.box, this.name, this.score);
}

/// Recognizes people the user has saved, entirely on the phone.
class PeopleModule extends AssistModule {
  @override
  String get id => 'people';
  @override
  String get title => tr('People', 'لوگ');
  @override
  IconData get icon => Icons.face;
  @override
  Color get color => const Color(0xFF5C3A0F);
  @override
  String get hint => tr(
      'I will tell you when someone you saved is in front of the camera. Tap to hear who is here. Double tap to save a new person.',
      'جب کوئی محفوظ شخص کیمرے کے سامنے آئے گا تو میں بتاؤں گا۔ کون ہے، سننے کے لیے تھپتھپائیں۔ نیا شخص محفوظ کرنے کے لیے دو بار تھپتھپائیں۔');
  @override
  String get help => tr(
      'People mode recognizes faces you have saved. To save someone, ask their permission, double tap, say their name, and point the camera at their face from about one meter while they look at the phone. '
          'Afterwards, I will announce them when they appear, for example "Sara ahead". Tap to hear everyone in view. Say "list people" to hear who is saved, or "forget" followed by a name to delete someone. Face data never leaves the phone.',
      'یہ موڈ ان چہروں کو پہچانتا ہے جو آپ نے محفوظ کیے ہیں۔ کسی کو محفوظ کرنے کے لیے پہلے ان کی اجازت لیں، دو بار تھپتھپائیں، ان کا نام بولیں، اور تقریباً ایک میٹر سے کیمرہ ان کے چہرے کی طرف کریں۔ '
          'اس کے بعد جب وہ سامنے آئیں گے تو میں بتاؤں گا، مثلاً "سارہ سامنے"۔ سب کے بارے میں سننے کے لیے تھپتھپائیں۔ محفوظ لوگوں کی فہرست کے لیے "فہرست" کہیں، اور کسی کو ہٹانے کے لیے نام کے بعد "کو بھول جاؤ" کہیں۔ چہرے کا ڈیٹا فون سے باہر نہیں جاتا۔');
  @override
  String get tapLabel => tr('Who is here', 'کون ہے');
  @override
  String get doubleTapLabel => tr('Save a new person', 'نیا شخص محفوظ کریں');

  // MobileFaceNet cosine similarity on roll-aligned crops. Same person is
  // typically above 0.6; the margin guards against look-alikes. Tune with
  // real users if needed.
  static const double matchThreshold = 0.62;

  FaceDetector? _detector;
  List<GalleryEntry> _gallery = [];
  List<SeenFace> _seen = const [];
  final _announcer = Announcer<SeenFace>(cooldown: const Duration(seconds: 30));
  final Map<String, DateTime> _lastLogged = {};
  bool _enrolling = false;

  FaceDetector get detector => _detector ??= FaceDetector(
        options:
            FaceDetectorOptions(performanceMode: FaceDetectorMode.fast, minFaceSize: 0.12, enableClassification: false),
      );

  @override
  Future<void> onEnter() async {
    _gallery = await store.gallery(GalleryKind.person);
    _announcer.reset();
    status = _gallery.isEmpty
        ? tr('No saved people yet. Double tap to save someone.', 'ابھی کوئی شخص محفوظ نہیں۔ محفوظ کرنے کے لیے دو بار تھپتھپائیں۔')
        : tr('Looking for faces', 'چہرے تلاش کر رہا ہوں');
  }

  @override
  Future<void> onExit() async {
    await _detector?.close();
    _detector = null;
  }

  Future<List<SeenFace>> recognize(NV21Frame frame) async {
    final faces = await detector.processImage(CameraService.instance.toInputImage(frame));
    if (faces.isEmpty) return const [];
    final uw = frame.uprightWidth, uh = frame.uprightHeight;
    final used = faces.take(4).toList();
    final boxes = used
        .map((f) => NormRect(
                f.boundingBox.left / uw, f.boundingBox.top / uh, f.boundingBox.right / uw, f.boundingBox.bottom / uh)
            .clamp())
        .toList();
    if (_gallery.isEmpty) return boxes.map((b) => SeenFace(b, null, 0)).toList();
    final crops = boxes.map((b) => b.squareIn(uw, uh)).toList();
    final r = await VisionWorker.instance
        .run(frame, VisionRequest(faceRegions: crops, faceRolls: used.map((f) => f.headEulerAngleZ ?? 0).toList()));
    final res = <SeenFace>[];
    for (int i = 0; i < boxes.length; i++) {
      // Too small to tell people apart reliably.
      final tooSmall = boxes[i].width * uw < 60;
      final m =
          tooSmall ? null : bestGalleryMatch(r.faceEmbeddings[i], _gallery, threshold: matchThreshold, minMargin: 0.05);
      res.add(SeenFace(boxes[i], m?.entry.name, m?.score ?? 0));
    }
    return res;
  }

  @override
  Future<void> onFrame(NV21Frame frame) async {
    if (_enrolling) return;
    final seen = await recognize(frame);
    _seen = seen;
    if (!active || _enrolling) return;
    if (seen.isEmpty) {
      status = tr('No faces in view', 'کوئی چہرہ نظر نہیں آ رہا');
      return;
    }
    status = describeFaces(seen);
    final items = <String, (SeenFace, String)>{};
    for (final f in seen) {
      final key = f.name ?? 'unknown-${items.length}';
      items[key] = (f, directionWord(f.box.centerX));
    }
    final news = _announcer.update(items, DateTime.now());
    final known = news.where((f) => f.name != null).toList();
    if (known.isNotEmpty) {
      cues.tick();
      await say(joinSpoken(known.map((f) => '${f.name} ${directionPhrase(f.box.centerX)}').toList()),
          mode: SpeakMode.ifIdle);
      for (final f in known) {
        final last = _lastLogged[f.name!];
        if (last == null || DateTime.now().difference(last).inMinutes > 30) {
          _lastLogged[f.name!] = DateTime.now();
          await log('person', tr('Saw ${f.name}', '${f.name} سے ملاقات'), subject: f.name);
        }
      }
    } else if (news.isNotEmpty && _gallery.isEmpty) {
      await say(tr('A person ${directionPhrase(news.first.box.centerX)}.', 'ایک شخص ${directionPhrase(news.first.box.centerX)}۔'),
          mode: SpeakMode.ifIdle);
    }
  }

  String describeFaces(List<SeenFace> seen) {
    final parts = seen
        .map((f) => '${f.name ?? tr('someone I do not know', 'کوئی انجان شخص')} ${directionPhrase(f.box.centerX)}')
        .toList();
    return joinSpoken(parts);
  }

  @override
  Future<void> onTap() async {
    final frame = await CameraService.instance.nextFrame();
    if (frame == null) return say(cameraNotReady);
    final seen = await recognize(frame);
    if (seen.isEmpty) {
      return say(tr('I do not see any faces. Point the camera at head height.', 'مجھے کوئی چہرہ نظر نہیں آ رہا۔ کیمرہ سر کی اونچائی پر رکھیں۔'));
    }
    final n = seen.length;
    await say(tr('${n == 1 ? 'One person' : '$n people'}: ${describeFaces(seen)}.',
        '${n == 1 ? 'ایک شخص' : '$n لوگ'}: ${describeFaces(seen)}۔'));
  }

  @override
  Future<void> onDoubleTap() => enroll(null);

  Future<void> enroll(String? name) async {
    if (_enrolling) return;
    _enrolling = true;
    try {
      name ??= await host.ask(tr('What is this person\'s name?', 'اس شخص کا نام کیا ہے؟'));
      if (name == null || name.trim().isEmpty) {
        await say(tr('I did not catch a name. Nothing was saved.', 'نام سمجھ نہیں آیا۔ کچھ محفوظ نہیں ہوا۔'));
        return;
      }
      name = _titleCase(name.trim());
      await say(tr('Point the camera at $name\'s face from about one meter. Hold still.',
          'تقریباً ایک میٹر سے کیمرہ $name کے چہرے کی طرف کریں۔ ساکن رہیں۔'));
      final samples = <Float32List>[];
      int attempts = 0;
      while (samples.length < 5 && attempts < 25) {
        attempts++;
        await Future.delayed(const Duration(milliseconds: 350));
        final frame = await CameraService.instance.nextFrame();
        if (frame == null) continue;
        final faces = await detector.processImage(CameraService.instance.toInputImage(frame));
        if (faces.isEmpty) {
          if (attempts % 6 == 0) await say(tr('I do not see a face yet.', 'ابھی چہرہ نظر نہیں آیا۔'));
          continue;
        }
        faces.sort((a, b) =>
            (b.boundingBox.width * b.boundingBox.height).compareTo(a.boundingBox.width * a.boundingBox.height));
        final f = faces.first;
        if ((f.headEulerAngleY ?? 0).abs() > 30) continue; // wants a fairly frontal view
        final uw = frame.uprightWidth, uh = frame.uprightHeight;
        final box = NormRect(
                f.boundingBox.left / uw, f.boundingBox.top / uh, f.boundingBox.right / uw, f.boundingBox.bottom / uh)
            .clamp()
            .squareIn(uw, uh);
        if (box.width * uw < 80) {
          if (attempts % 6 == 0) await say(tr('Move a little closer to the face.', 'چہرے کے تھوڑا قریب آئیں۔'));
          continue;
        }
        final r = await VisionWorker.instance
            .run(frame, VisionRequest(faceRegions: [box], faceRolls: [f.headEulerAngleZ ?? 0]));
        samples.add(r.faceEmbeddings.first);
        cues.tick();
      }
      if (samples.length < 3) {
        await say(tr('I could not get a clear view of the face. Please try again in better light.',
            'چہرہ صاف نظر نہیں آیا۔ بہتر روشنی میں دوبارہ کوشش کریں۔'));
        return;
      }
      final existing = _gallery.where((g) => g.name.toLowerCase() == name!.toLowerCase()).toList();
      if (existing.isNotEmpty) {
        await store.addSamples(existing.first.id, samples);
        await say(tr('Updated $name with ${samples.length} more pictures.', '$name کی ${samples.length} مزید تصویریں شامل کر دیں۔'));
      } else {
        await store.addGalleryEntry(GalleryKind.person, name, samples);
        await say(tr('Saved $name.', '$name محفوظ ہو گئے۔'));
      }
      cues.confirm();
      await log('person', tr('Saved person $name', 'شخص محفوظ کیا: $name'), subject: name);
      _gallery = await store.gallery(GalleryKind.person);
    } finally {
      _enrolling = false;
    }
  }

  @override
  Future<bool> handle(Command c) async {
    switch (c.intent) {
      case VoiceIntent.whoIsHere:
        await onTap();
        return true;
      case VoiceIntent.savePerson:
        await enroll(c.arg);
        return true;
      case VoiceIntent.listSaved:
        final g = await store.gallery(GalleryKind.person);
        await say(g.isEmpty
            ? tr('No people saved yet.', 'ابھی کوئی شخص محفوظ نہیں۔')
            : tr('Saved people: ${joinSpoken(g.map((e) => e.name).toList())}.', 'محفوظ لوگ: ${joinSpoken(g.map((e) => e.name).toList())}۔'));
        return true;
      default:
        final raw = normalizeUtterance(c.raw);
        final who = forgetTarget(raw);
        if (who != null) {
          final match = matchName(who, _gallery.map((g) => g.name));
          if (match == null) {
            await say(tr('I do not have anyone called $who.', '$who نام کا کوئی شخص محفوظ نہیں۔'));
          } else if (await host.confirm(tr('Delete $match?', '$match کو ہٹا دوں؟'))) {
            await store.deleteGalleryEntry(_gallery.firstWhere((g) => g.name == match).id);
            _gallery = await store.gallery(GalleryKind.person);
            await say(tr('Deleted $match.', '$match کو ہٹا دیا۔'));
          }
          return true;
        }
        return false;
    }
  }

  List<SeenFace> get lastSeen => _seen;
}

/// 'forget sara' / 'delete keys' / 'سارہ کو بھول جاؤ' / 'چابی ہٹا دو' -> the name.
String? forgetTarget(String raw) {
  final en = RegExp(r'^(forget|delete|remove) (.+)$').firstMatch(raw);
  if (en != null) return en.group(2);
  final ur = RegExp(r'^(.+?) (کو )?(بھول جاؤ|بھول جائیں|ہٹا دو|ہٹا دیں|ڈیلیٹ کرو|ڈیلیٹ کریں|مٹا دو)$').firstMatch(raw);
  return ur?.group(1);
}

String _titleCase(String s) =>
    s.split(' ').where((w) => w.isNotEmpty).map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
