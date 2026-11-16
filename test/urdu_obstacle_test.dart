import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vision_assist/core/commands.dart';
import 'package:vision_assist/core/i18n.dart';
import 'package:vision_assist/core/speech/listener.dart';
import 'package:vision_assist/core/speech/speaker.dart';
import 'package:vision_assist/core/vision/detection.dart';
import 'package:vision_assist/core/vision/frame.dart';
import 'package:vision_assist/core/vision/geometry.dart';
import 'package:vision_assist/modules/calls/contacts_service.dart';
import 'package:vision_assist/modules/currency_module.dart';
import 'package:vision_assist/modules/obstacle_module.dart';
import 'package:vision_assist/modules/text_module.dart';
import 'package:vision_assist/shell/app_controller.dart';

void main() {
  tearDown(() => L10n.lang = AppLang.en);

  group('Urdu command parser', () {
    final cases = <String, (VoiceIntent, String?)>{
      'احمد کو کال کرو': (VoiceIntent.call, 'احمد'),
      'امی کو فون کریں': (VoiceIntent.call, 'امی'),
      'یہ پڑھو': (VoiceIntent.readText, null),
      'کیا لکھا ہے': (VoiceIntent.readText, null),
      'یہ کتنے پیسے ہیں': (VoiceIntent.currency, null),
      'سامنے کیا ہے': (VoiceIntent.whatsAhead, null),
      'یہ کیا ہے': (VoiceIntent.whatsAhead, null),
      'منظر بیان کرو': (VoiceIntent.describeScene, null),
      'یہ کس رنگ کا ہے': (VoiceIntent.color, null),
      'میری چابی ڈھونڈو': (VoiceIntent.findObject, 'چابی'),
      'میرا بٹوہ کہاں ہے': (VoiceIntent.findObject, 'بٹوہ'),
      'میں نے چابی کہاں رکھی': (VoiceIntent.whereLast, 'چابی'),
      'یہ میری عینک ہے': (VoiceIntent.saveObject, 'عینک'),
      'یہ سارہ ہے': (VoiceIntent.savePerson, 'سارہ'),
      'یہاں کون ہے': (VoiceIntent.whoIsHere, null),
      'میں کہاں ہوں': (VoiceIntent.whereAmI, null),
      'مجھے کچن لے چلو': (VoiceIntent.navigateTo, 'کچن'),
      'کچن تک راستہ ریکارڈ کرو': (VoiceIntent.recordRoute, 'کچن'),
      'بچاؤ': (VoiceIntent.emergency, null),
      'مجھے مدد چاہیے': (VoiceIntent.emergency, null),
      'مدد': (VoiceIntent.help, null),
      'کتنے بجے ہیں': (VoiceIntent.time, null),
      'آج کون سا دن ہے': (VoiceIntent.date, null),
      'دوبارہ بولو': (VoiceIntent.repeat, null),
      'ہاں': (VoiceIntent.yes, null),
      'جی نہیں': (VoiceIntent.no, null),
      'رکو': (VoiceIntent.stop, null),
      'اردو میں بولو': (VoiceIntent.switchLanguage, 'ur'),
      'speak english': (VoiceIntent.switchLanguage, 'en'),
      'urdu': (VoiceIntent.switchLanguage, 'ur'),
      // Roman Urdu.
      'ahmed ko call karo': (VoiceIntent.call, 'ahmed'),
      'kitne paise hain': (VoiceIntent.currency, null),
      'meri chabi dhoondo': (VoiceIntent.findObject, 'chabi'),
      'main kahan hoon': (VoiceIntent.whereAmI, null),
    };
    cases.forEach((utterance, expected) {
      test(utterance, () {
        final c = parseCommand(utterance);
        expect(c.intent, expected.$1, reason: 'intent for "$utterance"');
        if (expected.$2 != null) expect(c.arg, expected.$2);
      });
    });

    test('Arabic yeh and kaf spellings are normalized', () {
      // كتنے with Arabic kaf, پيسے with Arabic yeh.
      expect(parseCommand('كتنے پيسے ہيں').intent, VoiceIntent.currency);
    });

    test('Urdu yes and no', () {
      expect(isAffirmative('جی ہاں'), isTrue);
      expect(isAffirmative('ٹھیک ہے'), isTrue);
      expect(isAffirmative('نہیں'), isFalse);
      expect(isAffirmative('جی نہیں'), isFalse);
    });
  });

  group('cross-script names', () {
    test('Urdu spoken name finds a Latin saved name', () {
      expect(matchName('احمد', ['Ahmed', 'Sara']), 'Ahmed');
      expect(matchName('سارہ', ['Ahmed', 'Sara']), 'Sara');
      expect(matchName('علی', ['Ali Khan', 'Sara']), 'Ali Khan');
    });

    test('contacts: Urdu query matches Latin contact', () {
      final svc = ContactsService.instance;
      svc.setContactsForTesting([
        Contact(displayName: 'Muhammad Bilal', phones: [Phone('03001234567')]),
        Contact(displayName: 'Ayesha', phones: [Phone('03007654321')]),
        Contact(displayName: 'Ammi', phones: [Phone('03111111111')]),
      ]);
      expect(svc.findBestMatch('محمد بلال')?.displayName, 'Muhammad Bilal');
      expect(svc.findBestMatch('بلال')?.displayName, 'Muhammad Bilal');
      expect(svc.findBestMatch('عائشہ')?.displayName, 'Ayesha');
    });

    test('transliteration basics', () {
      expect(urduToLatin('علی'), 'ali');
      expect(consonantSkeleton('muhammad'), consonantSkeleton(urduToLatin('محمد')));
    });
  });

  group('Urdu phrases', () {
    test('directions, distances and counts', () {
      L10n.lang = AppLang.ur;
      expect(directionPhrase(0.1), 'آپ کے بالکل بائیں');
      expect(directionPhrase(0.5), 'سامنے');
      expect(distancePhrase(3.2), 'تقریباً 3 میٹر دور');
      expect(countedName('person', 2), '2 لوگ');
      expect(countedName('chair', 1), 'کرسی');
      expect(joinSpoken(['a', 'b', 'c']), 'a، b اور c');
      expect(rupees(500), '500 روپے');
    });

    test('time and date', () {
      L10n.lang = AppLang.ur;
      expect(spokenTime(DateTime(2026, 11, 16, 15, 5)), 'ابھی دوپہر کے 3 بج کر 5 منٹ ہوئے ہیں۔');
      expect(spokenDate(DateTime(2026, 11, 16)), 'آج پیر، 16 نومبر 2026 ہے۔');
      L10n.lang = AppLang.en;
      expect(spokenTime(DateTime(2026, 11, 16, 15, 5)), 'It is 3:05 PM.');
    });

    test('each utterance picks its voice from its script', () {
      L10n.lang = AppLang.ur;
      expect(Speaker.voiceFor('کرسی سامنے'), 'ur-PK');
      expect(Speaker.voiceFor('Take two tablets daily'), 'en-US');
      expect(Speaker.voiceFor('500'), 'ur-PK');
      L10n.lang = AppLang.en;
      expect(Speaker.voiceFor('لائف لینز میں خوش آمدید'), 'ur-PK');
      expect(Speaker.voiceFor('Welcome'), 'en-US');
    });

    test('Latin share decides the voice', () {
      expect(latinShare('The quick brown fox'), 1.0);
      expect(latinShare('یہ اردو ہے'), 0.0);
    });
  });

  group('obstacle distance geometry', () {
    const pose = CameraPose(pitchDeg: 15, heightM: 1.25, vfovDeg: 63, aspect: 0.75);

    test('a chair one meter ahead with its legs cut off is close, not far', () {
      // Only the backrest is visible; the bottom of the box is at the
      // bottom edge of the frame. The old height-only estimate said ~4 m.
      const box = NormRect(0.3, 0.78, 0.7, 1.0);
      final old = 0.9 / (box.height * 2 * pose.tanHalfV);
      final d = estimateDistance('chair', box, pose: pose)!;
      expect(old, greaterThan(3));
      expect(d, lessThan(1.3));
    });

    test('ground contact gives the distance of a fully visible object', () {
      // Bottom of the box 0.75 down the frame: depression 15 + atan(0.25*2*tan(31.5)) = ~32 deg.
      const box = NormRect(0.4, 0.45, 0.6, 0.75);
      final d = estimateDistance('chair', box, pose: pose)!;
      expect(d, inInclusiveRange(1.5, 2.6));
    });

    test('without a pose the old pinhole estimate is kept', () {
      const d = Detection(0, 'person', 0.9, NormRect(0.4, 0.2, 0.6, 0.6));
      expect(estimateDistanceMeters(d), inInclusiveRange(2.5, 4.0));
    });

    test('walking corridor depends on distance', () {
      // Same image position near the edge: off the path when far away
      // (it is a meter to the side), in it when close (the whole view is
      // only about a meter wide there).
      const box = NormRect(0.85, 0.4, 0.98, 0.8);
      expect(inWalkingPath(box, 3.0, pose), isFalse);
      expect(inWalkingPath(box, 0.8, pose), isTrue);
    });

    test('a close chair in the path is urgent with a pose', () {
      final hazards = rankHazards([const Detection(56, 'chair', 0.7, NormRect(0.3, 0.72, 0.7, 1.0))], pose: pose);
      expect(hazards, isNotEmpty);
      expect(hazards.first.inPath, isTrue);
      expect(hazards.first.urgency, greaterThan(0.75));
    });
  });

  group('hazard tracker', () {
    const pose = CameraPose(pitchDeg: 15);
    const far = Detection(56, 'chair', 0.6, NormRect(0.4, 0.45, 0.6, 0.75));

    test('a single-frame detection is not reported', () {
      final t = HazardTracker();
      final now = DateTime(2026);
      expect(t.update([far], now, pose: pose), isEmpty);
      expect(t.update([far], now.add(const Duration(milliseconds: 200)), pose: pose), isNotEmpty);
    });

    test('a very close object is reported at once', () {
      final t = HazardTracker();
      const close = Detection(0, 'person', 0.8, NormRect(0.3, 0.0, 0.7, 1.0));
      expect(t.update([close], DateTime(2026), pose: pose), isNotEmpty);
    });

    test('an object coming closer gets an approach speed', () {
      final t = HazardTracker();
      var now = DateTime(2026);
      List<Hazard> last = const [];
      for (final bottom in [0.62, 0.66, 0.70, 0.74, 0.78, 0.82]) {
        last = t.update([Detection(0, 'person', 0.8, NormRect(0.4, 0.2, 0.6, bottom))], now, pose: pose);
        now = now.add(const Duration(milliseconds: 250));
      }
      expect(last.first.approachSpeed, greaterThan(0.3));
    });

    test('tracks are dropped when the object leaves', () {
      final t = HazardTracker();
      var now = DateTime(2026);
      t.update([far], now, pose: pose);
      t.update([far], now = now.add(const Duration(milliseconds: 200)), pose: pose);
      for (int i = 0; i < 4; i++) {
        expect(t.update(const [], now = now.add(const Duration(milliseconds: 200)), pose: pose), isEmpty);
      }
    });
  });

  group('reading Urdu or English', () {
    test('Urdu OCR wins on an Urdu page', () {
      final p = chooseParagraphs(latinBlocks: ['l1 ,', 'ii'], urduText: 'یہ ایک اردو جملہ ہے\n\nدوسرا پیراگراف');
      expect(p, hasLength(2));
      expect(p.first, startsWith('یہ'));
    });

    test('Latin OCR wins on an English page', () {
      final p = chooseParagraphs(latinBlocks: ['Take two tablets daily', 'after meals'], urduText: 'ے ی');
      expect(p, ['Take two tablets daily', 'after meals']);
    });
  });
}
