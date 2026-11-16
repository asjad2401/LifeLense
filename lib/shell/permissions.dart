import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/i18n.dart';

/// One permission the app needs, with why, in both languages.
class RequiredPermission {
  final Permission permission;
  final IconData icon;
  final String Function() title;
  final String Function() reason;

  /// Special permissions (overlay) are granted on a system settings screen
  /// rather than in a dialog.
  final bool special;

  const RequiredPermission(this.permission, this.icon, this.title, this.reason, {this.special = false});
}

/// Everything Life Lense needs. The app does not start until all of these
/// are granted, so no feature fails halfway through for a blind user who
/// cannot see a hidden system prompt.
final List<RequiredPermission> requiredPermissions = [
  RequiredPermission(Permission.camera, Icons.photo_camera_outlined, () => tr('Camera', 'کیمرہ'),
      () => tr('To see objects, obstacles, text, money, colors and faces.', 'چیزیں، رکاوٹیں، لکھائی، پیسے، رنگ اور چہرے دیکھنے کے لیے۔')),
  RequiredPermission(Permission.microphone, Icons.mic_none, () => tr('Microphone', 'مائیکروفون'),
      () => tr('For voice commands. Only while you hold the screen.', 'آواز سے حکم دینے کے لیے۔ صرف جب آپ اسکرین دبائے رکھیں۔')),
  RequiredPermission(Permission.contacts, Icons.contacts_outlined, () => tr('Contacts', 'رابطے'),
      () => tr('To call people by name and say who is calling.', 'نام سے کال کرنے اور کال کرنے والے کا نام بتانے کے لیے۔')),
  RequiredPermission(Permission.phone, Icons.call_outlined, () => tr('Phone', 'فون'),
      () => tr('To place, answer and end calls.', 'کال ملانے، اٹھانے اور بند کرنے کے لیے۔')),
  RequiredPermission(Permission.sms, Icons.sms_outlined, () => tr('Text messages', 'ایس ایم ایس'),
      () => tr('To send your location to family in an emergency.', 'ایمرجنسی میں گھر والوں کو آپ کی لوکیشن بھیجنے کے لیے۔')),
  RequiredPermission(Permission.locationWhenInUse, Icons.location_on_outlined, () => tr('Location', 'لوکیشن'),
      () => tr('Only for emergency messages. Works without internet.', 'صرف ہنگامی پیغام کے لیے۔ انٹرنیٹ کے بغیر کام کرتی ہے۔')),
  RequiredPermission(Permission.notification, Icons.notifications_none, () => tr('Notifications', 'اطلاعات'),
      () => tr('Keeps the floating button running in the background.', 'تیرتے بٹن کو پس منظر میں چلائے رکھنے کے لیے۔')),
  RequiredPermission(Permission.systemAlertWindow, Icons.picture_in_picture_alt_outlined,
      () => tr('Display over other apps', 'دوسری ایپس کے اوپر دکھانا'),
      () => tr('Shows a round button over any app to reopen Life Lense.', 'کسی بھی ایپ کے اوپر گول بٹن دکھاتا ہے تاکہ لائف لینز فوراً کھل سکے۔'),
      special: true),
];

enum GateState { granted, missing, blocked }

/// Checks and requests [requiredPermissions].
class PermissionGate extends ChangeNotifier {
  PermissionGate._();
  static final PermissionGate instance = PermissionGate._();

  Map<Permission, PermissionStatus> statuses = {};

  bool _isOk(PermissionStatus? s) => s != null && (s.isGranted || s.isLimited);

  bool isGranted(Permission p) {
    final st = statuses[p];
    // Phones without the overlay feature (some Android Go builds) report it
    // as restricted; that must not lock the user out of the app.
    if (p == Permission.systemAlertWindow && st != null && st.isRestricted) return true;
    return _isOk(st);
  }

  /// True when the system says the user must go to settings (the dialog
  /// will not show again).
  bool isBlocked(Permission p) => statuses[p]?.isPermanentlyDenied == true || statuses[p]?.isRestricted == true;

  bool get allGranted => requiredPermissions.every((r) => isGranted(r.permission));

  List<RequiredPermission> get missing => requiredPermissions.where((r) => !isGranted(r.permission)).toList();

  Future<void> refresh() async {
    final next = <Permission, PermissionStatus>{};
    for (final r in requiredPermissions) {
      try {
        next[r.permission] = await r.permission.status;
      } catch (_) {
        // A permission the platform does not have (e.g. notifications on
        // old Android) counts as granted.
        next[r.permission] = PermissionStatus.granted;
      }
    }
    statuses = next;
    notifyListeners();
  }

  /// Asks for every missing runtime permission in one go (Android shows
  /// the dialogs back to back), then opens the overlay settings screen if
  /// that one is still missing. Returns true when everything is granted.
  Future<bool> requestAll() async {
    await refresh();
    final runtime = requiredPermissions.where((r) => !r.special && !isGranted(r.permission)).map((r) => r.permission);
    if (runtime.isNotEmpty) {
      try {
        final res = await runtime.toList().request();
        statuses.addAll(res);
      } catch (_) {}
    }
    notifyListeners();
    final runtimeDone = requiredPermissions.where((r) => !r.special).every((r) => isGranted(r.permission));
    if (runtimeDone && !isGranted(Permission.systemAlertWindow)) {
      try {
        await Permission.systemAlertWindow.request();
      } catch (_) {}
    }
    await refresh();
    return allGranted;
  }

  Future<void> openSettings() => openAppSettings();
}
