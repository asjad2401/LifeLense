import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../core/camera/camera_service.dart';
import '../core/commands.dart';
import '../core/i18n.dart';
import '../core/nav/motion.dart';
import '../core/nav/route.dart';
import '../core/speech/speaker.dart';
import '../core/storage/store.dart';
import '../core/vision/detection.dart';
import '../core/vision/embedding.dart';
import '../core/vision/frame.dart';
import '../core/vision/vision_worker.dart';
import 'module.dart';

enum PlacesState { idle, recording, guiding }

/// Indoor landmark navigation without any infrastructure:
///  * Save landmarks ("kitchen door") from a few camera views; later the
///    app recognizes where you are by looking around.
///  * Record a route by walking it once: steps are counted with the
///    accelerometer and turns measured with the compass.
///  * Get guided along saved routes (chained across landmarks) with step
///    countdowns and turn instructions.
class PlacesModule extends AssistModule {
  @override
  String get id => 'places';
  @override
  String get title => tr('Places', 'جگہیں');
  @override
  IconData get icon => Icons.place;
  @override
  Color get color => const Color(0xFF1F3A5C);
  @override
  String get hint => tr(
      'Tap to hear where you are. Double tap to save this spot as a landmark. Say "record route to", or "take me to", followed by a place name.',
      'آپ کہاں ہیں، سننے کے لیے تھپتھپائیں۔ اس جگہ کو نشان کے طور پر محفوظ کرنے کے لیے دو بار تھپتھپائیں۔ راستہ ریکارڈ کرنے کے لیے "کچن تک راستہ ریکارڈ کرو" اور رہنمائی کے لیے "مجھے کچن لے چلو" کہیں۔');
  @override
  String get help => tr(
      'Places helps you find your way indoors, with no internet or beacons. First save landmarks: stand at a spot such as the kitchen door, double tap, say a name, and slowly turn the phone left and right. '
          'Then record a route: stand at one landmark and say "record route to kitchen", walk there normally holding the phone upright in front of you, and tap when you arrive. The way back is saved automatically. '
          'Later say "take me to kitchen". I will count down your steps, tell you when to turn, and beep when you face the right way. Tap to hear where you are. '
          'Step counts and compass directions are approximate, so use your cane and familiar cues too.',
      'یہ موڈ گھر کے اندر راستہ ڈھونڈنے میں مدد کرتا ہے، انٹرنیٹ کے بغیر۔ پہلے نشان محفوظ کریں: کسی جگہ جیسے کچن کے دروازے پر کھڑے ہوں، دو بار تھپتھپائیں، نام بولیں، اور فون آہستہ دائیں بائیں گھمائیں۔ '
          'پھر راستہ ریکارڈ کریں: ایک نشان پر کھڑے ہو کر "کچن تک راستہ ریکارڈ کرو" کہیں، فون سامنے سیدھا پکڑ کر عام رفتار سے چلیں، اور پہنچ کر تھپتھپائیں۔ واپسی کا راستہ خود بخود محفوظ ہو جاتا ہے۔ '
          'بعد میں "مجھے کچن لے چلو" کہیں۔ میں قدم گنوں گا، مڑنے کا بتاؤں گا، اور صحیح سمت ہونے پر بیپ کروں گا۔ آپ کہاں ہیں، سننے کے لیے تھپتھپائیں۔ '
          'قدموں کی گنتی اور سمت اندازاً ہیں، اس لیے چھڑی اور جانی پہچانی نشانیوں کا استعمال بھی کریں۔');
  @override
  String get tapLabel => state == PlacesState.recording
      ? tr('Finish recording', 'ریکارڈنگ مکمل کریں')
      : state == PlacesState.guiding
          ? tr('Repeat instruction', 'ہدایت دہرائیں')
          : tr('Where am I', 'میں کہاں ہوں');
  @override
  String get doubleTapLabel => state == PlacesState.idle ? tr('Save this place', 'یہ جگہ محفوظ کریں') : tr('Stop', 'روکیں');

  static const double landmarkThreshold = 0.7;

  PlacesState state = PlacesState.idle;
  List<GalleryEntry> _landmarks = [];
  DateTime _lastLook = DateTime.fromMillisecondsSinceEpoch(0);
  String? _lastAnnouncedPlace;

  // Sensors.
  StreamSubscription<AccelerometerEvent>? _accSub;
  StreamSubscription<MagnetometerEvent>? _magSub;
  final StepDetector _steps = StepDetector();
  final HeadingFilter _heading = HeadingFilter();
  List<double> _gravity = [0, 9.8, 0];
  List<double>? _mag;

  // Recording / guiding.
  RouteRecorder? _recorder;
  String? _recordFrom, _recordTo;
  RouteGuide? _guide;
  String _lastInstruction = '';
  DateTime _lastAlignBeep = DateTime.fromMillisecondsSinceEpoch(0);

  double? get heading => _heading.value;

  @override
  bool get wantsFrames => true;

  @override
  Future<void> onEnter() async {
    _landmarks = await store.gallery(GalleryKind.landmark);
    _updateStatus();
  }

  void _updateStatus() {
    switch (state) {
      case PlacesState.idle:
        status = host.currentPlace != null
            ? tr('Near ${host.currentPlace}', '${host.currentPlace} کے پاس')
            : _landmarks.isEmpty
                ? tr('No landmarks yet. Double tap to save one.', 'ابھی کوئی نشان محفوظ نہیں۔ محفوظ کرنے کے لیے دو بار تھپتھپائیں۔')
                : tr('${_landmarks.length} landmarks saved', '${_landmarks.length} نشان محفوظ ہیں');
        break;
      case PlacesState.recording:
        status = tr('Recording route to $_recordTo: ${_recorder?.totalSteps ?? 0} steps',
            '$_recordTo تک راستہ ریکارڈ ہو رہا ہے: ${_recorder?.totalSteps ?? 0} قدم');
        break;
      case PlacesState.guiding:
        status = _lastInstruction;
        break;
    }
  }

  // ---- landmark recognition ------------------------------------------------

  List<NormRect> _viewRegions(NV21Frame f) => [
        NormRect.full.squareIn(f.uprightWidth, f.uprightHeight),
        NormRect.center(0.6, aspect: f.uprightWidth / f.uprightHeight),
      ];

  Future<GalleryMatch?> recognizePlace(NV21Frame f) async {
    if (_landmarks.isEmpty) return null;
    final r = await VisionWorker.instance.run(f, VisionRequest(embedRegions: _viewRegions(f)));
    GalleryMatch? best;
    for (final e in r.embeddings) {
      final m = bestGalleryMatch(e, _landmarks, threshold: landmarkThreshold, minMargin: 0.02);
      if (m != null && (best == null || m.score > best.score)) best = m;
    }
    return best;
  }

  @override
  Future<void> onFrame(NV21Frame frame) async {
    final now = DateTime.now();
    if (now.difference(_lastLook).inMilliseconds < 1200 || _landmarks.isEmpty) return;
    _lastLook = now;
    final m = await recognizePlace(frame);
    if (m == null) return;
    host.currentPlace = m.entry.name;
    if (m.entry.name != _lastAnnouncedPlace && state != PlacesState.recording) {
      _lastAnnouncedPlace = m.entry.name;
      cues.tick();
      await say(tr('Near ${m.entry.name}.', '${m.entry.name} کے پاس۔'), mode: SpeakMode.ifIdle);
    }
    if (state == PlacesState.idle) _updateStatus();
  }

  Future<void> whereAmI() async {
    final f = await CameraService.instance.nextFrame();
    if (f == null) return say(cameraNotReady);
    if (_landmarks.isEmpty) {
      return say(tr('No landmarks saved yet. Double tap to save this spot.', 'ابھی کوئی نشان محفوظ نہیں۔ اس جگہ کو محفوظ کرنے کے لیے دو بار تھپتھپائیں۔'));
    }
    final m = await recognizePlace(f);
    if (m != null) {
      host.currentPlace = m.entry.name;
      _lastAnnouncedPlace = m.entry.name;
      return say(tr('You seem to be near ${m.entry.name}.', 'لگتا ہے آپ ${m.entry.name} کے پاس ہیں۔'));
    }
    final last = host.currentPlace;
    await say(tr('I do not recognize this spot. Turn slowly so I can look around.${last != null ? ' Earlier you were near $last.' : ''}',
        'میں یہ جگہ نہیں پہچانتا۔ آہستہ گھومیں تاکہ میں ادھر ادھر دیکھ سکوں۔${last != null ? ' پہلے آپ $last کے پاس تھے۔' : ''}'));
  }

  Future<void> saveLandmark(String? name) async {
    name ??= await host.ask(tr('What should I call this place? For example, kitchen door.', 'اس جگہ کا کیا نام رکھوں؟ مثلاً کچن کا دروازہ۔'));
    if (name == null || name.trim().isEmpty) return say(tr('Nothing was saved.', 'کچھ محفوظ نہیں ہوا۔'));
    name = name.trim().toLowerCase().replaceFirst(RegExp(r'^(the|my) '), '');
    await say(tr('Hold the phone upright and slowly turn a little left and right. Capturing.', 'فون سیدھا پکڑیں اور آہستہ تھوڑا دائیں بائیں گھمائیں۔ تصویریں لے رہا ہوں۔'));
    final samples = <Float32List>[];
    for (int i = 0; i < 6; i++) {
      await Future.delayed(const Duration(milliseconds: 700));
      final f = await CameraService.instance.nextFrame();
      if (f == null) continue;
      final r = await VisionWorker.instance.run(f, VisionRequest(embedRegions: _viewRegions(f)));
      samples.addAll(r.embeddings);
      cues.beep(frequency: 900, durationMs: 50);
    }
    if (samples.isEmpty) return say(tr('I could not capture this place.', 'اس جگہ کی تصویریں نہیں لی جا سکیں۔'));
    final existing = _landmarks.where((l) => l.name == name).toList();
    if (existing.isNotEmpty) {
      await store.addSamples(existing.first.id, samples);
    } else {
      await store.addGalleryEntry(GalleryKind.landmark, name, samples, extra: {'heading': heading});
    }
    _landmarks = await store.gallery(GalleryKind.landmark);
    host.currentPlace = name;
    _lastAnnouncedPlace = name;
    await log('place', tr('Saved landmark $name', 'نشان محفوظ کیا: $name'), subject: name);
    cues.confirm();
    await say(tr('Saved $name. To connect it to another place, stand here and say "record route to", followed by the other place.',
        '$name محفوظ ہو گیا۔ اسے کسی اور جگہ سے جوڑنے کے لیے یہیں کھڑے ہو کر "کچن تک راستہ ریکارڈ کرو" کی طرح دوسری جگہ کا نام لیں۔'));
    _updateStatus();
  }

  // ---- sensors ---------------------------------------------------------------

  void _startSensors() {
    _accSub ??= accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
      _gravity = [
        _gravity[0] * 0.8 + e.x * 0.2,
        _gravity[1] * 0.8 + e.y * 0.2,
        _gravity[2] * 0.8 + e.z * 0.2,
      ];
      if (_steps.add(e.x, e.y, e.z, DateTime.now().millisecondsSinceEpoch)) _onStep();
    });
    _magSub ??= magnetometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
      _mag = [e.x, e.y, e.z];
      final h = headingDegrees(_gravity[0], _gravity[1], _gravity[2], e.x, e.y, e.z);
      if (h != null) _heading.add(h);
      _onHeading();
    });
  }

  void _stopSensors() {
    _accSub?.cancel();
    _magSub?.cancel();
    _accSub = null;
    _magSub = null;
  }

  bool get hasCompass => _mag != null;

  void _onStep() {
    switch (state) {
      case PlacesState.recording:
        final h = heading;
        if (h == null) return;
        if (_recorder!.addStep(h)) cues.tick();
        _updateStatus();
        break;
      case PlacesState.guiding:
        final e = _guide!.onStep(heading);
        if (e != null) _instruct(e);
        break;
      case PlacesState.idle:
        break;
    }
  }

  void _onHeading() {
    if (state != PlacesState.guiding || _guide == null) return;
    final h = heading;
    if (h == null) return;
    final e = _guide!.onHeading(h);
    if (e != null) {
      _instruct(e);
      return;
    }
    // While waiting to turn, beep faster as the user faces the right way.
    final err = angleDiff(_guide!.targetHeading, h).abs();
    final now = DateTime.now();
    if (err < 90 && now.difference(_lastAlignBeep).inMilliseconds > 250 + err * 10) {
      _lastAlignBeep = now;
      if (_guide!.stepsRemainingInSegment == _guide!.route.segments[_guide!.segmentIndex].steps) {
        cues.beep(frequency: (1100 - err * 6).round(), durationMs: 40, volume: 0.5);
      }
    }
  }

  void _instruct(GuideEvent e) {
    _lastInstruction = e.message;
    status = e.message;
    if (e.kind == GuideEventKind.turn || e.kind == GuideEventKind.arrived) cues.confirm();
    say(e.message, mode: e.kind == GuideEventKind.progress ? SpeakMode.ifIdle : SpeakMode.interrupt);
    if (e.kind == GuideEventKind.arrived) {
      log('navigation', tr('Arrived at ${_guide!.route.to}', '${_guide!.route.to} پہنچے'), subject: _guide!.route.to);
      host.currentPlace = _guide!.route.to;
      _endNavigation();
    }
  }

  // ---- routes ------------------------------------------------------------------

  Future<void> startRecording(String? to) async {
    if (state != PlacesState.idle) {
      return say(tr('Already ${state == PlacesState.recording ? 'recording' : 'guiding'}. Double tap to stop first.',
          '${state == PlacesState.recording ? 'ریکارڈنگ' : 'رہنمائی'} پہلے سے جاری ہے۔ پہلے دو بار تھپتھپا کر روکیں۔'));
    }
    var from = host.currentPlace;
    final f = await CameraService.instance.nextFrame();
    if (f != null) {
      final m = await recognizePlace(f);
      if (m != null) from = m.entry.name;
    }
    if (from == null) {
      from = await host.ask(tr('Where are you starting from?', 'آپ کہاں سے شروع کر رہے ہیں؟'));
      if (from == null) return say(tr('I need a starting place.', 'مجھے شروع کی جگہ چاہیے۔'));
    }
    to ??= await host.ask(tr('Where are you walking to?', 'آپ کہاں جا رہے ہیں؟'));
    if (to == null) return say(tr('I need a destination.', 'مجھے منزل کا نام چاہیے۔'));
    _recordFrom = from.toLowerCase();
    _recordTo = to.toLowerCase().replaceFirst(RegExp(r'^(the|my) '), '');
    _recorder = RouteRecorder();
    _steps.reset();
    _startSensors();
    state = PlacesState.recording;
    cues.keepScreenOn(true);
    _updateStatus();
    await say(tr('Recording from $_recordFrom to $_recordTo. Hold the phone upright and walk normally. Tap when you arrive.',
        '$_recordFrom سے $_recordTo تک ریکارڈنگ شروع۔ فون سیدھا پکڑ کر عام رفتار سے چلیں۔ پہنچ کر تھپتھپائیں۔'));
  }

  Future<void> finishRecording() async {
    final segs = _recorder?.finish() ?? const <RouteSegment>[];
    state = PlacesState.idle;
    cues.keepScreenOn(false);
    if (_guide == null) _stopSensors();
    if (segs.isEmpty || segs.fold(0, (a, s) => a + s.steps) < 3) {
      await say(tr('I counted too few steps, so the route was not saved.', 'قدم بہت کم تھے، اس لیے راستہ محفوظ نہیں ہوا۔'));
      _updateStatus();
      return;
    }
    final route = SavedRoute(from: _recordFrom!, to: _recordTo!, segments: segs);
    await store.saveRoute(route);
    host.currentPlace = _recordTo;
    await log('navigation', tr('Recorded route from ${route.from} to ${route.to}: ${route.describe()}', '${route.from} سے ${route.to} تک راستہ ریکارڈ کیا: ${route.describe()}'));
    cues.confirm();
    final known = _landmarks.any((l) => l.name == _recordTo);
    await say(tr(
        'Saved route from ${route.from} to ${route.to}: ${route.describe()}. ${known ? '' : 'Double tap to save this spot as a landmark too.'}',
        '${route.from} سے ${route.to} تک راستہ محفوظ ہو گیا: ${route.describe()}۔ ${known ? '' : 'اس جگہ کو بھی نشان بنانے کے لیے دو بار تھپتھپائیں۔'}'));
    _updateStatus();
  }

  Future<void> navigateTo(String spoken) async {
    if (state != PlacesState.idle) await _endNavigation(speak: false);
    final routes = await store.routes();
    if (routes.isEmpty) {
      return say(tr('No routes are recorded yet. Stand at a place and say "record route to", followed by where you are going.',
          'ابھی کوئی راستہ ریکارڈ نہیں۔ کسی جگہ کھڑے ہو کر "کچن تک راستہ ریکارڈ کرو" کی طرح منزل کا نام لیں۔'));
    }
    final places = {
      for (final r in routes) ...[r.from, r.to]
    };
    final dest = matchName(spoken, places);
    if (dest == null) {
      return say(tr('I do not know a place called $spoken. Known places are ${joinSpoken(places.toList())}.',
          'مجھے $spoken نام کی جگہ معلوم نہیں۔ معلوم جگہیں: ${joinSpoken(places.toList())}۔'));
    }
    var from = host.currentPlace;
    final f = await CameraService.instance.nextFrame();
    if (f != null) {
      final m = await recognizePlace(f);
      if (m != null) from = m.entry.name;
    }
    from ??= await host.ask(tr('Where are you now?', 'آپ ابھی کہاں ہیں؟'));
    final start = from == null ? null : matchName(from, places);
    if (start == null) {
      return say(tr('I need to know where you are starting. Try standing at a saved landmark.', 'مجھے شروع کی جگہ معلوم ہونی چاہیے۔ کسی محفوظ نشان پر کھڑے ہو کر کوشش کریں۔'));
    }
    final route = findRoute(routes, start, dest);
    if (route == null) return say(tr('I do not have a route from $start to $dest yet.', 'ابھی $start سے $dest تک کوئی راستہ محفوظ نہیں۔'));
    _guide = RouteGuide(route);
    _steps.reset();
    _startSensors();
    state = PlacesState.guiding;
    cues.keepScreenOn(true);
    await Future.delayed(const Duration(milliseconds: 300)); // let the compass settle
    final e = _guide!.start(heading);
    _lastInstruction = e.message;
    status = e.message;
    await log('navigation', tr('Started guidance from $start to $dest', '$start سے $dest تک رہنمائی شروع کی'), subject: dest);
    await say(e.message);
  }

  Future<void> _endNavigation({bool speak = true}) async {
    final wasGuiding = state == PlacesState.guiding;
    state = PlacesState.idle;
    _guide = null;
    _recorder = null;
    _stopSensors();
    cues.keepScreenOn(false);
    if (speak && wasGuiding) await say(tr('Navigation stopped.', 'رہنمائی بند کر دی۔'));
    _updateStatus();
  }

  // ---- gestures and commands -------------------------------------------------

  @override
  Future<void> onTap() async {
    switch (state) {
      case PlacesState.recording:
        return finishRecording();
      case PlacesState.guiding:
        return say(_lastInstruction.isEmpty ? tr('Keep walking.', 'چلتے رہیں۔') : _lastInstruction);
      case PlacesState.idle:
        return whereAmI();
    }
  }

  @override
  Future<void> onDoubleTap() async {
    switch (state) {
      case PlacesState.recording:
        state = PlacesState.idle;
        _recorder = null;
        _stopSensors();
        cues.keepScreenOn(false);
        _updateStatus();
        return say(tr('Recording cancelled.', 'ریکارڈنگ منسوخ۔'));
      case PlacesState.guiding:
        return _endNavigation();
      case PlacesState.idle:
        return saveLandmark(null);
    }
  }

  @override
  Future<bool> handle(Command c) async {
    switch (c.intent) {
      case VoiceIntent.whereAmI:
        await whereAmI();
        return true;
      case VoiceIntent.saveLandmark:
        await saveLandmark(c.arg);
        return true;
      case VoiceIntent.recordRoute:
        await startRecording(c.arg);
        return true;
      case VoiceIntent.navigateTo:
        await navigateTo(c.arg ?? '');
        return true;
      case VoiceIntent.stopNavigation:
        if (state == PlacesState.recording) {
          await finishRecording();
        } else {
          await _endNavigation();
        }
        return true;
      case VoiceIntent.listSaved:
        final routes = await store.routes();
        final places = {
          for (final l in _landmarks) l.name,
          for (final r in routes) ...[r.from, r.to]
        };
        await say(places.isEmpty
            ? tr('No places saved yet.', 'ابھی کوئی جگہ محفوظ نہیں۔')
            : tr('Known places: ${joinSpoken(places.toList())}. ${routes.length} routes recorded.',
                'معلوم جگہیں: ${joinSpoken(places.toList())}۔ ${routes.length} راستے ریکارڈ ہیں۔'));
        return true;
      default:
        return false;
    }
  }

  /// Navigation keeps running when the user switches to another mode, so
  /// obstacle alerts can be used during guidance.
  bool get isBusy => state != PlacesState.idle;
}
