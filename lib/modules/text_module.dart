import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../core/camera/camera_service.dart';
import '../core/commands.dart';
import '../core/i18n.dart';
import '../core/speech/speaker.dart';
import '../core/vision/frame.dart';
import 'module.dart';

/// Framing advice for a set of text block boxes (normalized, upright).
/// Returns null when the text is well framed.
String? framingAdvice(List<NormRect> blocks) {
  if (blocks.isEmpty) return null;
  double l = 1, t = 1, r = 0, b = 0;
  for (final x in blocks) {
    if (x.left < l) l = x.left;
    if (x.top < t) t = x.top;
    if (x.right > r) r = x.right;
    if (x.bottom > b) b = x.bottom;
  }
  final cutLeft = l < 0.02, cutRight = r > 0.98, cutTop = t < 0.02, cutBottom = b > 0.98;
  if ((cutLeft && cutRight) || (cutTop && cutBottom)) {
    return tr('Text is cut off. Move the phone further away.', 'لکھائی کٹ رہی ہے۔ فون کو تھوڑا دور کریں۔');
  }
  if (cutLeft) {
    return tr('Text is cut off on the left. Move the phone a little to the left.',
        'لکھائی بائیں طرف سے کٹ رہی ہے۔ فون کو تھوڑا بائیں کریں۔');
  }
  if (cutRight) {
    return tr('Text is cut off on the right. Move the phone a little to the right.',
        'لکھائی دائیں طرف سے کٹ رہی ہے۔ فون کو تھوڑا دائیں کریں۔');
  }
  if (cutTop) {
    return tr('Text is cut off at the top. Move the phone up a little.', 'لکھائی اوپر سے کٹ رہی ہے۔ فون کو تھوڑا اوپر کریں۔');
  }
  if (cutBottom) {
    return tr('Text is cut off at the bottom. Move the phone down a little.',
        'لکھائی نیچے سے کٹ رہی ہے۔ فون کو تھوڑا نیچے کریں۔');
  }
  if ((r - l) * (b - t) < 0.04) return tr('The text is small. Move the phone closer.', 'لکھائی چھوٹی ہے۔ فون قریب کریں۔');
  return null;
}

/// Picks what to read from the two recognizers: Urdu when the Urdu
/// engine found real Urdu letters (it returns noise on English pages and
/// the Latin engine returns noise on Urdu pages), else the Latin blocks.
List<String> chooseParagraphs({required List<String> latinBlocks, required String urduText}) {
  int count(String s, bool Function(int) test) => s.runes.where(test).length;
  bool isArabic(int r) => r >= 0x0600 && r <= 0x06FF;
  bool isLatin(int r) => (r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A);
  final urduLetters = count(urduText, isArabic);
  final latinLetters = latinBlocks.fold<int>(0, (a, p) => a + count(p, isLatin));
  if (urduLetters >= 8 && urduLetters > latinLetters * 0.8) {
    return urduText
        .split(RegExp(r'\n\s*\n'))
        .map((p) => p.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((p) => count(p, isArabic) >= 2)
        .toList();
  }
  return latinBlocks.where((p) => p.trim().isNotEmpty).toList();
}

/// Orders recognized blocks into natural reading order (top-to-bottom,
/// then left-to-right for blocks on the same line band).
List<TextBlock> readingOrder(List<TextBlock> blocks) {
  final sorted = [...blocks];
  sorted.sort((a, b) {
    final ay = a.boundingBox.top, by = b.boundingBox.top;
    final band = (a.boundingBox.height + b.boundingBox.height) / 4;
    if ((ay - by).abs() < band) return a.boundingBox.left.compareTo(b.boundingBox.left);
    return ay.compareTo(by);
  });
  return sorted;
}

/// Reads printed text: short labels live, and full pages from a sharp
/// still photo.
class TextModule extends AssistModule {
  @override
  String get id => 'text';
  @override
  String get title => tr('Read text', 'متن پڑھیں');
  @override
  IconData get icon => Icons.chrome_reader_mode;
  @override
  Color get color => const Color(0xFF2E2A0F);
  @override
  String get hint => tr(
      'Hold the phone about 30 centimeters above the page. I will tell you when text is in view. Tap to read it all. Double tap to read the short text live.',
      'فون کو صفحے سے تقریباً 30 سینٹی میٹر اوپر رکھیں۔ لکھائی نظر آئے گی تو میں بتا دوں گا۔ پورا پڑھنے کے لیے تھپتھپائیں۔ چھوٹی لکھائی فوراً سننے کے لیے دو بار تھپتھپائیں۔');
  @override
  String get help => tr(
      'Text reader works offline for English and Urdu. Tap to take a sharp photo and read the whole page or label in reading order; tap again to stop. Urdu pages take a few seconds longer. '
          'While you aim, I give hints like move left or move closer when the text is cut off. Double tap to switch quick live reading on or off, which reads short English signs and labels as soon as they appear.',
      'متن موڈ انٹرنیٹ کے بغیر انگریزی اور اردو پڑھتا ہے۔ تصویر لے کر پورا صفحہ ترتیب سے سننے کے لیے تھپتھپائیں؛ روکنے کے لیے دوبارہ تھپتھپائیں۔ اردو صفحے میں چند سیکنڈ زیادہ لگتے ہیں۔ '
          'نشانہ لیتے وقت اگر لکھائی کٹ رہی ہو تو میں بتاتا ہوں کہ فون کس طرف کریں۔ انگریزی کے چھوٹے نشان اور لیبل فوراً سننے کے لیے دو بار تھپتھپائیں۔');
  @override
  String get tapLabel => _reading ? tr('Stop reading', 'پڑھنا بند کریں') : tr('Read page', 'صفحہ پڑھیں');
  @override
  String get doubleTapLabel =>
      quickRead ? tr('Stop quick reading', 'فوری پڑھائی بند کریں') : tr('Quick read short text', 'چھوٹی لکھائی فوراً پڑھیں');

  TextRecognizer? _recognizer;
  bool quickRead = false;
  bool _reading = false;
  bool _ocrBusy = false;
  DateTime _lastHint = DateTime.fromMillisecondsSinceEpoch(0);
  String _lastQuickText = '';
  int _framesWithText = 0;

  TextRecognizer get recognizer => _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);

  @override
  Future<void> onEnter() async {
    status = tr('Aim at text', 'لکھائی کی طرف کیمرہ کریں');
    _framesWithText = 0;
  }

  @override
  Future<void> onExit() async {
    _reading = false;
    await _recognizer?.close();
    _recognizer = null;
  }

  @override
  Future<void> onFrame(NV21Frame frame) async {
    if (_reading || _ocrBusy) return;
    _ocrBusy = true;
    try {
      final text = await recognizer.processImage(CameraService.instance.toInputImage(frame));
      if (!active || _reading) return;
      final uw = frame.uprightWidth.toDouble(), uh = frame.uprightHeight.toDouble();
      final boxes = text.blocks
          .map((b) => NormRect(
              b.boundingBox.left / uw, b.boundingBox.top / uh, b.boundingBox.right / uw, b.boundingBox.bottom / uh))
          .toList();
      final words = text.text.split(RegExp(r'\s+')).where((w) => w.length > 1).length;
      if (words == 0) {
        _framesWithText = 0;
        status = tr('No text in view', 'کوئی لکھائی نظر نہیں آ رہی');
        return;
      }
      _framesWithText++;
      status = tr('$words words in view', '$words الفاظ نظر آ رہے ہیں');
      if (quickRead) {
        final t = readingOrder(text.blocks).map((b) => b.text).join('. ');
        if (_similarity(t, _lastQuickText) < 0.6 && words <= 40) {
          _lastQuickText = t;
          await say(t, mode: SpeakMode.ifIdle);
        }
        return;
      }
      final now = DateTime.now();
      if (now.difference(_lastHint).inSeconds < 4) return;
      final advice = framingAdvice(boxes);
      if (_framesWithText == 2) {
        _lastHint = now;
        cues.tick();
        await say(advice ?? tr('Text in view. Tap to read.', 'لکھائی نظر آ رہی ہے۔ پڑھنے کے لیے تھپتھپائیں۔'), mode: SpeakMode.ifIdle);
      } else if (advice != null && _framesWithText % 6 == 0) {
        _lastHint = now;
        await say(advice, mode: SpeakMode.ifIdle);
      }
    } finally {
      _ocrBusy = false;
    }
  }

  double _similarity(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final wa = a.toLowerCase().split(RegExp(r'\W+')).toSet();
    final wb = b.toLowerCase().split(RegExp(r'\W+')).toSet();
    return wa.intersection(wb).length / wa.union(wb).length;
  }

  @override
  Future<void> onTap() async {
    if (_reading) {
      _reading = false;
      await speaker.stop();
      await say(tr('Stopped.', 'روک دیا۔'));
      return;
    }
    await readPage();
  }

  static const _ocr = MethodChannel('vision_assist/ocr');

  /// Offline Urdu OCR (Tesseract on the native side). Returns '' if it
  /// fails, so the Latin result can still be used.
  Future<String> _readUrdu(String path) async {
    try {
      return (await _ocr.invokeMethod<String>('urdu', {'path': path}))?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> readPage({bool? urdu}) async {
    _reading = true;
    status = tr('Reading…', 'پڑھ رہا ہوں…');
    cues.confirm();
    await say(tr('Hold still.', 'فون ساکن رکھیں۔'));
    final path = await CameraService.instance.takePicture(flashIfDark: true);
    if (path == null) {
      _reading = false;
      return say(tr('Could not take a photo.', 'تصویر نہیں لی جا سکی۔'));
    }
    try {
      // Run the Latin recognizer and, when Urdu may be on the page, the
      // Urdu one too; read whichever script is actually there.
      final tryUrdu = urdu ?? L10n.isUrdu;
      if (tryUrdu) await say(tr('Reading Urdu and English text, one moment.', 'اردو اور انگریزی لکھائی پڑھ رہا ہوں، ذرا انتظار کریں۔'));
      final results = await Future.wait([
        recognizer.processImage(InputImage.fromFilePath(path)),
        tryUrdu ? _readUrdu(path) : Future.value(''),
      ]);
      final latin = results[0] as RecognizedText;
      final urduText = results[1] as String;
      final paragraphs = chooseParagraphs(
        latinBlocks: readingOrder(latin.blocks).map((b) => b.lines.map((l) => l.text).join(' ')).toList(),
        urduText: urduText,
      );
      if (paragraphs.isEmpty) {
        await say(tr(
            'I could not find any text. Try holding the phone a little further away, and make sure the page is lit.',
            'مجھے کوئی لکھائی نہیں ملی۔ فون کو تھوڑا دور رکھیں اور یقینی بنائیں کہ صفحے پر روشنی ہو۔'));
        return;
      }
      final full = paragraphs.join('\n');
      status = full;
      await log('read', full.length > 300 ? '${full.substring(0, 300)}…' : full);
      for (final p in paragraphs) {
        if (!_reading || !active) break;
        await say(p, mode: SpeakMode.queue);
      }
      if (_reading && active) await say(tr('End of text.', 'لکھائی ختم۔'), mode: SpeakMode.queue);
    } catch (_) {
      await say(tr('Reading failed.', 'پڑھائی ناکام ہو گئی۔'));
    } finally {
      _reading = false;
      try {
        File(path).deleteSync();
      } catch (_) {}
    }
  }

  @override
  Future<void> onDoubleTap() async {
    quickRead = !quickRead;
    _lastQuickText = '';
    await say(quickRead
        ? tr('Quick reading on. Short text will be read as it appears.', 'فوری پڑھائی جاری۔ چھوٹی لکھائی نظر آتے ہی پڑھی جائے گی۔')
        : tr('Quick reading off.', 'فوری پڑھائی بند۔'));
  }

  @override
  Future<bool> handle(Command c) async {
    if (c.intent == VoiceIntent.readText) {
      final raw = normalizeUtterance(c.raw);
      final wantsUrdu = raw.contains('urdu') || raw.contains('اردو');
      await readPage(urdu: wantsUrdu ? true : null);
      return true;
    }
    if (c.intent == VoiceIntent.stop && _reading) {
      _reading = false;
      await speaker.stop();
      return true;
    }
    return false;
  }
}
