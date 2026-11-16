import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../core/camera/camera_service.dart';
import '../core/i18n.dart';
import '../core/vision/frame.dart';
import '../core/vision/labels_ur.dart';
import '../modules/calls/call_controller.dart';
import '../modules/currency_module.dart';
import '../modules/explore_module.dart';
import '../modules/module.dart';
import '../modules/obstacle_module.dart';
import '../modules/people_module.dart';
import 'app_controller.dart';
import 'settings_screen.dart';
import 'setup_screen.dart';
import 'theme.dart';

/// The single full-screen surface. Gestures work anywhere:
///   swipe left/right  – change mode
///   tap / double tap  – the mode's two main actions
///   long press        – voice command
///   swipe up / down   – repeat / stop speech
/// The same actions are also on large buttons at the bottom for low-vision
/// users and sighted helpers; with TalkBack on, extra mode buttons appear
/// because the screen reader consumes raw gestures.
class HomeScreen extends StatefulWidget {
  final AppController controller;
  const HomeScreen({super.key, required this.controller});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  AppController get c => widget.controller;
  AssistModule? _listening;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c.addListener(_onChange);
    CallController.instance.addListener(_onChange);
    CameraService.instance.addListener(_onChange);
    c.start();
  }

  void _onChange() {
    if (_listening != c.active) {
      _listening?.removeListener(_onChange);
      _listening = c.active..addListener(_onChange);
    }
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) c.onPaused();
    if (state == AppLifecycleState.resumed) c.onResumed();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_onChange);
    CallController.instance.removeListener(_onChange);
    CameraService.instance.removeListener(_onChange);
    _listening?.removeListener(_onChange);
    super.dispose();
  }

  void _onPanEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond;
    if (v.distance < 300) return;
    if (v.dx.abs() > v.dy.abs()) {
      v.dx < 0 ? c.next() : c.previous();
    } else {
      v.dy < 0 ? c.onSwipeUp() : c.onSwipeDown();
    }
  }

  void _openSettings() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(controller: c)));
  }

  @override
  Widget build(BuildContext context) {
    switch (c.phase) {
      case AppPhase.loading:
        return const Scaffold(backgroundColor: AppColors.bg, body: Center(child: AppMark(size: 64)));
      case AppPhase.language:
        return LanguageScreen(controller: c);
      case AppPhase.permissions:
        return PermissionScreen(controller: c);
      case AppPhase.ready:
        break;
    }
    final calls = CallController.instance;
    if (calls.takesOverScreen) return _CallOverlay(calls: calls);
    final m = c.active;
    final a11y = MediaQuery.of(context).accessibleNavigation;
    final emergency = m.id == 'emergency';
    return Directionality(
      textDirection: L10n.isUrdu ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: c.onTap,
          onDoubleTap: c.onDoubleTap,
          onLongPress: c.voiceCommand,
          onPanEnd: _onPanEnd,
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TopBar(controller: c, onSettings: _openSettings),
                _ModeStrip(controller: c),
                const SizedBox(height: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _Viewfinder(controller: c),
                  ),
                ),
                const SizedBox(height: 12),
                _StatusBlock(controller: c, emergency: emergency),
                _ControlsPanel(controller: c, a11y: a11y, emergency: emergency),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final AppController controller;
  final VoidCallback onSettings;
  const _TopBar({required this.controller, required this.onSettings});

  @override
  Widget build(BuildContext context) {
    final m = controller.active;
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 6, 0),
        child: Row(
          children: [
            const AppMark(size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                header: true,
                label: tr('${m.title} mode, ${controller.index + 1} of ${controller.modules.length}',
                    '${m.title} موڈ، ${controller.modules.length} میں سے ${controller.index + 1}'),
                excludeSemantics: true,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Life Lense', 'لائف لینز'), style: appText(15, weight: FontWeight.w700, height: 1.2)),
                    Text(
                      tr('Offline · Mode ${controller.index + 1} of ${controller.modules.length}',
                          'آف لائن · موڈ ${controller.index + 1} / ${controller.modules.length}'),
                      style: appText(12, color: AppColors.muted, height: 1.3),
                    ),
                  ],
                ),
              ),
            ),
            _LangChip(controller: controller),
            const SizedBox(width: 4),
            IconButton(
              tooltip: tr('Settings', 'سیٹنگز'),
              onPressed: onSettings,
              icon: const Icon(Icons.tune, color: AppColors.text),
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.card)),
                backgroundColor: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LangChip extends StatelessWidget {
  final AppController controller;
  const _LangChip({required this.controller});

  @override
  Widget build(BuildContext context) {
    final toUrdu = !L10n.isUrdu;
    return Semantics(
      button: true,
      label: toUrdu ? 'Switch to Urdu' : 'انگریزی میں بدلیں',
      excludeSemantics: true,
      child: TextButton(
        onPressed: () => controller.setLanguage(toUrdu ? AppLang.ur : AppLang.en),
        style: TextButton.styleFrom(
          minimumSize: const Size(56, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.chip),
            side: const BorderSide(color: AppColors.border),
          ),
        ),
        child: Text(
          toUrdu ? 'اردو' : 'EN',
          style: TextStyle(
            fontFamily: toUrdu ? 'NotoNastaliqUrdu' : 'Figtree',
            fontSize: toUrdu ? 15 : 14,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
            height: toUrdu ? 1.5 : 1.2,
          ),
        ),
      ),
    );
  }
}

/// Horizontally scrolling chips, one per mode; the active one is filled.
class _ModeStrip extends StatefulWidget {
  final AppController controller;
  const _ModeStrip({required this.controller});

  @override
  State<_ModeStrip> createState() => _ModeStripState();
}

class _ModeStripState extends State<_ModeStrip> {
  final _scroll = ScrollController();
  final _keys = <GlobalKey>[];
  int _shown = -1;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _reveal() {
    final i = widget.controller.index;
    if (i == _shown || i >= _keys.length) return;
    final first = _shown < 0;
    _shown = i;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[i].currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx,
            alignment: 0.5, duration: first ? Duration.zero : const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Widget _chip(AppController c, int i) {
    final m = c.modules[i];
    final on = i == c.index;
    final danger = m.id == 'emergency';
    final fill = danger ? AppColors.danger : AppColors.accent;
    final ink = danger ? AppColors.dangerInk : AppColors.accentInk;
    return GestureDetector(
      key: _keys[i],
      onTap: () => c.switchTo(i),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: on ? fill : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadii.chip),
          border: Border.all(color: on ? fill : AppColors.border),
        ),
        child: Row(children: [
          Icon(m.icon, size: 17, color: on ? ink : AppColors.textSoft),
          const SizedBox(width: 6),
          Text(m.title, style: appText(13, weight: FontWeight.w700, color: on ? ink : AppColors.textSoft, height: 1.2)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    while (_keys.length < c.modules.length) {
      _keys.add(GlobalKey());
    }
    _reveal();
    return ExcludeSemantics(
      child: SizedBox(
        height: 40,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            for (int i = 0; i < c.modules.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              _chip(c, i),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Camera preview (or a quiet tile for non-camera modes) with what the
/// models see drawn on top, so a sighted helper can check the app.
class _Viewfinder extends StatelessWidget {
  final AppController controller;
  const _Viewfinder({required this.controller});

  @override
  Widget build(BuildContext context) {
    final m = controller.active;
    final listening = controller.listeningForCommand;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.card),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: m.usesCamera ? AppColors.viewfinder : AppColors.panel),
            if (m.usesCamera) const _Preview(),
            if (m.usesCamera) _Overlay(module: m),
            if (!m.usesCamera) _ModeTile(module: m),
            PositionedDirectional(
              start: 10,
              top: 10,
              child: _Pill(
                icon: m.usesCamera ? Icons.photo_camera_outlined : m.icon,
                label: m.usesCamera ? tr('Camera', 'کیمرہ') : m.title,
              ),
            ),
            if (_torchOn)
              PositionedDirectional(
                end: 10,
                top: 10,
                child: _Pill(icon: Icons.flashlight_on_outlined, label: tr('Light on', 'ٹارچ آن')),
              ),
            if (listening) const _ListeningBanner(),
          ],
        ),
      ),
    );
  }

  bool get _torchOn => CameraService.instance.torchOn;
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  const _Pill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(AppRadii.chip)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: AppColors.text),
          const SizedBox(width: 6),
          Text(label, style: appText(12, weight: FontWeight.w600, height: 1.2)),
        ]),
      );
}

class _ModeTile extends StatelessWidget {
  final AssistModule module;
  const _ModeTile({required this.module});

  @override
  Widget build(BuildContext context) {
    final danger = module.id == 'emergency';
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 112,
          height: 112,
          decoration: BoxDecoration(
            color: danger ? AppColors.dangerSoft : AppColors.accentSoft,
            borderRadius: BorderRadius.circular(AppRadii.fab * 2),
          ),
          child: Icon(module.icon, size: 56, color: danger ? AppColors.danger : AppColors.accent),
        ),
        const SizedBox(height: 14),
        Text(module.title, style: appText(20, weight: FontWeight.w800)),
      ]),
    );
  }
}

class _ListeningBanner extends StatelessWidget {
  const _ListeningBanner();

  @override
  Widget build(BuildContext context) => Container(
        color: Colors.black.withValues(alpha: 0.55),
        alignment: Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(44)),
            child: const Icon(Icons.mic, size: 44, color: AppColors.accentInk),
          ),
          const SizedBox(height: 14),
          Text(tr('Listening…', 'سن رہا ہوں…'), style: appText(22, weight: FontWeight.w800)),
        ]),
      );
}

class _Preview extends StatelessWidget {
  const _Preview();

  // Listens to the camera itself: as a const child, this widget is skipped
  // when the parent rebuilds, so it would otherwise stay black if it was
  // first built before the camera finished initialising.
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CameraService.instance,
      builder: (context, _) {
        final ctl = CameraService.instance.controller;
        if (ctl == null || !ctl.value.isInitialized) {
          return Center(child: Text(tr('Starting camera…', 'کیمرہ شروع ہو رہا ہے…'), style: appText(14, color: AppColors.muted)));
        }
        return FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: ctl.value.previewSize?.height ?? 720,
            height: ctl.value.previewSize?.width ?? 1280,
            child: CameraPreview(ctl),
          ),
        );
      },
    );
  }
}

/// A box to draw over the preview.
class _Mark {
  final NormRect box;
  final String label;
  final Color color;
  const _Mark(this.box, this.label, this.color);
}

class _Overlay extends StatelessWidget {
  final AssistModule module;
  const _Overlay({required this.module});

  List<_Mark> _marks() {
    final m = module;
    if (m is ObstacleModule) {
      return m.hazards.take(5).map((h) {
        final c = h.inPath && h.urgency > 0.6 ? AppColors.danger : (h.inPath ? AppColors.warn : AppColors.accent);
        final dist = h.meters == null ? '' : ' · ${h.meters!.toStringAsFixed(1)} m';
        return _Mark(h.detection.box, '${objectName(h.detection.label)}$dist', c);
      }).toList();
    }
    if (m is ExploreModule) {
      return m.lastDetections.take(8).map((d) => _Mark(d.box, objectName(d.label), AppColors.accent)).toList();
    }
    if (m is CurrencyModule) {
      return m.current.map((d) => _Mark(d.box, rupees(pkrValueSafe(d.label)), AppColors.accent)).toList();
    }
    if (m is PeopleModule) {
      return m.lastSeen.map((f) => _Mark(f.box, f.name ?? '?', f.name == null ? AppColors.muted : AppColors.accent)).toList();
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final marks = _marks();
    final ctl = CameraService.instance.controller;
    final ps = ctl?.value.previewSize;
    // Preview is shown upright (portrait): width/height swap.
    final aspect = ps == null ? 0.75 : ps.height / ps.width;
    return IgnorePointer(
      child: CustomPaint(painter: _MarksPainter(marks, aspect, L10n.isUrdu)),
    );
  }
}

int pkrValueSafe(String label) => int.tryParse(label.split('_').first) ?? 0;

class _MarksPainter extends CustomPainter {
  final List<_Mark> marks;
  final double imageAspect; // width / height
  final bool urdu;
  _MarksPainter(this.marks, this.imageAspect, this.urdu);

  @override
  void paint(Canvas canvas, Size size) {
    // Same geometry as BoxFit.cover.
    final viewAspect = size.width / size.height;
    double w, h;
    if (imageAspect > viewAspect) {
      h = size.height;
      w = h * imageAspect;
    } else {
      w = size.width;
      h = w / imageAspect;
    }
    final dx = (size.width - w) / 2, dy = (size.height - h) / 2;
    for (final m in marks) {
      final r = Rect.fromLTRB(dx + m.box.left * w, dy + m.box.top * h, dx + m.box.right * w, dy + m.box.bottom * h);
      final stroke = Paint()
        ..color = m.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3;
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(4)), stroke);
      final tp = TextPainter(
        text: TextSpan(
          text: m.label,
          style: TextStyle(
            fontFamily: urdu ? 'NotoNastaliqUrdu' : 'Figtree',
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF0E1A26),
            height: urdu ? 1.4 : 1.1,
          ),
        ),
        textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
      )..layout(maxWidth: size.width - 8);
      final top = (r.top - tp.height - 6).clamp(0.0, size.height - tp.height - 6);
      final left = r.left.clamp(0.0, size.width - tp.width - 10);
      final bg = Rect.fromLTWH(left, top, tp.width + 10, tp.height + 6);
      canvas.drawRRect(RRect.fromRectAndRadius(bg, const Radius.circular(3)), Paint()..color = m.color);
      tp.paint(canvas, Offset(left + 5, top + 3));
    }
  }

  @override
  bool shouldRepaint(_MarksPainter old) => true;
}

class _StatusBlock extends StatelessWidget {
  final AppController controller;
  final bool emergency;
  const _StatusBlock({required this.controller, required this.emergency});

  @override
  Widget build(BuildContext context) {
    final m = controller.active;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Text(
              L10n.isUrdu ? m.title : m.title.toUpperCase(),
              style: appText(12, weight: FontWeight.w800, color: emergency ? AppColors.danger : AppColors.accent, height: 1.3)
                  .copyWith(letterSpacing: L10n.isUrdu ? 0 : 0.6),
            ),
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: L10n.isUrdu ? 150 : 128),
            child: Semantics(
              liveRegion: true,
              child: SingleChildScrollView(
                child: Text(
                  m.status.isEmpty ? m.title : m.status,
                  style: appText(26, weight: FontWeight.w800, height: L10n.isUrdu ? 1.75 : 1.2),
                ),
              ),
            ),
          ),
          if (controller.caption.isNotEmpty && controller.caption != m.status) ...[
            const SizedBox(height: 8),
            ExcludeSemantics(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.volume_up_outlined, size: 16, color: AppColors.muted),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(controller.caption,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: appText(14, color: AppColors.muted, height: L10n.isUrdu ? 1.7 : 1.35)),
                ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}

class _ControlsPanel extends StatelessWidget {
  final AppController controller;
  final bool a11y;
  final bool emergency;
  const _ControlsPanel({required this.controller, required this.a11y, required this.emergency});

  @override
  Widget build(BuildContext context) {
    final m = controller.active;
    final bottom = MediaQuery.of(context).padding.bottom;
    final listening = controller.listeningForCommand;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.card)),
        border: Border(top: BorderSide(color: AppColors.hairline)),
      ),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: AppButton(
                  label: m.doubleTapLabel,
                  semanticsLabel: '${m.doubleTapLabel}. ${tr('Same as double tap', 'دو بار تھپتھپانے جیسا')}',
                  primary: false,
                  height: 56,
                  onPressed: controller.onDoubleTap,
                ),
              ),
              const SizedBox(width: 10),
              Semantics(
                button: true,
                label: tr('Voice command', 'آواز سے حکم'),
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: controller.voiceCommand,
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: listening ? AppColors.text : AppColors.accent,
                      borderRadius: BorderRadius.circular(AppRadii.fab),
                    ),
                    child: Icon(listening ? Icons.graphic_eq : Icons.mic_none, size: 30, color: AppColors.accentInk),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(
                  label: m.tapLabel,
                  semanticsLabel: '${m.tapLabel}. ${tr('Same as single tap', 'ایک بار تھپتھپانے جیسا')}',
                  danger: emergency,
                  height: 56,
                  onPressed: controller.onTap,
                ),
              ),
            ],
          ),
          if (a11y) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: AppButton(
                  label: tr('Previous mode', 'پچھلا موڈ'),
                  icon: Icons.chevron_left,
                  primary: false,
                  onPressed: () {
                    controller.previous();
                    SemanticsService.sendAnnouncement(View.of(context), tr('Previous mode', 'پچھلا موڈ'), TextDirection.ltr);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppButton(
                    label: tr('Repeat', 'دہرائیں'), icon: Icons.replay, primary: false, onPressed: controller.onSwipeUp),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppButton(
                  label: tr('Next mode', 'اگلا موڈ'),
                  icon: Icons.chevron_right,
                  primary: false,
                  onPressed: controller.next,
                ),
              ),
            ]),
          ] else ...[
            const SizedBox(height: 10),
            ExcludeSemantics(
              child: Text(
                tr('Tap anywhere · Double tap · Hold to talk · Swipe for modes',
                    'کہیں بھی تھپتھپائیں · دو بار · بولنے کے لیے دبائے رکھیں · موڈ کے لیے سوائپ'),
                textAlign: TextAlign.center,
                style: appText(12, color: AppColors.dim, height: L10n.isUrdu ? 1.6 : 1.3),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CallOverlay extends StatelessWidget {
  final CallController calls;
  const _CallOverlay({required this.calls});

  @override
  Widget build(BuildContext context) {
    final ringing = calls.state == CallState.incoming;
    final label = ringing
        ? tr('Incoming call from ${calls.target}. Tap anywhere to answer.', '${calls.target} کی کال۔ اٹھانے کے لیے کہیں بھی تھپتھپائیں۔')
        : tr('In call with ${calls.target}. Tap anywhere to hang up.', '${calls.target} سے بات ہو رہی ہے۔ بند کرنے کے لیے کہیں بھی تھپتھپائیں۔');
    final fill = ringing ? AppColors.accent : AppColors.danger;
    final ink = ringing ? AppColors.accentInk : AppColors.dangerInk;
    return Directionality(
      textDirection: L10n.isUrdu ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: Semantics(
          button: true,
          label: label,
          onTap: calls.onTakeoverTap,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: calls.onTakeoverTap,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                child: ExcludeSemantics(
                  child: Column(
                    children: [
                      Row(children: [
                        const AppMark(size: 24),
                        const SizedBox(width: 8),
                        Text(tr('Life Lense', 'لائف لینز'), style: appText(14, weight: FontWeight.w700)),
                      ]),
                      const Spacer(),
                      Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          color: ringing ? AppColors.accentSoft : AppColors.dangerSoft,
                          borderRadius: BorderRadius.circular(60),
                        ),
                        child: Icon(ringing ? Icons.ring_volume_outlined : Icons.call, size: 56, color: fill),
                      ),
                      const SizedBox(height: 28),
                      Text(ringing ? tr('INCOMING CALL', 'آنے والی کال') : tr('IN CALL', 'کال جاری ہے'),
                          style: appText(14, weight: FontWeight.w800, color: AppColors.muted)
                              .copyWith(letterSpacing: L10n.isUrdu ? 0 : 1.2)),
                      const SizedBox(height: 10),
                      Text(calls.target,
                          textAlign: TextAlign.center,
                          style: appText(40, weight: FontWeight.w800, height: L10n.isUrdu ? 1.6 : 1.1)),
                      const SizedBox(height: 14),
                      Text(
                        ringing
                            ? tr('Say "answer" or "ignore"', 'اٹھانے کے لیے "ہاں"، کاٹنے کے لیے "نہیں" کہیں')
                            : tr('Speaker is on', 'اسپیکر آن ہے'),
                        textAlign: TextAlign.center,
                        style: appText(17, color: AppColors.textSoft),
                      ),
                      const Spacer(),
                      Container(
                        height: 88,
                        width: double.infinity,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(AppRadii.fab)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(ringing ? Icons.call : Icons.call_end, color: ink, size: 30),
                          const SizedBox(width: 12),
                          Text(
                            ringing ? tr('Tap anywhere to answer', 'اٹھانے کے لیے کہیں بھی تھپتھپائیں') : tr('Tap anywhere to hang up', 'بند کرنے کے لیے کہیں بھی تھپتھپائیں'),
                            style: appText(18, weight: FontWeight.w800, color: ink),
                          ),
                        ]),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
