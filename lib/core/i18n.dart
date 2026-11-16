/// App language support: English and Urdu.
///
/// Every spoken or displayed string is written at its call site as a pair,
/// `tr('English', 'اردو')`, so the two languages stay side by side in the
/// code and nothing can go missing from one of them. The active language
/// lives in [L10n.lang] and is persisted by Settings.
library;

enum AppLang { en, ur }

class L10n {
  L10n._();

  static AppLang lang = AppLang.en;

  static bool get isUrdu => lang == AppLang.ur;

  /// BCP-47 tag for the text-to-speech engine.
  static String get ttsLocale => isUrdu ? 'ur-PK' : 'en-US';

  /// Locale id for the Android speech recognizer.
  static String get sttLocale => isUrdu ? 'ur_PK' : 'en_US';

  static String code(AppLang l) => l == AppLang.ur ? 'ur' : 'en';
  static AppLang parse(String? s) => s == 'ur' ? AppLang.ur : AppLang.en;
}

/// Picks the string for the active language.
String tr(String en, String ur) => L10n.isUrdu ? ur : en;

/// Matches any Arabic-script letter (Urdu uses the Arabic block plus a few
/// extended letters).
final RegExp arabicScript = RegExp(r'[؀-ۿݐ-ݿﭐ-﷿ﹰ-﻿]');

bool hasUrduScript(String s) => arabicScript.hasMatch(s);

/// Fraction of letters in [s] that are Latin (a-z), 0..1. Used to speak
/// English text (for example OCR results) with an English voice while the
/// app is in Urdu.
double latinShare(String s) {
  int latin = 0, letters = 0;
  for (final r in s.runes) {
    final isLatin = (r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A);
    final isArabic = (r >= 0x0600 && r <= 0x06FF) || (r >= 0x0750 && r <= 0x077F);
    if (isLatin) latin++;
    if (isLatin || isArabic) letters++;
  }
  return letters == 0 ? 0 : latin / letters;
}

/// Normalizes Urdu text so that the many Unicode spellings produced by
/// different keyboards and recognizers compare equal: Arabic yeh/kaf/heh
/// become their Urdu forms, diacritics are removed and Urdu/Arabic-Indic
/// digits become ASCII digits.
String normalizeUrdu(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    // Diacritics (zabar, zer, pesh, tanween, shadda, sukun, khari zabar...).
    if ((r >= 0x064B && r <= 0x065F) || r == 0x0670 || r == 0x0640) continue;
    // Digits.
    if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + r - 0x06F0);
      continue;
    }
    if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + r - 0x0660);
      continue;
    }
    switch (r) {
      case 0x064A: // ي Arabic yeh
      case 0x0649: // ى alef maksura
        b.writeCharCode(0x06CC); // ی
        break;
      case 0x0643: // ك Arabic kaf
        b.writeCharCode(0x06A9); // ک
        break;
      case 0x0647: // ه Arabic heh
        b.writeCharCode(0x06C1); // ہ
        break;
      case 0x06C0: // ۀ
        b.writeCharCode(0x06C1);
        break;
      case 0x0623: // أ
      case 0x0625: // إ
        b.writeCharCode(0x0627); // ا
        break;
      case 0x06D4: // ۔ full stop
      case 0x060C: // ، comma
      case 0x061F: // ؟ question mark
      case 0x061B: // ؛
        b.write(' ');
        break;
      default:
        b.writeCharCode(r);
    }
  }
  return b.toString();
}

const Map<String, String> _urduToLatin = {
  'آ': 'aa',
  'ا': 'a',
  'ب': 'b',
  'پ': 'p',
  'ت': 't',
  'ٹ': 't',
  'ث': 's',
  'ج': 'j',
  'چ': 'ch',
  'ح': 'h',
  'خ': 'kh',
  'د': 'd',
  'ڈ': 'd',
  'ذ': 'z',
  'ر': 'r',
  'ڑ': 'r',
  'ز': 'z',
  'ژ': 'zh',
  'س': 's',
  'ش': 'sh',
  'ص': 's',
  'ض': 'z',
  'ط': 't',
  'ظ': 'z',
  'ع': 'a',
  'غ': 'gh',
  'ف': 'f',
  'ق': 'q',
  'ک': 'k',
  'گ': 'g',
  'ل': 'l',
  'م': 'm',
  'ن': 'n',
  'ں': 'n',
  'و': 'o',
  'ہ': 'h',
  'ھ': 'h',
  'ء': '',
  'ئ': 'i',
  'ی': 'i',
  'ے': 'e',
  'ۓ': 'e',
};

/// Rough Urdu-to-Roman transliteration, good enough to match a name spoken
/// in Urdu ("احمد") against a contact saved in Latin letters ("Ahmed").
String urduToLatin(String s) {
  final t = normalizeUrdu(s);
  final b = StringBuffer();
  final chars = t.split('');
  for (int i = 0; i < chars.length; i++) {
    final c = chars[i];
    final wordEnd = i == chars.length - 1 || chars[i + 1] == ' ';
    final wordStart = i == 0 || chars[i - 1] == ' ';
    if (c == 'ہ' && wordEnd && !wordStart) {
      b.write('a'); // سارہ -> sara
    } else if (c == 'ی' && wordStart) {
      b.write('y');
    } else if (c == 'و' && wordStart) {
      b.write('w');
    } else {
      b.write(_urduToLatin[c] ?? c);
    }
  }
  return b.toString();
}

/// Consonant skeleton of a Latin string: vowels (after the first letter)
/// dropped and repeats collapsed, so "muhammad" and "mhmd" compare equal.
String consonantSkeleton(String s) {
  final t = s.toLowerCase().replaceAll(RegExp(r'[^a-z ]'), '');
  final b = StringBuffer();
  String prev = '';
  for (int i = 0; i < t.length; i++) {
    final c = t[i];
    final first = i == 0 || t[i - 1] == ' ';
    if (!first && 'aeiouy'.contains(c)) continue;
    if (c == prev) continue;
    b.write(c);
    prev = c;
  }
  return b.toString();
}

/// Urdu digits for display, e.g. "500" -> "۵۰۰". Speech always uses
/// ASCII digits, which every Urdu voice reads correctly.
String urduDigits(String s) {
  const d = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  return s.replaceAllMapped(RegExp(r'[0-9]'), (m) => d[int.parse(m[0]!)]);
}
