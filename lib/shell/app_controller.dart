import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../core/camera/camera_service.dart';
import '../core/commands.dart';
import '../core/cues.dart';
import '../core/i18n.dart';
import '../core/settings.dart';
import '../core/speech/listener.dart';
import '../core/speech/speaker.dart';
import '../core/vision/vision_worker.dart';
import '../modules/activity_module.dart';
import '../modules/calls/call_controller.dart';
import '../modules/calls/calls_module.dart';
import '../modules/color_module.dart';
import '../modules/currency_module.dart';
import '../modules/emergency_module.dart';
import '../modules/explore_module.dart';
import '../modules/module.dart';
import '../modules/objects_module.dart';
import '../modules/obstacle_module.dart';
import '../modules/people_module.dart';
import '../modules/places_module.dart';
import '../modules/text_module.dart';
import 'permissions.dart';

/// Which mode handles each intent when it is spoken from anywhere.
const Map<VoiceIntent, String> intentHome = {
  VoiceIntent.describeScene: 'explore',
  VoiceIntent.whatsAhead: 'explore',
  VoiceIntent.obstacles: 'obstacles',
  VoiceIntent.readText: 'text',
  VoiceIntent.currency: 'currency',
  VoiceIntent.color: 'color',
  VoiceIntent.lightLevel: 'color',
  VoiceIntent.clothing: 'color',
  VoiceIntent.matchClothes: 'color',
  VoiceIntent.whoIsHere: 'people',
  VoiceIntent.savePerson: 'people',
  VoiceIntent.findObject: 'objects',
  VoiceIntent.saveObject: 'objects',
  VoiceIntent.whereAmI: 'places',
  VoiceIntent.saveLandmark: 'places',
  VoiceIntent.navigateTo: 'places',
  VoiceIntent.recordRoute: 'places',
  VoiceIntent.stopNavigation: 'places',
  VoiceIntent.call: 'calls',
  VoiceIntent.emergency: 'emergency',
  VoiceIntent.medicalInfo: 'emergency',
  VoiceIntent.activityToday: 'activity',
  VoiceIntent.whereLast: 'activity',
  VoiceIntent.clearLog: 'activity',
};

/// Where the app is in its startup.
enum AppPhase { loading, language, permissions, ready }

/// Owns the list of modes, the active mode, gestures and voice commands.
class AppController extends ChangeNotifier implements ModuleHost {
  AppController() {
    for (final m in modules) {
      m.host = this;
    }
  }

  final List<AssistModule> modules = [
    ExploreModule(),
    ObstacleModule(),
    TextModule(),
    CurrencyModule(),
    ColorModule(),
    PeopleModule(),
    ObjectsModule(),
    PlacesModule(),
    CallsModule(),
    EmergencyModule(),
    ActivityModule(),
  ];

  int index = 0;
  bool listeningForCommand = false;
  AppPhase phase = AppPhase.loading;
  bool get ready => phase == AppPhase.ready;
  bool _launched = false;
  bool _requesting = false;
  String caption = '';
  String? _currentPlace;
  DateTime? _placeTime;
  StreamSubscription<UserAccelerometerEvent>? _shakeSub;
  final List<int> _shakeTimes = [];

  AssistModule get active => modules[index];
  final speaker = Speaker.instance;
  final calls = CallController.instance;

  @override
  AssistModule? module(String id) {
    for (final m in modules) {
      if (m.id == id) return m;
    }
    return null;
  }

  @override
  String? get currentPlace {
    if (_placeTime != null && DateTime.now().difference(_placeTime!).inMinutes > 15) return null;
    return _currentPlace;
  }

  @override
  set currentPlace(String? name) {
    _currentPlace = name;
    _placeTime = DateTime.now();
  }

  // ---- startup -------------------------------------------------------------
  //
  // 1. Language (first run only), 2. every permission, 3. the app itself.
  // Nothing that needs a permission runs before step 3.

  Future<void> start() async {
    await Settings.instance.load();
    L10n.lang = Settings.instance.language;
    await speaker.init(rate: Settings.instance.speechRate);
    Cues.instance.hapticsEnabled = Settings.instance.haptics;
    speaker.onCaption = (t) {
      caption = t;
      notifyListeners();
    };
    if (!Settings.instance.languageChosen) {
      phase = AppPhase.language;
      notifyListeners();
      // Each line picks its own voice from its script, so the two can be
      // queued without switching the app language. If the user chooses
      // while this is playing, chooseLanguage() stops the speech.
      unawaited(speaker.speak('Welcome to Life Lense. For English, tap the top half of the screen.'));
      unawaited(speaker.speak('لائف لینز میں خوش آمدید۔ اردو کے لیے اسکرین کے نیچے والے حصے کو تھپتھپائیں۔',
          mode: SpeakMode.queue));
      return;
    }
    await _gateThenLaunch();
  }

  /// First-run language choice.
  Future<void> chooseLanguage(AppLang lang) async {
    Settings.instance.language = lang;
    Settings.instance.languageChosen = true;
    L10n.lang = lang;
    await Settings.instance.save();
    await speaker.stop();
    await speaker.applyLanguage();
    notifyListeners();
    await _gateThenLaunch(firstRun: true);
  }

  Future<void> _gateThenLaunch({bool firstRun = false}) async {
    final gate = PermissionGate.instance;
    await gate.refresh();
    if (gate.allGranted) return _launch();
    phase = AppPhase.permissions;
    notifyListeners();
    await speaker.speak(tr(
        'Before we start, Life Lense needs ${gate.missing.length} permissions: ${gate.missing.map((r) => r.title()).join(', ')}. '
            'Everything stays on this phone. Tap anywhere on the screen, then choose Allow on each question that appears. '
            'A sighted helper can do this for you.',
        'شروع کرنے سے پہلے لائف لینز کو ${gate.missing.length} اجازتیں چاہییں: ${gate.missing.map((r) => r.title()).join('، ')}۔ '
            'سب کچھ اسی فون پر رہتا ہے۔ اسکرین پر کہیں بھی تھپتھپائیں، پھر ہر سوال پر "اجازت دیں" چنیں۔ '
            'کوئی دیکھنے والا ساتھی یہ آپ کے لیے کر سکتا ہے۔'));
  }

  /// Called by the setup screen's main button.
  Future<void> requestPermissions() async {
    if (_requesting) return;
    _requesting = true;
    try {
      await speaker.stop();
      final gate = PermissionGate.instance;
      final ok = await gate.requestAll();
      notifyListeners();
      if (ok) {
        await _launch();
        return;
      }
      final missing = gate.missing;
      final blocked = missing.any((r) => gate.isBlocked(r.permission) || r.special);
      Cues.instance.error();
      await speaker.speak(tr(
          'Still missing: ${missing.map((r) => r.title()).join(', ')}. Life Lense cannot start without them. '
              '${blocked ? 'Tap Open settings, choose Permissions, and allow each one. Then come back.' : 'Tap the screen to ask again.'}',
          'ابھی یہ اجازتیں باقی ہیں: ${missing.map((r) => r.title()).join('، ')}۔ ان کے بغیر لائف لینز شروع نہیں ہو سکتی۔ '
              '${blocked ? '"سیٹنگز کھولیں" کو تھپتھپائیں، اجازتیں چنیں اور ہر ایک کی اجازت دیں۔ پھر واپس آئیں۔' : 'دوبارہ پوچھنے کے لیے اسکرین تھپتھپائیں۔'}'));
    } finally {
      _requesting = false;
    }
  }

  Future<void> openPermissionSettings() async {
    final gate = PermissionGate.instance;
    final overlayOnly = gate.missing.length == 1 && gate.missing.first.special;
    if (overlayOnly) {
      try {
        await Permission.systemAlertWindow.request();
      } catch (_) {}
      await gate.refresh();
      if (gate.allGranted) await _launch();
      return;
    }
    await gate.openSettings();
  }

  Future<void> _launch() async {
    if (_launched) {
      phase = AppPhase.ready;
      notifyListeners();
      await CameraService.instance.resume();
      await _syncCamera();
      return;
    }
    _launched = true;
    calls.onCallStarted = _onCallStarted;
    calls.onCallFinished = _onCallFinished;
    calls.start();
    await (module('emergency') as EmergencyModule).load();
    unawaited(VisionWorker.instance.start().catchError((_) {}));
    _startShakeDetection();
    final start = modules.indexWhere((m) => m.id == Settings.instance.lastModeId);
    index = start < 0 ? 0 : start;
    phase = AppPhase.ready;
    notifyListeners();
    final firstRun = !Settings.instance.tutorialDone;
    if (firstRun) {
      await speaker.speak(tr('All set. ', 'سب تیار ہے۔ '));
      await tutorial();
      Settings.instance.tutorialDone = true;
      await Settings.instance.save();
    }
    await _enter(active, announce: !firstRun);
  }

  static const _device = MethodChannel('vision_assist/device');

  Future<bool> _overlayAllowed() async {
    try {
      return await _device.invokeMethod<bool>('overlayAllowed') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Voice command "floating button": explains the chip and opens the
  /// system switch if it was turned off later.
  Future<void> offerOverlayChip() async {
    if (await _overlayAllowed()) {
      await speaker.speak(tr('The floating button is on. It sits in the top right corner when you leave the app.',
          'تیرتا بٹن چالو ہے۔ ایپ سے باہر جانے پر یہ اسکرین کے اوپر دائیں کونے میں ہوتا ہے۔'));
      return;
    }
    await speaker.speak(tr(
        'On the next screen, turn on the switch for Life Lense, then go back. A sighted helper can do this for you.',
        'اگلی اسکرین پر لائف لینز کا بٹن آن کریں، پھر واپس آئیں۔ کوئی دیکھنے والا ساتھی یہ کر سکتا ہے۔'));
    try {
      await _device.invokeMethod('requestOverlayPermission');
    } catch (_) {}
  }

  /// Switches the app language (voice command or settings screen).
  Future<void> setLanguage(AppLang lang) async {
    Settings.instance.language = lang;
    Settings.instance.languageChosen = true;
    L10n.lang = lang;
    await Settings.instance.save();
    await speaker.stop();
    await speaker.applyLanguage();
    notifyListeners();
    await active.onEnter();
    notifyListeners();
    var msg = tr('English. ${active.title}.', 'اردو۔ ${active.title}۔');
    if (lang == AppLang.ur && speaker.urduVoiceAvailable == false) {
      msg = '$msg ${tr('', 'اگر آواز سنائی نہ دے تو فون کی سیٹنگز میں ٹیکسٹ ٹو اسپیچ کھول کر گوگل کی اردو آواز انسٹال کریں۔')}';
      // Also say it in English: with no Urdu voice the line above is silent.
      await speaker.speak(msg);
      await speaker.speak(
          'No Urdu voice is installed. Open phone Settings, Text-to-speech, Google, Install voice data, and add Urdu.',
          mode: SpeakMode.queue);
      return;
    }
    await speaker.speak(msg);
  }

  Future<void> tutorial() async {
    final steps = L10n.isUrdu
        ? const [
            'یہ ایپ ایسے کام کرتی ہے۔ اس میں گیارہ موڈ ہیں۔ ان کے بیچ جانے کے لیے اسکرین پر کہیں بھی بائیں یا دائیں سوائپ کریں۔ ہر موڈ کھلتے وقت اپنا نام بتاتا ہے۔',
            'موڈ کا بنیادی کام کرنے کے لیے کہیں بھی ایک بار تھپتھپائیں، جیسے سامنے کی چیزیں بتانا۔ دوسرے کام کے لیے دو بار تھپتھپائیں۔',
            'بیپ کے بعد آواز سے حکم دینے کے لیے اسکرین کو دبائے رکھیں۔ مثلاً: "یہ پڑھو"، "کتنے پیسے ہیں"، "میری چابی ڈھونڈو"، "احمد کو کال کرو"، "میں کہاں ہوں"، یا "مدد"۔',
            'آخری بات دوبارہ سننے کے لیے اوپر سوائپ کریں۔ مجھے چپ کرانے کے لیے نیچے سوائپ کریں۔',
            'ایپ سے باہر جانے پر اسکرین کے اوپر دائیں کونے میں ایک گول بٹن رہتا ہے۔ کسی بھی ایپ سے واپس آنے کے لیے اسے تھپتھپائیں۔',
            'ایمرجنسی میں "بچاؤ" کہیں، یا فون کو تین بار زور سے ہلائیں، میں آپ کے ہنگامی رابطوں کو اطلاع دوں گا۔',
            'سب کچھ انٹرنیٹ کے بغیر کام کرتا ہے۔ انگریزی کے لیے "انگلش" کہیں۔ یہ ہدایات دوبارہ سننے کے لیے کسی بھی وقت "مدد" کہیں۔',
          ]
        : const [
            'Here is how it works. The app has eleven modes. Swipe left or right anywhere on the screen to move between them. Each mode tells you its name when it opens.',
            'Tap once anywhere for the main action of the mode, such as describing what is in front of you. Double tap for the second action.',
            'Press and hold anywhere to give a voice command after the beep. For example: "read this", "how much money is this", "find my keys", "call Ahmed", "where am I", or "help".',
            'Swipe up to repeat the last thing I said. Swipe down to stop me talking.',
            'When you leave the app, a round button stays in the top right corner of the screen. Tap it to come back from any app.',
            'In an emergency, say "help me", or shake the phone hard three times, and I will alert your emergency contacts.',
            'Everything works without internet. Say "Urdu" to switch to Urdu. For the best voice recognition offline, install the offline English speech pack in your phone settings. Say "help" any time to hear this again.',
          ];
    for (final s in steps) {
      await speaker.speak(s, mode: SpeakMode.queue);
    }
  }

  // ---- mode switching ------------------------------------------------------

  Future<void> _enter(AssistModule m, {bool announce = true}) async {
    m.active = true;
    await m.onEnter();
    if (announce) {
      final giveHint = Settings.instance.shouldGiveHint(m.id);
      unawaited(Settings.instance.save());
      unawaited(speaker.speak(giveHint ? '${m.title}. ${m.hint}' : m.title));
    }
    await _syncCamera();
    notifyListeners();
  }

  Future<void> _syncCamera() async {
    final cam = CameraService.instance;
    if (calls.takesOverScreen) {
      await cam.setHandler(null);
      return;
    }
    if (active.usesCamera && active.wantsFrames) {
      final m = active;
      await cam.setHandler((f) async {
        if (m.active) await m.onFrame(f);
      });
    } else {
      await cam.setHandler(null);
    }
  }

  Future<void> switchTo(int i) async {
    if (!ready) return;
    if (i == index && active.active) return;
    final old = active;
    old.active = false;
    await old.onExit();
    index = (i % modules.length + modules.length) % modules.length;
    Settings.instance.lastModeId = active.id;
    Cues.instance.tick();
    await _enter(active);
  }

  Future<void> next() => switchTo(index + 1);
  Future<void> previous() => switchTo(index - 1);

  @override
  Future<void> openMode(String id, {Command? command}) async {
    final i = modules.indexWhere((m) => m.id == id);
    if (i < 0) return;
    if (i != index) {
      final old = active;
      old.active = false;
      await old.onExit();
      index = i;
      Settings.instance.lastModeId = id;
      // Only the title: the user asked for something specific.
      await _enter(active, announce: false);
      if (command == null) {
        await speaker.speak('${active.title}. ${active.hint}');
      } else {
        await speaker.speak(active.title);
      }
    }
    if (command != null) await active.handle(command);
  }

  // ---- gestures ------------------------------------------------------------

  Future<void> onTap() async {
    if (!ready) return;
    if (calls.takesOverScreen) return calls.onTakeoverTap();
    final sos = module('emergency') as EmergencyModule;
    if (sos.countingDown) return sos.cancelSos();
    if (listeningForCommand) {
      await SpeechInput.instance.cancel();
      return;
    }
    await speaker.stop();
    await active.onTap();
    notifyListeners();
  }

  Future<void> onDoubleTap() async {
    if (!ready) return;
    if (calls.takesOverScreen) return calls.onTakeoverTap();
    await speaker.stop();
    await active.onDoubleTap();
    notifyListeners();
  }

  Future<void> onSwipeUp() => speaker.repeat();
  Future<void> onSwipeDown() async {
    await speaker.stop();
    Cues.instance.tick();
  }

  // ---- voice ---------------------------------------------------------------

  @override
  Future<String?> ask(String prompt, {Duration timeout = const Duration(seconds: 8)}) async {
    await speaker.speak(prompt);
    await Cues.instance.listeningCue();
    listeningForCommand = true;
    notifyListeners();
    try {
      return await SpeechInput.instance.listenOnce(timeout: timeout);
    } finally {
      listeningForCommand = false;
      notifyListeners();
    }
  }

  @override
  Future<bool> confirm(String prompt) async {
    final a = await ask('$prompt ${tr('Say yes or no.', 'ہاں یا نہیں کہیں۔')}', timeout: const Duration(seconds: 6));
    return isAffirmative(a);
  }

  /// Long press: listen for a command and run it.
  Future<void> voiceCommand() async {
    if (!ready || calls.takesOverScreen || listeningForCommand) return;
    await speaker.stop();
    await Cues.instance.listeningCue();
    listeningForCommand = true;
    notifyListeners();
    String? heard;
    try {
      heard = await SpeechInput.instance.listenOnce(timeout: const Duration(seconds: 7));
    } finally {
      listeningForCommand = false;
      notifyListeners();
    }
    if (heard == null) {
      Cues.instance.error();
      final hint = SpeechInput.instance.available
          ? tr('I did not hear anything.', 'مجھے کچھ سنائی نہیں دیا۔')
          : tr('Speech recognition is not available. Please install the offline English speech pack in your phone settings.',
              'آواز پہچاننے کی سہولت دستیاب نہیں۔ فون کی سیٹنگز میں گوگل کی آواز پہچاننے والی سروس آن کریں۔');
      return speaker.speak(hint);
    }
    await runCommand(parseCommand(heard));
  }

  Future<void> runCommand(Command c) async {
    caption = '“${c.raw}”';
    notifyListeners();
    // Safety first: emergency works from anywhere.
    if (c.intent == VoiceIntent.emergency) {
      return openMode('emergency', command: c);
    }
    // App settings phrases that would otherwise look like other intents
    // ("clock directions" is not the time, "flashlight" is not light level).
    if (c.intent == VoiceIntent.switchLanguage) {
      return setLanguage(c.arg == 'ur' ? AppLang.ur : AppLang.en);
    }
    final raw = normalizeUtterance(c.raw);
    bool has(List<String> ws) => ws.any(raw.contains);
    final off = has(['off', 'بند']);
    if (has(['tutorial', 'ٹیوٹوریل', 'تعارف'])) return tutorial();
    if (has(['floating', 'overlay', 'تیرتا بٹن', 'فلوٹنگ'])) return offerOverlayChip();
    if (has(['permission', 'اجازت'])) {
      await speaker.speak(tr('Opening app settings. Choose permissions and allow them.', 'ایپ کی سیٹنگز کھول رہا ہوں۔ اجازتیں چن کر ان کی اجازت دیں۔'));
      await openAppSettings();
      return;
    }
    if (has(['flashlight', 'torch', 'ٹارچ', 'فلیش', 'بتی'])) {
      final on = !CameraService.instance.torchOn;
      await CameraService.instance.setTorch(on);
      return speaker.speak(on ? tr('Flashlight on.', 'ٹارچ چالو۔') : tr('Flashlight off.', 'ٹارچ بند۔'));
    }
    if (has(['clock direction', 'گھڑی کی سمت'])) {
      Settings.instance.useClockDirections = !Settings.instance.useClockDirections;
      await Settings.instance.save();
      return speaker.speak(Settings.instance.useClockDirections
          ? tr('Using clock directions.', 'اب گھڑی کی سمتیں استعمال ہوں گی۔')
          : tr('Using left, ahead and right.', 'اب دائیں، بائیں اور سامنے استعمال ہوں گے۔'));
    }
    if (has(['vibration', 'haptic', 'تھرتھراہٹ', 'وائبریشن'])) {
      Settings.instance.haptics = !off;
      Cues.instance.hapticsEnabled = Settings.instance.haptics;
      await Settings.instance.save();
      return speaker.speak(Settings.instance.haptics ? tr('Vibration on.', 'تھرتھراہٹ چالو۔') : tr('Vibration off.', 'تھرتھراہٹ بند۔'));
    }
    if (has(['shake', 'ہلانا', 'ہلانے'])) {
      Settings.instance.shakeForSos = !off;
      await Settings.instance.save();
      return speaker.speak(Settings.instance.shakeForSos
          ? tr('Shake for emergency is on.', 'ہلانے پر ایمرجنسی چالو ہے۔')
          : tr('Shake for emergency is off.', 'ہلانے پر ایمرجنسی بند ہے۔'));
    }
    // The active mode gets the first chance (e.g. "reset total" in currency).
    if (await active.handle(c)) return;
    switch (c.intent) {
      case VoiceIntent.time:
        return speaker.speak(spokenTime(DateTime.now()));
      case VoiceIntent.date:
        return speaker.speak(spokenDate(DateTime.now()));
      case VoiceIntent.repeat:
        return speaker.repeat();
      case VoiceIntent.stop:
      case VoiceIntent.cancel:
      case VoiceIntent.no:
        return speaker.stop();
      case VoiceIntent.faster:
      case VoiceIntent.slower:
        final r = Settings.instance.speechRate + (c.intent == VoiceIntent.faster ? 0.1 : -0.1);
        Settings.instance.speechRate = math.max(0.2, math.min(0.9, r));
        await speaker.setRate(Settings.instance.speechRate);
        await Settings.instance.save();
        return speaker.speak(c.intent == VoiceIntent.faster ? tr('Speaking faster.', 'تیز بول رہا ہوں۔') : tr('Speaking slower.', 'آہستہ بول رہا ہوں۔'));
      case VoiceIntent.brief:
      case VoiceIntent.verbose:
        Settings.instance.verbose = c.intent == VoiceIntent.verbose;
        await Settings.instance.save();
        return speaker.speak(Settings.instance.verbose ? tr('I will give full hints.', 'میں پوری ہدایات دوں گا۔') : tr('I will keep it short.', 'میں مختصر بات کروں گا۔'));
      case VoiceIntent.help:
        return speaker.speak(tr(
            '${active.title}. ${active.help} Say "tutorial" to hear how to use the whole app. Modes are: ${modules.map((m) => m.title).join(', ')}.',
            '${active.title}۔ ${active.help} پوری ایپ کا طریقہ سننے کے لیے "تعارف" کہیں۔ موڈ یہ ہیں: ${modules.map((m) => m.title).join('، ')}۔'));
      case VoiceIntent.openMode:
        return openMode(c.arg!);
      case VoiceIntent.listSaved:
        return openMode('objects', command: c);
      default:
        break;
    }
    final home = intentHome[c.intent];
    if (home != null) return openMode(home, command: c);
    Cues.instance.error();
    await speaker.speak(tr('Sorry, I did not understand "${c.raw}". Say "help" to hear what you can say.',
        'معاف کیجیے، "${c.raw}" سمجھ نہیں آیا۔ آپ کیا کہہ سکتے ہیں، یہ سننے کے لیے "مدد" کہیں۔'));
  }

  // ---- calls take over the screen ---------------------------------------------

  void _onCallStarted() {
    CameraService.instance.setHandler(null);
    notifyListeners();
  }

  void _onCallFinished() {
    _syncCamera();
    notifyListeners();
  }

  // ---- shake for SOS -----------------------------------------------------------

  void _startShakeDetection() {
    _shakeSub = userAccelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
      if (!Settings.instance.shakeForSos) return;
      final m = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
      if (m < 25) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (_shakeTimes.isNotEmpty && now - _shakeTimes.last < 250) return;
      _shakeTimes.add(now);
      _shakeTimes.removeWhere((t) => now - t > 1500);
      if (_shakeTimes.length >= 3) {
        _shakeTimes.clear();
        if (ready) openMode('emergency', command: const Command(VoiceIntent.emergency, 'shake'));
      }
    });
  }

  // ---- lifecycle ---------------------------------------------------------------

  Future<void> onPaused() async {
    await CameraService.instance.pause();
  }

  Future<void> onResumed() async {
    final gate = PermissionGate.instance;
    if (phase == AppPhase.permissions) {
      // Back from the settings screen: maybe everything is allowed now.
      await gate.refresh();
      notifyListeners();
      if (gate.allGranted) await _launch();
      return;
    }
    if (!ready) return;
    await gate.refresh();
    if (!gate.allGranted) {
      // A permission was revoked in settings: stop and ask again.
      await CameraService.instance.setHandler(null);
      await CameraService.instance.pause();
      phase = AppPhase.permissions;
      notifyListeners();
      await speaker.speak(tr('A permission was turned off. Life Lense needs it to work. Tap Allow at the bottom of the screen.',
          'ایک اجازت بند کر دی گئی ہے۔ لائف لینز کو کام کرنے کے لیے یہ چاہیے۔ اسکرین کے نیچے "اجازت دیں" کو تھپتھپائیں۔'));
      return;
    }
    await CameraService.instance.resume();
    await _syncCamera();
  }

  @override
  void dispose() {
    _shakeSub?.cancel();
    super.dispose();
  }
}

/// "It is 3:05 PM." / "ابھی دوپہر کے 3 بج کر 5 منٹ ہوئے ہیں۔"
String spokenTime(DateTime n) {
  final h = n.hour % 12 == 0 ? 12 : n.hour % 12;
  if (L10n.isUrdu) {
    final part = n.hour < 4
        ? 'رات'
        : n.hour < 12
            ? 'صبح'
            : n.hour < 16
                ? 'دوپہر'
                : n.hour < 19
                    ? 'شام'
                    : 'رات';
    return n.minute == 0 ? 'ابھی $part کے $h بجے ہیں۔' : 'ابھی $part کے $h بج کر ${n.minute} منٹ ہوئے ہیں۔';
  }
  return 'It is $h:${n.minute.toString().padLeft(2, '0')} ${n.hour < 12 ? 'AM' : 'PM'}.';
}

/// "Today is Monday, 16 November 2026."
String spokenDate(DateTime n) {
  if (L10n.isUrdu) {
    const days = ['پیر', 'منگل', 'بدھ', 'جمعرات', 'جمعہ', 'ہفتہ', 'اتوار'];
    const months = ['جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون', 'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر'];
    return 'آج ${days[n.weekday - 1]}، ${n.day} ${months[n.month - 1]} ${n.year} ہے۔';
  }
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December'
  ];
  return 'Today is ${days[n.weekday - 1]}, ${n.day} ${months[n.month - 1]} ${n.year}.';
}
