import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/commands.dart';
import '../core/i18n.dart';
import '../core/vision/detection.dart';
import 'calls/call_controller.dart';
import 'calls/contacts_service.dart';
import 'module.dart';

class EmergencyContact {
  final String name;
  final String number;
  const EmergencyContact(this.name, this.number);
  Map<String, String> toJson() => {'name': name, 'number': number};
}

/// Medical and contact details kept on the phone for emergencies.
class EmergencyProfile {
  String name = '';
  String bloodGroup = '';
  String conditions = '';
  String allergies = '';
  String medications = '';
  String notes = '';
  List<EmergencyContact> contacts = [];

  bool get isEmpty =>
      name.isEmpty &&
      bloodGroup.isEmpty &&
      conditions.isEmpty &&
      allergies.isEmpty &&
      medications.isEmpty &&
      notes.isEmpty;

  Map<String, dynamic> toJson() => {
        'name': name,
        'blood': bloodGroup,
        'conditions': conditions,
        'allergies': allergies,
        'meds': medications,
        'notes': notes,
        'contacts': contacts.map((c) => c.toJson()).toList(),
      };

  static EmergencyProfile fromJson(Map<String, dynamic> m) => EmergencyProfile()
    ..name = m['name'] as String? ?? ''
    ..bloodGroup = m['blood'] as String? ?? ''
    ..conditions = m['conditions'] as String? ?? ''
    ..allergies = m['allergies'] as String? ?? ''
    ..medications = m['meds'] as String? ?? ''
    ..notes = m['notes'] as String? ?? ''
    ..contacts = ((m['contacts'] as List?) ?? [])
        .map((c) => EmergencyContact((c as Map)['name'] as String, c['number'] as String))
        .toList();

  /// Spoken / displayed summary for first responders.
  String summary() {
    final p = <String>[];
    final dot = tr('.', '۔');
    if (name.isNotEmpty) p.add('${tr('Name', 'نام')}: $name$dot');
    p.add(tr('I am blind or visually impaired.', 'میں نابینا یا کم بینا ہوں۔'));
    if (bloodGroup.isNotEmpty) p.add('${tr('Blood group', 'خون کا گروپ')}: $bloodGroup$dot');
    if (conditions.isNotEmpty) p.add('${tr('Medical conditions', 'بیماریاں')}: $conditions$dot');
    if (allergies.isNotEmpty) p.add('${tr('Allergies', 'الرجی')}: $allergies$dot');
    if (medications.isNotEmpty) p.add('${tr('Medications', 'دوائیں')}: $medications$dot');
    if (notes.isNotEmpty) p.add('${tr('Notes', 'دیگر معلومات')}: $notes$dot');
    if (contacts.isNotEmpty) {
      p.add('${tr('Emergency contacts', 'ہنگامی رابطے')}: ${joinSpoken(contacts.map((c) => '${c.name}، ${c.number}'.replaceAll('، ', tr(', ', '، '))).toList())}$dot');
    }
    return p.join(' ');
  }
}

/// Builds the SOS text message.
String sosMessage(EmergencyProfile p, {double? lat, double? lng, double? accuracyM, DateTime? at}) {
  final t = at ?? DateTime.now();
  final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  final link = lat != null && lng != null
      ? 'https://maps.google.com/?q=${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}'
      : null;
  if (L10n.isUrdu) {
    // Urdu for the family, with the map link left in Latin so it opens.
    final b = StringBuffer('ایمرجنسی: ${p.name.isEmpty ? 'مجھے' : '${p.name} کو'} مدد کی ضرورت ہے۔ ');
    if (link != null) {
      b.write('لوکیشن: $link');
      if (accuracyM != null) b.write(' (تقریباً ${accuracyM.round()} میٹر)');
      b.write('۔ ');
    } else {
      b.write('لوکیشن دستیاب نہیں۔ ');
    }
    if (p.bloodGroup.isNotEmpty) b.write('خون کا گروپ ${p.bloodGroup}۔ ');
    if (p.conditions.isNotEmpty) b.write('بیماریاں: ${p.conditions}۔ ');
    b.write('$hm بجے لائف لینز سے بھیجا گیا۔');
    return b.toString();
  }
  final who = p.name.isEmpty ? 'I' : p.name;
  final b = StringBuffer('EMERGENCY: $who need${p.name.isEmpty ? '' : 's'} help. ');
  if (link != null) {
    b.write('Location: $link');
    if (accuracyM != null) b.write(' (within about ${accuracyM.round()} m)');
    b.write('. ');
  } else {
    b.write('Location unavailable. ');
  }
  if (p.bloodGroup.isNotEmpty) b.write('Blood group ${p.bloodGroup}. ');
  if (p.conditions.isNotEmpty) b.write('Conditions: ${p.conditions}. ');
  b.write('Sent $hm by Life Lense.');
  return b.toString();
}

/// SOS alerts (SMS with GPS location + phone call, no internet needed),
/// a loud alarm, and the medical information card.
class EmergencyModule extends AssistModule {
  @override
  String get id => 'emergency';
  @override
  String get title => tr('Emergency', 'ایمرجنسی');
  @override
  IconData get icon => Icons.emergency;
  @override
  Color get color => const Color(0xFF7F1D1D);
  @override
  String get hint => tr(
      'Tap to send an emergency alert to your contacts. Double tap to read your medical information. Say "set up emergency" to add contacts and details.',
      'اپنے رابطوں کو ہنگامی پیغام بھیجنے کے لیے تھپتھپائیں۔ طبی معلومات سننے کے لیے دو بار تھپتھپائیں۔ رابطے اور تفصیلات شامل کرنے کے لیے "ایمرجنسی سیٹ اپ" کہیں۔');
  @override
  String get help => tr(
      'Emergency mode. Tap to start an SOS: after a 5 second countdown, which you can cancel by tapping, I send a text message with your GPS location to your emergency contacts and then call the first one. This works without internet; it needs mobile signal. '
          'You can also say "emergency" or "help me" from any mode, or shake the phone hard three times. '
          'Double tap to read your medical information aloud for a helper; it is also shown in large text. Say "alarm" to sound a loud alarm. '
          'Say "add emergency contact" or "set up medical information" to fill in your details.',
      'ایمرجنسی موڈ۔ مدد کا پیغام بھیجنے کے لیے تھپتھپائیں: 5 سیکنڈ کی گنتی کے بعد، جسے تھپتھپا کر روکا جا سکتا ہے، میں آپ کے ہنگامی رابطوں کو آپ کی جی پی ایس لوکیشن کے ساتھ ایس ایم ایس بھیجوں گا اور پھر پہلے رابطے کو کال کروں گا۔ اس کے لیے انٹرنیٹ نہیں، صرف موبائل سگنل چاہیے۔ '
          'کسی بھی موڈ سے "بچاؤ" یا "ایمرجنسی" کہہ سکتے ہیں، یا فون کو تین بار زور سے ہلا سکتے ہیں۔ '
          'مددگار کے لیے طبی معلومات سنانے کے لیے دو بار تھپتھپائیں؛ یہ بڑے حروف میں اسکرین پر بھی نظر آتی ہیں۔ تیز الارم کے لیے "الارم" کہیں۔ '
          'تفصیلات بھرنے کے لیے "ہنگامی رابطہ شامل کرو" یا "ایمرجنسی سیٹ اپ" کہیں۔');
  @override
  String get tapLabel => _countdown != null ? tr('Cancel SOS', 'ایس او ایس منسوخ کریں') : tr('Send SOS', 'ایس او ایس بھیجیں');
  @override
  String get doubleTapLabel => tr('Read medical information', 'طبی معلومات سنیں');

  @override
  bool get usesCamera => false;

  static const _device = MethodChannel('vision_assist/device');

  EmergencyProfile profile = EmergencyProfile();
  Timer? _countdown;
  bool _alarm = false;

  Future<void> load() async {
    final m = await store.getJson('emergency');
    if (m != null) profile = EmergencyProfile.fromJson(m);
  }

  Future<void> _save() => store.setJson('emergency', profile.toJson());

  @override
  Future<void> onEnter() async {
    await load();
    status = profile.isEmpty && profile.contacts.isEmpty
        ? tr('No emergency details yet. Say "set up emergency".', 'ابھی کوئی ہنگامی تفصیل نہیں۔ "ایمرجنسی سیٹ اپ" کہیں۔')
        : profile.summary();
  }

  @override
  Future<void> onExit() async {
    _alarm = false;
  }

  @override
  Future<void> onTap() async {
    if (_alarm) {
      _alarm = false;
      return say(tr('Alarm off.', 'الارم بند۔'));
    }
    if (_countdown != null) return cancelSos();
    await startSos();
  }

  /// Starts the cancellable countdown. Can be called from any mode.
  Future<void> startSos() async {
    if (_countdown != null) return;
    await load();
    if (profile.contacts.isEmpty) {
      await say(tr('No emergency contacts are set. I will call Rescue 1122 instead. Tap to cancel.',
          'کوئی ہنگامی رابطہ محفوظ نہیں۔ میں ریسکیو 1122 کو کال کروں گا۔ روکنے کے لیے تھپتھپائیں۔'));
    }
    int left = 5;
    status = _countText(left);
    cues.error();
    await say(tr('Sending emergency alert in 5 seconds. Tap the screen to cancel.', '5 سیکنڈ میں ہنگامی پیغام جائے گا۔ روکنے کے لیے اسکرین تھپتھپائیں۔'));
    _countdown = Timer.periodic(const Duration(seconds: 1), (t) async {
      left--;
      if (left > 0) {
        status = _countText(left);
        cues.beep(frequency: 1000, durationMs: 150, volume: 1);
        return;
      }
      t.cancel();
      _countdown = null;
      await _sendSos();
    });
  }

  Future<void> cancelSos() async {
    _countdown?.cancel();
    _countdown = null;
    status = tr('SOS cancelled', 'ایس او ایس منسوخ');
    await say(tr('Emergency alert cancelled.', 'ہنگامی پیغام منسوخ کر دیا۔'));
  }

  bool get countingDown => _countdown != null;

  String _countText(int left) => tr('SOS in $left… tap to cancel', '$left سیکنڈ میں ایس او ایس… روکنے کے لیے تھپتھپائیں');

  Future<void> _sendSos() async {
    status = tr('Sending SOS…', 'ایس او ایس بھیج رہا ہوں…');
    await say(tr('Sending alert.', 'پیغام بھیج رہا ہوں۔'));
    double? lat, lng, acc;
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm != LocationPermission.denied && perm != LocationPermission.deniedForever) {
        Position? pos;
        try {
          pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)),
          );
        } catch (_) {
          pos = await Geolocator.getLastKnownPosition();
        }
        if (pos != null) {
          lat = pos.latitude;
          lng = pos.longitude;
          acc = pos.accuracy;
        }
      }
    } catch (_) {}
    final msg = sosMessage(profile, lat: lat, lng: lng, accuracyM: acc);
    int sent = 0;
    if (profile.contacts.isNotEmpty && await Permission.sms.request().isGranted) {
      for (final c in profile.contacts) {
        try {
          await _device.invokeMethod('sendSms', {'number': c.number, 'text': msg});
          sent++;
        } catch (_) {}
      }
    }
    await log('emergency', tr('SOS sent to $sent contacts${lat != null ? ' with location' : ' without location'}',
        'ایس او ایس $sent رابطوں کو بھیجا${lat != null ? '، لوکیشن کے ساتھ' : '، لوکیشن کے بغیر'}'));
    final first = profile.contacts.isNotEmpty ? profile.contacts.first : EmergencyContact(tr('Rescue 1122', 'ریسکیو 1122'), '1122');
    status = tr('SOS sent to $sent. Calling ${first.name}.', 'ایس او ایس $sent کو بھیجا۔ ${first.name} کو کال کر رہا ہوں۔');
    await say(tr('${sent > 0 ? 'Alert sent to $sent ${sent == 1 ? 'contact' : 'contacts'}. ' : ''}Calling ${first.name}.',
        '${sent > 0 ? 'پیغام $sent رابطوں کو بھیج دیا۔ ' : ''}${first.name} کو کال کر رہا ہوں۔'));
    await CallController.instance.placeCall(first.name, first.number);
  }

  @override
  Future<void> onDoubleTap() async {
    await load();
    if (profile.isEmpty) {
      return say(tr('No medical information saved. Say "set up medical information" to add it.', 'کوئی طبی معلومات محفوظ نہیں۔ شامل کرنے کے لیے "ایمرجنسی سیٹ اپ" کہیں۔'));
    }
    status = profile.summary();
    await say(profile.summary());
  }

  Future<void> addContact() async {
    final heard = await host.ask(tr('Say the name of the contact to add.', 'جس رابطے کو شامل کرنا ہے اس کا نام بولیں۔'));
    if (heard == null) return say(tr('I did not hear a name.', 'نام سنائی نہیں دیا۔'));
    final m = await ContactsService.instance.findBestMatchAsync(heard);
    if (m == null) return say(tr('I could not find $heard in your contacts.', '$heard آپ کے رابطوں میں نہیں ملا۔'));
    if (!await host.confirm(tr('Add ${m.displayName} as an emergency contact?', '${m.displayName} کو ہنگامی رابطہ بنا دوں؟'))) {
      return say(tr('Not added.', 'شامل نہیں کیا۔'));
    }
    profile.contacts.removeWhere((c) => c.number == m.phoneNumber);
    profile.contacts.add(EmergencyContact(m.displayName, m.phoneNumber));
    await _save();
    await say(tr(
        'Added ${m.displayName}. You have ${profile.contacts.length} emergency ${profile.contacts.length == 1 ? 'contact' : 'contacts'}.',
        '${m.displayName} شامل ہو گئے۔ آپ کے ${profile.contacts.length} ہنگامی رابطے ہیں۔'));
  }

  Future<void> setupMedical() async {
    Future<String?> field(String prompt, String current) async {
      final ans = await host.ask(current.isEmpty
          ? tr('$prompt Say skip to leave it empty.', '$prompt خالی چھوڑنے کے لیے "آگے" کہیں۔')
          : tr('$prompt Currently: $current. Say skip to keep it.', '$prompt ابھی: $current۔ یہی رکھنے کے لیے "آگے" کہیں۔'));
      if (ans == null ||
          RegExp(r'^\s*(skip|next|keep|none|آگے|اگلا|چھوڑو|کوئی نہیں|نہیں)\s*$', caseSensitive: false).hasMatch(normalizeUrdu(ans))) {
        return null;
      }
      return ans.trim();
    }

    profile.name = await field(tr('What is your full name?', 'آپ کا پورا نام کیا ہے؟'), profile.name) ?? profile.name;
    profile.bloodGroup =
        await field(tr('What is your blood group?', 'آپ کا خون کا گروپ کیا ہے؟'), profile.bloodGroup) ?? profile.bloodGroup;
    profile.conditions =
        await field(tr('Any medical conditions?', 'کوئی بیماری؟'), profile.conditions) ?? profile.conditions;
    profile.allergies = await field(tr('Any allergies?', 'کوئی الرجی؟'), profile.allergies) ?? profile.allergies;
    profile.medications =
        await field(tr('Any regular medications?', 'کوئی دوائی جو باقاعدگی سے لیتے ہوں؟'), profile.medications) ?? profile.medications;
    profile.notes = await field(tr('Anything else a helper should know, such as your home address?', 'مددگار کو کچھ اور بتانا ہو، جیسے گھر کا پتہ؟'),
            profile.notes) ??
        profile.notes;
    await _save();
    status = profile.summary();
    await say(tr('Saved. ${profile.contacts.isEmpty ? 'Now say "add emergency contact".' : ''}',
        'محفوظ ہو گیا۔ ${profile.contacts.isEmpty ? 'اب "ہنگامی رابطہ شامل کرو" کہیں۔' : ''}'));
  }

  Future<void> toggleAlarm() async {
    _alarm = !_alarm;
    if (!_alarm) return say(tr('Alarm off.', 'الارم بند۔'));
    await say(tr('Alarm on. Tap to stop.', 'الارم چالو۔ بند کرنے کے لیے تھپتھپائیں۔'));
    while (_alarm && active) {
      await cues.beep(frequency: 2000, durationMs: 300, volume: 1);
      await Future.delayed(const Duration(milliseconds: 120));
      await cues.beep(frequency: 1400, durationMs: 300, volume: 1);
      await Future.delayed(const Duration(milliseconds: 120));
    }
  }

  @override
  Future<bool> handle(Command c) async {
    final raw = normalizeUtterance(c.raw);
    if (raw.contains('alarm') || raw.contains('siren') || raw.contains('الارم') || raw.contains('سائرن')) {
      await toggleAlarm();
      return true;
    }
    if (raw.contains('emergency contact') || raw.contains('add contact') || raw.contains('ہنگامی رابطہ') || raw.contains('رابطہ شامل')) {
      await addContact();
      return true;
    }
    if (raw.contains('set up') ||
        raw.contains('setup') ||
        raw.contains('سیٹ اپ') ||
        raw.contains('edit medical') ||
        raw.contains('medical information') && raw.contains('set')) {
      await setupMedical();
      if (profile.contacts.isEmpty) await addContact();
      return true;
    }
    switch (c.intent) {
      case VoiceIntent.emergency:
        await startSos();
        return true;
      case VoiceIntent.medicalInfo:
        await onDoubleTap();
        return true;
      case VoiceIntent.cancel:
      case VoiceIntent.no:
      case VoiceIntent.stop:
        if (_countdown != null) {
          await cancelSos();
          return true;
        }
        if (_alarm) {
          _alarm = false;
          return true;
        }
        return false;
      default:
        return false;
    }
  }
}
