import 'package:flutter/material.dart';

import '../../core/commands.dart';
import '../../core/i18n.dart';
import '../module.dart';
import 'call_controller.dart';
import 'call_platform.dart';
import 'contacts_service.dart';

/// Voice dialing. Incoming calls are handled app-wide by [CallController].
class CallsModule extends AssistModule {
  @override
  String get id => 'calls';
  @override
  String get title => tr('Calls', 'کالز');
  @override
  IconData get icon => Icons.call;
  @override
  Color get color => const Color(0xFF1E3A8A);
  @override
  String get hint => tr('Tap and say a contact name to call them. Double tap to call back the last person you called.',
      'کال کرنے کے لیے تھپتھپا کر رابطے کا نام بولیں۔ پچھلی کال والے شخص کو دوبارہ کال کرنے کے لیے دو بار تھپتھپائیں۔');
  @override
  String get help => tr(
      'Calls mode. Tap, then say the name of a contact; I will confirm before dialing. Calls use the speakerphone. Tap the screen during a call to hang up. '
          'When someone calls you, I let the phone ring briefly, then say who is calling; say answer or ignore, or tap anywhere to answer. '
          'From any mode you can also say "call" followed by a name. For incoming call announcements this app must be your default phone app; say "set up calls" to do that.',
      'کال موڈ۔ تھپتھپائیں، پھر رابطے کا نام بولیں؛ نمبر ملانے سے پہلے میں تصدیق کروں گا۔ کالیں اسپیکر پر ہوتی ہیں۔ کال کے دوران بند کرنے کے لیے اسکرین تھپتھپائیں۔ '
          'جب کوئی آپ کو کال کرے گا تو فون کچھ دیر بجنے کے بعد میں بتاؤں گا کہ کون ہے؛ "ہاں" یا "نہیں" کہیں، یا اٹھانے کے لیے کہیں بھی تھپتھپائیں۔ '
          'کسی بھی موڈ سے "احمد کو کال کرو" کہہ سکتے ہیں۔ آنے والی کال کی اطلاع کے لیے یہ ایپ فون کی بنیادی ایپ ہونی چاہیے؛ اس کے لیے "کال سیٹ اپ" کہیں۔');
  @override
  String get tapLabel => tr('Call a contact', 'رابطے کو کال کریں');
  @override
  String get doubleTapLabel => tr('Call back last person', 'پچھلے شخص کو کال کریں');

  @override
  bool get usesCamera => false;

  final calls = CallController.instance;

  String get _idle => tr('Tap to call someone', 'کال کرنے کے لیے تھپتھپائیں');

  @override
  Future<void> onEnter() async {
    status = _idle;
    ContactsService.instance.loadContacts();
  }

  @override
  Future<void> onTap() async {
    if (calls.state == CallState.listeningForName || calls.state == CallState.confirming) {
      return calls.cancelPending();
    }
    status = tr('Listening for a name…', 'نام سن رہا ہوں…');
    await calls.dialByVoice();
    status = _idle;
  }

  @override
  Future<void> onDoubleTap() async {
    final name = calls.lastDialedName, number = calls.lastDialedNumber;
    if (name == null || number == null) {
      return say(tr('You have not made a call with this app yet.', 'آپ نے ابھی اس ایپ سے کوئی کال نہیں کی۔'));
    }
    if (await host.confirm(tr('Call $name again?', '$name کو دوبارہ کال کروں؟'))) await calls.placeCall(name, number);
  }

  @override
  Future<bool> handle(Command c) async {
    if (c.intent == VoiceIntent.call) {
      await calls.dialByVoice(c.arg);
      return true;
    }
    final raw = normalizeUtterance(c.raw);
    if (raw.contains('set up calls') ||
        raw.contains('default phone') ||
        raw.contains('default dialer') ||
        raw.contains('کال سیٹ اپ') ||
        raw.contains('فون ایپ')) {
      await say(tr('I will open the Android setting. Choose this app as your phone app. A sighted helper may be needed for this one screen.',
          'میں اینڈرائیڈ کی سیٹنگ کھول رہا ہوں۔ اس ایپ کو فون کی بنیادی ایپ چنیں۔ اس ایک اسکرین کے لیے کسی دیکھنے والے کی مدد لینی پڑ سکتی ہے۔'));
      await CallPlatform.instance.requestPhoneAccountSetup();
      return true;
    }
    return false;
  }
}
