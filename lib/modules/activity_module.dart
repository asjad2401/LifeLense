import 'package:flutter/material.dart';

import '../core/commands.dart';
import '../core/i18n.dart';
import '../core/storage/store.dart';
import '../core/vision/detection.dart';
import 'module.dart';
import 'objects_module.dart' show timeAgo;

/// One-paragraph summary of a day's events.
String summarizeEvents(List<ActivityEvent> events, {String? period}) {
  period ??= tr('Today', 'آج');
  if (events.isEmpty) return tr('$period there is nothing in your activity log yet.', '$period آپ کی سرگرمی میں ابھی کچھ نہیں۔');
  final counts = <String, int>{};
  for (final e in events) {
    counts[e.kind] = (counts[e.kind] ?? 0) + 1;
  }
  final parts = <String>[];
  final ur = L10n.isUrdu;
  void add(String kind, String one, String many, String urdu) {
    final n = counts[kind];
    if (n == null) return;
    if (ur) {
      parts.add(urdu.replaceAll('#', '$n'));
    } else {
      parts.add(n == 1 ? one : many.replaceAll('#', '$n'));
    }
  }

  add('read', 'read one text', 'read # texts', '# بار لکھائی پڑھی');
  add('scene', 'described one scene', 'described # scenes', '# بار منظر بیان کیا');
  add('currency', 'identified one note', 'identified # notes', '# نوٹ پہچانے');
  add('call', 'made one call', 'made # calls', '# کالیں کیں');
  add('incoming', 'received one call', 'received # calls', '# کالیں آئیں');
  add('clothing', 'checked clothing once', 'checked clothing # times', '# بار کپڑے دیکھے');
  add('navigation', 'used navigation once', 'used navigation # times', '# بار رہنمائی لی');
  add('emergency', 'sent an emergency alert', 'sent # emergency alerts', '# ہنگامی پیغام بھیجے');
  // Sightings of saved people (not enrolments).
  final people = events
      .where((e) => e.kind == 'person' && !e.text.startsWith('Saved') && !e.text.startsWith('شخص محفوظ'))
      .map((e) => e.subject)
      .whereType<String>()
      .toSet();
  if (people.isNotEmpty) {
    parts.add(tr('met ${joinSpoken(people.map(_cap).toList())}', '${joinSpoken(people.map(_cap).toList())} سے ملے'));
  }
  final objects = events.where((e) => e.kind == 'sighting').map((e) => e.subject).whereType<String>().toSet();
  if (objects.isNotEmpty) {
    parts.add(tr('spotted your ${joinSpoken(objects.toList())}', 'آپ کی ${joinSpoken(objects.toList())} دیکھی'));
  }
  if (parts.isEmpty) return tr('$period you have ${events.length} log entries.', '$period کی ${events.length} اندراجات ہیں۔');
  return tr('$period you ${joinSpoken(parts)}.', '$period آپ نے ${joinSpoken(parts)}۔');
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Local activity log: everything the app recognized or did, stored only
/// on the phone, searchable by voice.
class ActivityModule extends AssistModule {
  @override
  String get id => 'activity';
  @override
  String get title => tr('Activity log', 'سرگرمی');
  @override
  IconData get icon => Icons.history;
  @override
  Color get color => const Color(0xFF3A3A3A);
  @override
  String get hint => tr('Tap to hear your latest activity. Double tap for a summary of today. You can ask "where did I leave my keys".',
      'تازہ سرگرمی سننے کے لیے تھپتھپائیں۔ آج کا خلاصہ سننے کے لیے دو بار تھپتھپائیں۔ آپ پوچھ سکتے ہیں "میں نے چابی کہاں رکھی"۔');
  @override
  String get help => tr(
      'The activity log keeps a private diary on this phone of what the app did: texts read, notes counted, people met, calls, places, and where your saved objects were last seen. '
          'Tap to hear the five latest entries; tap again for older ones. Double tap for a summary of today. Ask "where did I leave my wallet" or "what did I do today". '
          'Say "clear history" to delete everything. Entries older than 30 days are removed automatically.',
      'سرگرمی کا ریکارڈ اسی فون پر ایک نجی ڈائری رکھتا ہے: کیا پڑھا گیا، کتنے نوٹ گنے، کن لوگوں سے ملے، کالیں، جگہیں، اور آپ کی محفوظ چیزیں آخری بار کہاں دیکھی گئیں۔ '
          'تازہ پانچ اندراجات سننے کے لیے تھپتھپائیں؛ پرانی کے لیے دوبارہ تھپتھپائیں۔ آج کا خلاصہ سننے کے لیے دو بار تھپتھپائیں۔ پوچھیں "میں نے بٹوہ کہاں رکھا" یا "آج کیا کیا"۔ '
          'سب کچھ مٹانے کے لیے "ہسٹری صاف کرو" کہیں۔ 30 دن سے پرانے اندراج خود بخود ہٹ جاتے ہیں۔');
  @override
  String get tapLabel => tr('Latest activity', 'تازہ سرگرمی');
  @override
  String get doubleTapLabel => tr("Today's summary", 'آج کا خلاصہ');

  @override
  bool get usesCamera => false;

  int _page = 0;

  @override
  Future<void> onEnter() async {
    _page = 0;
    await store.pruneEvents(const Duration(days: 30));
    final today = await store.events(since: _startOfToday(), limit: 500);
    status = summarizeEvents(today);
  }

  DateTime _startOfToday() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  Future<void> onTap() async {
    final all = await store.events(limit: 5 * (_page + 1));
    final page = all.skip(5 * _page).toList();
    if (page.isEmpty) {
      final wasFirst = _page == 0;
      _page = 0;
      return say(wasFirst
          ? tr('The activity log is empty.', 'سرگرمی کا ریکارڈ خالی ہے۔')
          : tr('No older entries. Starting again from the latest.', 'مزید پرانے اندراج نہیں۔ دوبارہ تازہ سے شروع کر رہا ہوں۔'));
    }
    final now = DateTime.now();
    final lines = page.map((e) => '${timeAgo(e.time, now)}: ${e.text}${tr('.', '۔')}').join(' ');
    status = lines;
    _page++;
    await say(lines);
  }

  @override
  Future<void> onDoubleTap() async {
    final today = await store.events(since: _startOfToday(), limit: 500);
    final s = summarizeEvents(today);
    status = s;
    await say(s);
  }

  Future<void> whereLast(String what) async {
    final q = normalizeUtterance(what).replaceFirst(RegExp(r'^(my|the|میری|میرا|میرے|اپنی|اپنا) '), '');
    final events = await store.events(limit: 300);
    final subjects = events.map((e) => e.subject).whereType<String>().toSet();
    final name = matchName(q, subjects);
    if (name == null) return say(tr('I have no record of $q.', 'میرے پاس $q کا کوئی ریکارڈ نہیں۔'));
    final e = events.firstWhere((e) => e.subject == name);
    final when = capitalize(timeAgo(e.time, DateTime.now()));
    await say('$when: ${e.text}${e.place != null && !e.text.contains(e.place!) ? tr(', near ${e.place}', '، ${e.place} کے پاس') : ''}${tr('.', '۔')}');
  }

  @override
  Future<bool> handle(Command c) async {
    switch (c.intent) {
      case VoiceIntent.activityToday:
        await onDoubleTap();
        return true;
      case VoiceIntent.whereLast:
        await whereLast(c.arg ?? '');
        return true;
      case VoiceIntent.clearLog:
        if (await host.confirm(tr('Delete your whole activity history?', 'کیا پوری سرگرمی کا ریکارڈ مٹا دوں؟'))) {
          await store.clearEvents();
          status = tr('History cleared', 'ریکارڈ صاف');
          await say(tr('History deleted.', 'ریکارڈ مٹا دیا۔'));
        } else {
          await say(tr('Kept.', 'رکھ لیا۔'));
        }
        return true;
      default:
        return false;
    }
  }
}
