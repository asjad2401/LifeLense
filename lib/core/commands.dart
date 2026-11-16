/// Spoken command understanding. Pure Dart so it can be unit tested and
/// works entirely offline: the speech recognizer gives us text, and this
/// maps it to an intent with an optional argument.
///
/// English, Urdu script and Roman Urdu are all understood, whatever the
/// app language, because bilingual users mix them freely.
library;

import 'i18n.dart';

enum VoiceIntent {
  switchLanguage,
  describeScene,
  whatsAhead,
  readText,
  currency,
  color,
  lightLevel,
  clothing,
  matchClothes,
  whoIsHere,
  savePerson,
  findObject,
  saveObject,
  listSaved,
  whereAmI,
  saveLandmark,
  navigateTo,
  recordRoute,
  stopNavigation,
  call,
  emergency,
  medicalInfo,
  activityToday,
  whereLast,
  clearLog,
  time,
  date,
  help,
  repeat,
  stop,
  faster,
  slower,
  brief,
  verbose,
  obstacles,
  openMode,
  cancel,
  yes,
  no,
  unknown,
}

class Command {
  final VoiceIntent intent;
  final String? arg;
  final String raw;
  const Command(this.intent, this.raw, [this.arg]);

  @override
  String toString() => 'Command($intent, ${arg ?? ''})';
}

/// Mode identifiers used by [VoiceIntent.openMode].
const Map<String, List<String>> modeAliases = {
  'explore': ['explore', 'object', 'objects mode', 'scene', 'surroundings'],
  'obstacles': ['obstacle', 'walking', 'walk mode'],
  'text': ['text', 'reader', 'reading'],
  'currency': ['currency', 'money', 'cash', 'notes'],
  'color': ['color', 'colour', 'clothing', 'clothes'],
  'people': ['people', 'faces', 'face', 'person'],
  'objects': ['my objects', 'find mode', 'saved objects', 'object finder'],
  'places': ['places', 'navigation', 'landmark', 'indoor'],
  'calls': ['calls', 'phone', 'dialer', 'calling'],
  'emergency': ['emergency', 'sos', 'medical'],
  'activity': ['activity', 'log', 'history', 'diary'],
};

/// Urdu (script) names for the modes.
const Map<String, List<String>> modeAliasesUrdu = {
  'explore': ['ایکسپلور', 'دیکھو موڈ', 'چیزیں دیکھو', 'منظر موڈ'],
  'obstacles': ['رکاوٹ موڈ', 'چلنے کا موڈ', 'رکاوٹ'],
  'text': ['پڑھائی', 'متن موڈ', 'پڑھنے کا موڈ'],
  'currency': ['کرنسی', 'پیسوں کا موڈ'],
  'color': ['رنگ موڈ', 'کپڑوں کا موڈ'],
  'people': ['لوگ', 'چہرے', 'لوگوں کا موڈ'],
  'objects': ['میری چیزیں', 'چیزیں ڈھونڈو موڈ'],
  'places': ['جگہیں', 'مقامات', 'نیویگیشن'],
  'calls': ['کالز', 'فون موڈ', 'کال موڈ'],
  'emergency': ['ایمرجنسی موڈ', 'ہنگامی'],
  'activity': ['سرگرمی', 'ریکارڈ', 'ڈائری'],
};

String normalizeUtterance(String s) {
  var t = normalizeUrdu(s).toLowerCase().trim().replaceAll(RegExp(r"['’]"), '');
  t = t.replaceAll(RegExp(r'[^a-z0-9 \u0600-\u06FF]'), ' ');
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  const fillers = [
    'please',
    'can you',
    'could you',
    'would you',
    'hey',
    'ok',
    'okay',
    'assistant',
    'i want to',
    'i want you to',
    'i would like to',
    'tell me',
    'kindly',
    'now',
  ];
  for (final f in fillers) {
    t = t.replaceAll(RegExp('(^| )$f( |\$)'), ' ');
  }
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _has(String t, List<String> words) => words.any((w) => RegExp('(^| )$w( |\$)').hasMatch(t));

String? _after(String t, List<String> prefixes) {
  for (final p in prefixes) {
    final m = RegExp('(^| )$p (.+)\$').firstMatch(t);
    if (m != null) {
      var rest = m.group(2)!.trim();
      rest = rest.replaceFirst(RegExp(r'^(my|the|a|an|to|for) '), '');
      rest = rest.replaceFirst(RegExp(r'^(my|the|a|an) '), '');
      if (rest.isNotEmpty) return rest;
    }
  }
  return null;
}

Command parseCommand(String utterance) {
  final raw = utterance;
  final t = normalizeUtterance(utterance);
  if (t.isEmpty) return Command(VoiceIntent.unknown, raw);

  if (hasUrduScript(t)) {
    final u = _parseUrdu(t, raw);
    if (u.intent != VoiceIntent.unknown) return u;
  }
  final roman = _parseRomanUrdu(t, raw);
  if (roman != null) return roman;

  // Language switch.
  if (RegExp(r'^(speak |switch to |change language to |in )?(urdu)( please| language| mode)?$').hasMatch(t) ||
      _has(t, ['speak urdu', 'switch to urdu', 'urdu language'])) {
    return Command(VoiceIntent.switchLanguage, raw, 'ur');
  }
  if (RegExp(r'^(speak |switch to |change language to |in )?(english)( please| language| mode)?$').hasMatch(t) ||
      _has(t, ['speak english', 'switch to english', 'english language'])) {
    return Command(VoiceIntent.switchLanguage, raw, 'en');
  }

  // Short confirmations first.
  if (RegExp(r'^(yes|yeah|yep|sure|correct|right|confirm|do it|go ahead)$').hasMatch(t)) {
    return Command(VoiceIntent.yes, raw);
  }
  if (RegExp(r'^(no|nope|dont|cancel|never mind|nevermind)$').hasMatch(t)) {
    return Command(VoiceIntent.no, raw);
  }

  // Emergency has the highest priority.
  if (_has(t, ['emergency', 'sos', 'help me', 'i need help', 'i am in danger', 'call for help'])) {
    if (_has(t, ['info', 'information', 'medical', 'details'])) {
      return Command(VoiceIntent.medicalInfo, raw);
    }
    return Command(VoiceIntent.emergency, raw);
  }
  if (_has(t, ['medical info', 'medical information', 'my medical', 'blood group', 'allergies'])) {
    return Command(VoiceIntent.medicalInfo, raw);
  }

  // Calls: "call ahmed", "dial mom", "phone sara".
  final callee = _after(t, ['call', 'dial', 'phone', 'ring']);
  if (callee != null && !_has(t, ['log', 'history'])) {
    return Command(VoiceIntent.call, raw, callee);
  }

  // Navigation and places.
  if (_has(t, ['stop navigation', 'stop guiding', 'cancel navigation', 'stop route', 'stop recording'])) {
    return Command(VoiceIntent.stopNavigation, raw);
  }
  if (_has(t, ['where am i', 'which room', 'what room', 'what place', 'my location'])) {
    return Command(VoiceIntent.whereAmI, raw);
  }
  final landmark = _after(t, [
    'save this place as',
    'save place as',
    'mark this place as',
    'save landmark',
    'this place is',
    'remember this place as',
    'save this location as'
  ]);
  if (landmark != null) return Command(VoiceIntent.saveLandmark, raw, landmark);
  if (_has(t, ['save this place', 'save place', 'save landmark', 'mark this place', 'remember this place'])) {
    return Command(VoiceIntent.saveLandmark, raw);
  }
  final recordTo =
      _after(t, ['record route to', 'record a route to', 'record path to', 'record the way to', 'record route']);
  if (recordTo != null) return Command(VoiceIntent.recordRoute, raw, recordTo);
  if (_has(t, ['record route', 'record path', 'record a route', 'record the way'])) {
    return Command(VoiceIntent.recordRoute, raw);
  }
  final dest =
      _after(t, ['take me to', 'guide me to', 'navigate to', 'how do i get to', 'go to', 'directions to', 'way to']);
  if (dest != null) return Command(VoiceIntent.navigateTo, raw, dest);

  // Saved objects.
  final whereLast =
      _after(t, ['where did i leave', 'where did i put', 'where did i last see', 'when did i last see', 'last seen']);
  if (whereLast != null) return Command(VoiceIntent.whereLast, raw, whereLast);
  final saveObj = _after(t, [
    'save this object as',
    'save this as',
    'remember this as',
    'save object as',
    'this is my',
    'remember my',
    'save my'
  ]);
  if (saveObj != null && !_has(t, ['person', 'face', 'place', 'landmark'])) {
    return Command(VoiceIntent.saveObject, raw, saveObj);
  }
  if (_has(t, ['save this object', 'save object', 'remember this object', 'add object'])) {
    return Command(VoiceIntent.saveObject, raw);
  }
  final findObj = _after(t, [
    'find my',
    'find the',
    'find',
    'look for',
    'search for',
    'where is my',
    'where are my',
    'where is the',
    'locate'
  ]);
  if (findObj != null) return Command(VoiceIntent.findObject, raw, findObj);

  // People.
  final personName = _after(t, [
    'save this person as',
    'save person as',
    'this person is',
    'remember this person as',
    'save face as',
    'this is'
  ]);
  if (personName != null && _has(t, ['person', 'face', 'this is'])) {
    return Command(VoiceIntent.savePerson, raw, personName);
  }
  if (_has(
      t, ['save person', 'save this person', 'remember this person', 'save face', 'add person', 'remember face'])) {
    return Command(VoiceIntent.savePerson, raw);
  }
  if (_has(t, [
    'who is here',
    'who is this',
    'who is in front',
    'who is around',
    'whos here',
    'whos this',
    'recognize',
    'any people',
    'anyone here',
    'who is that'
  ])) {
    return Command(VoiceIntent.whoIsHere, raw);
  }
  if (_has(t,
      ['list saved', 'what have i saved', 'saved items', 'list objects', 'list people', 'list places', 'my saved'])) {
    return Command(VoiceIntent.listSaved, raw);
  }

  // Reading, money, colors.
  if (_has(t, ['read', 'text', 'what does it say', 'what does this say', 'document', 'letter', 'label'])) {
    return Command(VoiceIntent.readText, raw);
  }
  if (_has(t, ['money', 'currency', 'rupees', 'rupee', 'note', 'notes', 'cash', 'how much'])) {
    return Command(VoiceIntent.currency, raw);
  }
  if (_has(
      t, ['does this match', 'do these match', 'match', 'go together', 'goes with', 'compare clothes', 'compare'])) {
    return Command(VoiceIntent.matchClothes, raw);
  }
  if (_has(t, ['clothes', 'clothing', 'shirt', 'outfit', 'dress', 'trousers', 'pants', 'jacket', 'wearing'])) {
    return Command(VoiceIntent.clothing, raw);
  }
  if (_has(t, ['light', 'lights', 'how bright', 'is it dark', 'brightness'])) {
    return Command(VoiceIntent.lightLevel, raw);
  }
  if (_has(t, ['color', 'colour', 'what color', 'which color'])) {
    return Command(VoiceIntent.color, raw);
  }

  // Seeing.
  if (_has(
      t, ['describe', 'scene', 'what do you see', 'where is this', 'surroundings', 'look around', 'what is around'])) {
    return Command(VoiceIntent.describeScene, raw);
  }
  if (_has(t, ['obstacle', 'obstacles', 'walking mode', 'walk mode', 'guide my walk', 'is the path clear', 'path'])) {
    return Command(VoiceIntent.obstacles, raw);
  }
  if (_has(t, [
    'what is in front',
    'whats in front',
    'in front of me',
    'what is this',
    'whats this',
    'identify',
    'objects',
    'what is ahead',
    'whats ahead'
  ])) {
    return Command(VoiceIntent.whatsAhead, raw);
  }

  // Logs.
  if (_has(t, ['clear log', 'clear history', 'delete history', 'delete log', 'clear activity'])) {
    return Command(VoiceIntent.clearLog, raw);
  }
  if (_has(t, ['what did i do', 'activity', 'history', 'log', 'todays summary', 'summary', 'recent'])) {
    return Command(VoiceIntent.activityToday, raw);
  }

  // Utility.
  if (_has(t, ['time', 'what time', 'clock'])) return Command(VoiceIntent.time, raw);
  if (_has(t, ['date', 'what day', 'todays date', 'which day'])) return Command(VoiceIntent.date, raw);
  if (_has(t, ['repeat', 'say again', 'say that again', 'what did you say', 'pardon'])) {
    return Command(VoiceIntent.repeat, raw);
  }
  if (_has(t, ['faster', 'speak faster', 'speed up'])) return Command(VoiceIntent.faster, raw);
  if (_has(t, ['slower', 'speak slower', 'slow down'])) return Command(VoiceIntent.slower, raw);
  if (_has(t, ['brief', 'less talk', 'shorter', 'quiet mode', 'less detail'])) return Command(VoiceIntent.brief, raw);
  if (_has(t, ['verbose', 'more detail', 'more talk', 'detailed'])) return Command(VoiceIntent.verbose, raw);
  if (_has(t, ['help', 'what can you do', 'commands', 'how do i', 'instructions', 'tutorial'])) {
    return Command(VoiceIntent.help, raw);
  }
  if (_has(t, ['stop', 'quiet', 'silence', 'shut up', 'pause'])) return Command(VoiceIntent.stop, raw);
  if (_has(t, ['cancel', 'never mind', 'nevermind'])) return Command(VoiceIntent.cancel, raw);

  // "open text mode", "go to currency", or just a mode name.
  for (final e in modeAliases.entries) {
    if (_has(t, e.value)) return Command(VoiceIntent.openMode, raw, e.key);
  }
  return Command(VoiceIntent.unknown, raw);
}

/// Strips Urdu possessives and particles around a spoken name:
/// "میری چابی" -> "چابی".
String _stripUrduName(String s) {
  var t = s.trim();
  t = t.replaceFirst(RegExp(r'^(میری|میرا|میرے|اپنی|اپنا|اپنے|یہ|وہ) '), '');
  t = t.replaceFirst(RegExp(r' (کو|کی|کا|کے|تک|میں|پر|سے)$'), '');
  return t.trim();
}

bool _hasU(String t, List<String> words) => words.any((w) => RegExp('(^| )$w( |\$)').hasMatch(t));

const _urduQuestion = ['کیا', 'کون', 'کتنا', 'کتنی', 'کتنے', 'کہاں', 'کیسا', 'کیسی', 'کیسے', 'کس'];

bool _isQuestion(String s) => s.split(' ').any(_urduQuestion.contains);

Command _parseUrdu(String t, String raw) {
  Command c(VoiceIntent i, [String? arg]) => Command(i, raw, arg == null ? null : _stripUrduName(arg));

  if (RegExp(r'^(ہاں|ہاں جی|جی|جی ہاں|ٹھیک ہے|ٹھیک|بالکل|درست|کر دو|کرو|جی بالکل)$').hasMatch(t)) {
    return c(VoiceIntent.yes);
  }
  if (RegExp(r'^(نہیں|نہیں جی|جی نہیں|نا|نہ|منسوخ|رہنے دو|چھوڑو|مت کرو)$').hasMatch(t)) {
    return c(VoiceIntent.no);
  }
  if (_hasU(t, ['اردو', 'اردو میں بولو', 'اردو میں'])) return Command(VoiceIntent.switchLanguage, raw, 'ur');
  if (_hasU(t, ['انگریزی', 'انگلش', 'انگریزی میں بولو'])) return Command(VoiceIntent.switchLanguage, raw, 'en');

  // Emergency first.
  if (_hasU(t, ['ایمرجنسی', 'بچاؤ', 'بچاو', 'مجھے مدد چاہیے', 'مدد کرو', 'مدد کریں', 'خطرہ', 'ہنگامی', 'ایس او ایس'])) {
    if (_hasU(t, ['معلومات', 'طبی', 'میڈیکل'])) return c(VoiceIntent.medicalInfo);
    if (!_hasU(t, ['موڈ'])) return c(VoiceIntent.emergency);
  }
  if (_hasU(t, ['طبی معلومات', 'میڈیکل', 'بلڈ گروپ', 'خون کا گروپ', 'الرجی'])) return c(VoiceIntent.medicalInfo);

  // Calls: "احمد کو کال کرو", "کال کرو احمد".
  var m = RegExp(r'^(.+?) کو (کال|فون) ?(کرو|کریں|کر دو|کر دیں|ملاؤ|ملائیں|کیجیے|لگاؤ|لگائیں)?$').firstMatch(t);
  if (m != null) return c(VoiceIntent.call, m.group(1));
  m = RegExp(r'^(کال|فون) (کرو|کریں|ملاؤ|ملائیں|لگاؤ) (.+)$').firstMatch(t);
  if (m != null) return c(VoiceIntent.call, m.group(3));

  // Navigation and places.
  if (_hasU(t, ['نیویگیشن بند', 'رہنمائی بند', 'راستہ بند', 'ریکارڈنگ بند', 'رہنمائی روکو'])) {
    return c(VoiceIntent.stopNavigation);
  }
  if (_hasU(t, ['میں کہاں ہوں', 'کون سا کمرہ', 'یہ کون سی جگہ', 'میری جگہ', 'میں کدھر ہوں'])) return c(VoiceIntent.whereAmI);
  m = RegExp(r'^(?:اس جگہ کو|یہ جگہ) (.+?) (?:کے نام سے )?(?:محفوظ|سیو|یاد) ?(?:کرو|کریں|رکھو|رکھیں)$').firstMatch(t);
  if (m != null) return c(VoiceIntent.saveLandmark, m.group(1));
  m = RegExp(r'^یہ جگہ (.+?) ہے$').firstMatch(t);
  if (m != null && !_isQuestion(m.group(1)!)) return c(VoiceIntent.saveLandmark, m.group(1));
  if (_hasU(t, ['جگہ محفوظ', 'جگہ سیو', 'یہ جگہ یاد', 'جگہ یاد رکھو', 'نشان محفوظ'])) return c(VoiceIntent.saveLandmark);
  m = RegExp(r'^(.+?) (?:تک|کا|کی طرف) راستہ ریکارڈ').firstMatch(t);
  if (m != null) return c(VoiceIntent.recordRoute, m.group(1));
  if (_hasU(t, ['راستہ ریکارڈ', 'راستہ محفوظ'])) return c(VoiceIntent.recordRoute);
  m = RegExp(r'^(?:مجھے )?(.+?) (?:تک )?(?:لے چلو|لے چلیں|لے جاؤ|لے جائیں|کا راستہ بتاؤ|کا راستہ بتائیں|جانا ہے|پہنچاؤ)$').firstMatch(t);
  if (m != null) return c(VoiceIntent.navigateTo, m.group(1));

  // Saved objects.
  m = RegExp(r'^(?:میں نے )?(.+?) کہاں (?:رکھی|رکھا|رکھے|چھوڑی|چھوڑا|چھوڑے|دیکھی|دیکھا|دیکھے)').firstMatch(t);
  if (m != null) return c(VoiceIntent.whereLast, m.group(1));
  m = RegExp(r'^(?:یہ|اس) (?:میری|میرا|میرے) (.+?) (?:ہے|ہیں)$').firstMatch(t);
  if (m != null && !_isQuestion(m.group(1)!)) return c(VoiceIntent.saveObject, m.group(1));
  m = RegExp(r'^(?:اس|اسے|اس کو|یہ) (?:چیز )?(?:کو )?(.+?) (?:کے نام سے )?(?:محفوظ|سیو) (?:کرو|کریں)$').firstMatch(t);
  if (m != null && !_hasU(t, ['جگہ', 'شخص', 'چہرہ', 'بندہ'])) return c(VoiceIntent.saveObject, m.group(1));
  if (_hasU(t, ['چیز محفوظ', 'چیز سیو', 'نئی چیز', 'آبجیکٹ محفوظ'])) return c(VoiceIntent.saveObject);
  m = RegExp(r'^(.+?) (?:ڈھونڈو|ڈھونڈیں|ڈھونڈ دو|تلاش کرو|تلاش کریں|کہاں ہے|کہاں ہیں)$').firstMatch(t);
  if (m != null && m.group(1) != 'میں') return c(VoiceIntent.findObject, m.group(1));

  // People.
  m = RegExp(r'^(?:اس شخص کو|اس بندے کو|اس چہرے کو) (.+?) (?:کے نام سے )?(?:محفوظ|سیو) (?:کرو|کریں)$').firstMatch(t);
  if (m != null) return c(VoiceIntent.savePerson, m.group(1));
  m = RegExp(r'^(?:یہ|اس شخص کا نام|اس کا نام) (.+?) (?:ہے|ہیں)$').firstMatch(t);
  if (m != null && !_isQuestion(m.group(1)!) && m.group(1)!.split(' ').length <= 3) {
    return c(VoiceIntent.savePerson, m.group(1));
  }
  if (_hasU(t, ['شخص محفوظ', 'چہرہ محفوظ', 'شخص سیو', 'نیا شخص', 'چہرہ یاد'])) return c(VoiceIntent.savePerson);
  if (_hasU(t, ['کون ہے', 'کون ہیں', 'یہاں کون', 'سامنے کون', 'کوئی ہے', 'کون کون'])) return c(VoiceIntent.whoIsHere);
  if (_hasU(t, ['محفوظ چیزیں', 'کیا محفوظ', 'فہرست', 'لسٹ'])) return c(VoiceIntent.listSaved);

  // Reading, money, colors.
  if (_hasU(t, ['پڑھو', 'پڑھیں', 'پڑھ کر سناؤ', 'پڑھ دو', 'کیا لکھا', 'لکھا ہوا', 'تحریر', 'عبارت'])) {
    return c(VoiceIntent.readText);
  }
  if (_hasU(t, ['پیسے', 'روپے', 'روپیہ', 'نوٹ', 'رقم', 'کتنے پیسے'])) return c(VoiceIntent.currency);
  if (_hasU(t, ['میچ', 'جچ', 'جچتا', 'جچتی', 'ساتھ اچھا', 'ساتھ اچھی'])) return c(VoiceIntent.matchClothes);
  if (_hasU(t, ['کپڑے', 'کپڑا', 'قمیض', 'شلوار', 'پتلون', 'جیکٹ', 'لباس', 'دوپٹہ', 'کرتا', 'پہنا'])) {
    return c(VoiceIntent.clothing);
  }
  if (_hasU(t, ['روشنی', 'اندھیرا'])) return c(VoiceIntent.lightLevel);
  if (_hasU(t, ['رنگ', 'کلر'])) return c(VoiceIntent.color);

  // Seeing.
  if (_hasU(t, ['منظر', 'بیان کرو', 'بیان کریں', 'آس پاس', 'ارد گرد', 'کیا نظر آ رہا', 'کیا دکھ رہا', 'ماحول'])) {
    return c(VoiceIntent.describeScene);
  }
  if (_hasU(t, ['رکاوٹ', 'رکاوٹیں', 'راستہ صاف'])) return c(VoiceIntent.obstacles);
  if (_hasU(t, ['سامنے کیا', 'یہ کیا ہے', 'کیا ہے یہ', 'چیزیں بتاؤ', 'آگے کیا'])) return c(VoiceIntent.whatsAhead);

  // Logs.
  if (_hasU(t, ['ہسٹری صاف', 'ہسٹری ڈیلیٹ', 'ریکارڈ صاف', 'سرگرمی صاف', 'ریکارڈ مٹاؤ'])) return c(VoiceIntent.clearLog);
  if (_hasU(t, ['آج کیا کیا', 'سرگرمی', 'ہسٹری', 'خلاصہ'])) return c(VoiceIntent.activityToday);

  // Utility.
  if (_hasU(t, ['وقت', 'ٹائم', 'کتنے بجے', 'کیا بجا'])) return c(VoiceIntent.time);
  if (_hasU(t, ['تاریخ', 'کون سا دن', 'آج کیا دن'])) return c(VoiceIntent.date);
  if (_hasU(t, ['دوبارہ', 'پھر سے', 'پھر بولو', 'کیا کہا', 'دہراؤ'])) return c(VoiceIntent.repeat);
  if (_hasU(t, ['تیز بولو', 'تیز', 'جلدی بولو'])) return c(VoiceIntent.faster);
  if (_hasU(t, ['آہستہ', 'آرام سے بولو', 'دھیرے'])) return c(VoiceIntent.slower);
  if (_hasU(t, ['مختصر', 'کم بولو'])) return c(VoiceIntent.brief);
  if (_hasU(t, ['تفصیل', 'زیادہ بتاؤ'])) return c(VoiceIntent.verbose);
  if (_hasU(t, ['مدد', 'ہدایات', 'کیا کر سکتے', 'طریقہ', 'کیسے استعمال'])) return c(VoiceIntent.help);
  if (_hasU(t, ['رکو', 'رک جاؤ', 'بس', 'خاموش', 'چپ', 'بند کرو'])) return c(VoiceIntent.stop);
  if (_hasU(t, ['منسوخ', 'رہنے دو', 'چھوڑو'])) return c(VoiceIntent.cancel);

  for (final e in modeAliasesUrdu.entries) {
    if (_hasU(t, e.value)) return Command(VoiceIntent.openMode, raw, e.key);
  }
  return Command(VoiceIntent.unknown, raw);
}

/// Roman Urdu ("ahmed ko call karo", "kitne paise hain"). Returns null when
/// nothing distinctly Urdu was said, so English parsing continues.
Command? _parseRomanUrdu(String t, String raw) {
  Command c(VoiceIntent i, [String? arg]) => Command(i, raw, arg);
  if (RegExp(r'^(haan|han|haan ji|ji|jee|ji haan|theek hai|thik hai|bilkul)$').hasMatch(t)) return c(VoiceIntent.yes);
  if (RegExp(r'^(nahi|nahin|nai|na|ji nahi|rehne do|chhoro|choro)$').hasMatch(t)) return c(VoiceIntent.no);
  if (_has(t, ['bachao', 'madad karo', 'mujhe madad chahiye', 'madad chahiye'])) return c(VoiceIntent.emergency);
  var m = RegExp(r'^(.+?) ko (call|phone|fone|kaal) ?(karo|karen|kardo|kar do|milao|milayen|lagao)?$').firstMatch(t);
  if (m != null) return c(VoiceIntent.call, m.group(1));
  if (_has(t, ['main kahan hoon', 'mai kahan hu', 'main kahan hun', 'mein kahan hoon'])) return c(VoiceIntent.whereAmI);
  m = RegExp(r'^(?:meri |mera |mere )?(.+?) (?:dhoondo|dhundo|dhoondho|talash karo|kahan hai|kahan hain)$').firstMatch(t);
  if (m != null && m.group(1) != 'main') return c(VoiceIntent.findObject, m.group(1));
  if (_has(t, ['parho', 'parhen', 'parh ke sunao', 'kya likha'])) return c(VoiceIntent.readText);
  if (_has(t, ['paise', 'paisay', 'kitne paise', 'rupay', 'rupaye'])) return c(VoiceIntent.currency);
  if (_has(t, ['kaun hai', 'kon hai', 'yahan kaun'])) return c(VoiceIntent.whoIsHere);
  if (_has(t, ['saamne kya', 'samne kya', 'ye kya hai', 'yeh kya hai', 'kya hai ye'])) return c(VoiceIntent.whatsAhead);
  if (_has(t, ['kya nazar', 'aas paas', 'ird gird'])) return c(VoiceIntent.describeScene);
  if (_has(t, ['kitne baje', 'waqt kya', 'kya time'])) return c(VoiceIntent.time);
  if (_has(t, ['kapre', 'kapde', 'kapray'])) return c(VoiceIntent.clothing);
  if (_has(t, ['konsa rang', 'kaunsa rang', 'kya rang', 'rang batao'])) return c(VoiceIntent.color);
  if (_has(t, ['dobara', 'phir se', 'phir bolo'])) return c(VoiceIntent.repeat);
  if (_has(t, ['ruko', 'bas karo', 'chup'])) return c(VoiceIntent.stop);
  if (_has(t, ['urdu mein', 'urdu me bolo'])) return Command(VoiceIntent.switchLanguage, raw, 'ur');
  return null;
}

/// Picks the best fuzzy match for [spoken] among [names] (case-insensitive),
/// or null. Used for object, person and place names. Names spoken in Urdu
/// script are also compared, transliterated, with names saved in Latin
/// letters and the other way round.
String? matchName(String spoken, Iterable<String> names) {
  var q = normalizeUtterance(spoken).replaceFirst(RegExp(r'^(my|the|a|an) '), '');
  if (hasUrduScript(q)) q = _stripUrduName(q);
  final qUrdu = hasUrduScript(q);
  String? best;
  double bestScore = 0;
  for (final n in names) {
    final c = normalizeUtterance(n);
    final cUrdu = hasUrduScript(c);
    double score;
    if (qUrdu == cUrdu) {
      score = _nameScore(q, c);
    } else {
      // Different scripts: compare in Latin letters, and by consonants,
      // since Urdu script usually omits short vowels.
      final ql = qUrdu ? urduToLatin(q) : q;
      final cl = cUrdu ? urduToLatin(c) : c;
      score = _nameScore(ql, cl);
      if (consonantSkeleton(ql) == consonantSkeleton(cl) && score < 0.9) score = 0.9;
    }
    if (score > bestScore) {
      bestScore = score;
      best = n;
    }
  }
  return bestScore >= 0.6 ? best : null;
}

double _nameScore(String q, String c) {
  if (c == q) return 1;
  if (c.isEmpty || q.isEmpty) return 0;
  if (c.contains(q) || q.contains(c)) return 0.85;
  final d = _levenshtein(q, c);
  var score = 1 - d / (q.length > c.length ? q.length : c.length);
  // Plural/singular forgiveness.
  if (q.replaceAll(RegExp(r's$'), '') == c.replaceAll(RegExp(r's$'), '')) score = 0.95;
  return score;
}

int _levenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (int i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i;
    for (int j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
    }
    prev = cur;
  }
  return prev[b.length];
}
