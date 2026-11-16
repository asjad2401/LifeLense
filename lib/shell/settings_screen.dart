import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/cues.dart';
import '../core/i18n.dart';
import '../core/settings.dart';
import '../core/speech/speaker.dart';
import '../modules/calls/call_platform.dart';
import 'app_controller.dart';
import 'theme.dart';

/// Preferences, mostly for a sighted helper setting the phone up. Every
/// option here can also be changed by voice.
class SettingsScreen extends StatefulWidget {
  final AppController controller;
  const SettingsScreen({super.key, required this.controller});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Settings get s => Settings.instance;
  bool? _defaultDialer;

  @override
  void initState() {
    super.initState();
    CallPlatform.instance.isDefaultDialer().then((v) {
      if (mounted) setState(() => _defaultDialer = v);
    });
  }

  Future<void> _save() async {
    await s.save();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Directionality(
      textDirection: L10n.isUrdu ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 56,
                child: Row(children: [
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: tr('Back', 'واپس'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(L10n.isUrdu ? Icons.chevron_right : Icons.chevron_left, size: 28, color: AppColors.text),
                  ),
                  Semantics(header: true, child: Text(tr('Settings', 'سیٹنگز'), style: appText(20, weight: FontWeight.w800))),
                ]),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    _Banner(
                      title: tr('Works fully offline', 'مکمل طور پر آف لائن'),
                      sub: tr('Camera, voice and data stay on this phone.', 'کیمرہ، آواز اور ڈیٹا اسی فون پر رہتے ہیں۔'),
                    ),
                    const SizedBox(height: 18),
                    _Section(title: tr('LANGUAGE', 'زبان'), children: [
                      _Row(
                        label: tr('App language', 'ایپ کی زبان'),
                        sub: tr('Speech, voice commands and screen text', 'آواز، حکم اور اسکرین کی تحریر'),
                        trailing: _Segmented(
                          urdu: L10n.isUrdu,
                          onChanged: (urdu) async {
                            await c.setLanguage(urdu ? AppLang.ur : AppLang.en);
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                      if (L10n.isUrdu && Speaker.instance.urduVoiceAvailable == false)
                        _Row(
                          label: tr('No Urdu voice found', 'اردو آواز نہیں ملی'),
                          sub: tr('Settings › Text-to-speech › Google › Install voice data › Urdu',
                              'سیٹنگز › ٹیکسٹ ٹو اسپیچ › گوگل › آواز ڈاؤن لوڈ کریں › اردو'),
                        ),
                    ]),
                    _Section(title: tr('SPEECH', 'آواز'), children: [
                      _Row(
                        label: tr('Speaking speed', 'بولنے کی رفتار'),
                        sub: '${(s.speechRate * 100).round()}%',
                        below: Slider(
                          value: s.speechRate,
                          min: 0.2,
                          max: 0.9,
                          divisions: 14,
                          label: '${(s.speechRate * 100).round()}%',
                          onChanged: (v) {
                            setState(() => s.speechRate = v);
                          },
                          onChangeEnd: (v) async {
                            await Speaker.instance.setRate(v);
                            await _save();
                            await Speaker.instance.speak(tr('This is how fast I speak.', 'میں اس رفتار سے بولوں گا۔'));
                          },
                        ),
                      ),
                      _Toggle(
                        label: tr('Full hints', 'پوری ہدایات'),
                        sub: tr('Explain each mode every time it opens', 'ہر بار موڈ کھلنے پر وضاحت کریں'),
                        value: s.verbose,
                        onChanged: (v) async {
                          s.verbose = v;
                          await _save();
                        },
                      ),
                    ]),
                    _Section(title: tr('ALERTS', 'اطلاعات'), children: [
                      _Toggle(
                        label: tr('Vibration', 'تھرتھراہٹ'),
                        sub: tr('Stronger when obstacles are closer', 'رکاوٹ قریب ہو تو زیادہ تیز'),
                        value: s.haptics,
                        onChanged: (v) async {
                          s.haptics = v;
                          Cues.instance.hapticsEnabled = v;
                          await _save();
                        },
                      ),
                      _Toggle(
                        label: tr('Shake for emergency', 'ہلانے پر ایمرجنسی'),
                        sub: tr('Shake hard three times to start an SOS', 'تین بار زور سے ہلانے پر ایس او ایس'),
                        value: s.shakeForSos,
                        onChanged: (v) async {
                          s.shakeForSos = v;
                          await _save();
                        },
                      ),
                      _Toggle(
                        label: tr('Clock directions', 'گھڑی کی سمتیں'),
                        sub: tr('"At 2 o\'clock" instead of "on your right"', '"دائیں" کی جگہ "2 بجے کی سمت"'),
                        value: s.useClockDirections,
                        onChanged: (v) async {
                          s.useClockDirections = v;
                          await _save();
                        },
                      ),
                    ]),
                    _Section(title: tr('OBSTACLE ALERTS', 'رکاوٹ'), children: [
                      _Row(
                        label: tr('Phone height', 'فون کی اونچائی'),
                        sub: tr('Height of the phone above the floor when you walk: ${s.cameraHeight.toStringAsFixed(2)} m. Used to judge distance.',
                            'چلتے وقت فون زمین سے کتنا اونچا ہے: ${s.cameraHeight.toStringAsFixed(2)} میٹر۔ فاصلہ جانچنے کے لیے۔'),
                        below: Slider(
                          value: s.cameraHeight,
                          min: 0.8,
                          max: 1.7,
                          divisions: 18,
                          label: '${s.cameraHeight.toStringAsFixed(2)} m',
                          onChanged: (v) => setState(() => s.cameraHeight = v),
                          onChangeEnd: (_) => _save(),
                        ),
                      ),
                    ]),
                    _Section(title: tr('SETUP', 'سیٹ اپ'), children: [
                      _Action(
                        label: tr('Default phone app', 'فون کی بنیادی ایپ'),
                        sub: _defaultDialer == true
                            ? tr('On: incoming calls are announced', 'آن: آنے والی کالیں بتائی جاتی ہیں')
                            : tr('Needed to announce and answer incoming calls by voice', 'آواز سے کال سننے اور اٹھانے کے لیے ضروری'),
                        icon: _defaultDialer == true ? Icons.check : Icons.call_outlined,
                        onTap: () async {
                          await CallPlatform.instance.requestPhoneAccountSetup();
                        },
                      ),
                      _Action(
                        label: tr('Floating button', 'تیرتا بٹن'),
                        sub: tr('A round button over other apps to reopen Life Lense', 'دوسری ایپس کے اوپر گول بٹن'),
                        icon: Icons.picture_in_picture_alt_outlined,
                        onTap: c.offerOverlayChip,
                      ),
                      _Action(
                        label: tr('Replay tutorial', 'تعارف دوبارہ سنیں'),
                        sub: tr('How the gestures and modes work', 'اشارے اور موڈ کیسے کام کرتے ہیں'),
                        icon: Icons.play_arrow_outlined,
                        onTap: c.tutorial,
                      ),
                      _Action(
                        label: tr('App permissions', 'ایپ کی اجازتیں'),
                        sub: tr('Open Android settings for Life Lense', 'لائف لینز کی اینڈرائیڈ سیٹنگز کھولیں'),
                        icon: Icons.open_in_new,
                        onTap: openAppSettings,
                      ),
                    ]),
                    _Section(title: tr('ABOUT', 'تعارف'), children: [
                      _Row(
                        label: tr('Life Lense 1.1', 'لائف لینز 1.1'),
                        sub: tr('Obstacle alerts are an aid, not a replacement for a cane or guide.',
                            'رکاوٹ کی اطلاع صرف مدد ہے، چھڑی یا ساتھی کا متبادل نہیں۔'),
                      ),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  final String title, sub;
  const _Banner({required this.title, required this.sub});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.accentDeep,
          borderRadius: BorderRadius.circular(AppRadii.card),
          border: Border.all(color: AppColors.accentSoft),
        ),
        child: Row(children: [
          Container(
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(3)),
            child: Text(tr('OFFLINE', 'آف لائن'), style: appText(11, weight: FontWeight.w800, color: AppColors.accentInk, height: 1.2)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: appText(15, weight: FontWeight.w700)),
              Text(sub, style: appText(12, color: AppColors.muted)),
            ]),
          ),
        ]),
      );
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      if (i > 0) rows.add(const Divider(height: 1, thickness: 1, color: AppColors.hairline));
      rows.add(children[i]);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          header: true,
          child: Text(title,
              style: appText(12, weight: FontWeight.w800, color: AppColors.muted).copyWith(letterSpacing: L10n.isUrdu ? 0 : 0.5)),
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: AppColors.panel,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Column(children: rows),
        ),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String? sub;
  final Widget? trailing;
  final Widget? below;
  const _Row({required this.label, this.sub, this.trailing, this.below});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: appText(14, weight: FontWeight.w600)),
                if (sub != null) Text(sub!, style: appText(12, color: AppColors.muted)),
              ]),
            ),
            if (trailing != null) trailing!,
          ]),
          if (below != null) below!,
        ]),
      );
}

class _Toggle extends StatelessWidget {
  final String label, sub;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _Toggle({required this.label, required this.sub, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: _Row(
          label: label,
          sub: sub,
          trailing: Switch(value: value, onChanged: onChanged),
        ),
      );
}

class _Action extends StatelessWidget {
  final String label, sub;
  final IconData icon;
  final VoidCallback onTap;
  const _Action({required this.label, required this.sub, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: _Row(label: label, sub: sub, trailing: Icon(icon, color: AppColors.link, size: 22)),
        ),
      );
}

class _Segmented extends StatelessWidget {
  final bool urdu;
  final ValueChanged<bool> onChanged;
  const _Segmented({required this.urdu, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget seg(String text, bool on, bool isUrdu) => Semantics(
          button: true,
          selected: on,
          label: isUrdu ? 'Urdu' : 'English',
          excludeSemantics: true,
          child: GestureDetector(
            onTap: () => onChanged(isUrdu),
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? AppColors.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadii.chip),
              ),
              child: Text(text,
                  style: TextStyle(
                    fontFamily: isUrdu ? 'NotoNastaliqUrdu' : 'Figtree',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: on ? AppColors.accentInk : AppColors.textSoft,
                    height: isUrdu ? 1.5 : 1.2,
                  )),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(AppRadii.button)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(mainAxisSize: MainAxisSize.min, children: [seg('English', !urdu, false), seg('اردو', urdu, true)]),
      ),
    );
  }
}
