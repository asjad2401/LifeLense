import 'package:flutter/material.dart';

import '../core/i18n.dart';
import 'app_controller.dart';
import 'permissions.dart';
import 'theme.dart';

/// First-run language choice: the screen is split in two huge halves so a
/// blind user can pick by tapping anywhere in the top (English) or the
/// bottom (Urdu), as the spoken welcome explains.
class LanguageScreen extends StatelessWidget {
  final AppController controller;
  const LanguageScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    Widget half({
      required String title,
      required String sub,
      required String font,
      required AppLang lang,
      required Color bg,
      required Color fg,
      required Color subColor,
      required TextDirection dir,
    }) =>
        Expanded(
          child: Semantics(
            button: true,
            label: '$title. $sub',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => controller.chooseLanguage(lang),
              child: Container(
                color: bg,
                padding: const EdgeInsets.symmetric(horizontal: 28),
                alignment: Alignment.center,
                child: Directionality(
                  textDirection: dir,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontFamily: font, fontSize: 48, fontWeight: FontWeight.w800, color: fg, height: 1.6)),
                      const SizedBox(height: 4),
                      Text(sub,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontFamily: font, fontSize: 18, fontWeight: FontWeight.w600, color: subColor, height: 1.6)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          Column(
            children: [
              half(
                title: 'English',
                sub: 'Tap anywhere in the top half',
                font: 'Figtree',
                lang: AppLang.en,
                bg: AppColors.bg,
                fg: AppColors.text,
                subColor: AppColors.muted,
                dir: TextDirection.ltr,
              ),
              half(
                title: 'اردو',
                sub: 'نیچے والے حصے میں کہیں بھی تھپتھپائیں',
                font: 'NotoNastaliqUrdu',
                lang: AppLang.ur,
                bg: AppColors.accentSoft,
                fg: AppColors.text,
                subColor: AppColors.link,
                dir: TextDirection.rtl,
              ),
            ],
          ),
          // Brand mark on the seam.
          const Align(
            alignment: Alignment.center,
            child: IgnorePointer(child: AppMark(size: 56)),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: IgnorePointer(
                child: Row(children: [
                  const AppMark(size: 24),
                  const SizedBox(width: 8),
                  Text('Life Lense',
                      style: const TextStyle(
                          fontFamily: 'Figtree', fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.text)),
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Every permission, asked for together, before anything else runs.
/// Tapping anywhere outside the list asks for them, so a blind user does
/// not have to find a small button.
class PermissionScreen extends StatelessWidget {
  final AppController controller;
  const PermissionScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final gate = PermissionGate.instance;
    return ListenableBuilder(
      listenable: gate,
      builder: (context, _) {
        final missing = gate.missing;
        final needsSettings = missing.any((r) => gate.isBlocked(r.permission)) ||
            (missing.isNotEmpty && missing.every((r) => r.special));
        final granted = requiredPermissions.length - missing.length;
        return Directionality(
          textDirection: L10n.isUrdu ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            backgroundColor: AppColors.bg,
            body: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: controller.requestPermissions,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        const AppMark(size: 28),
                        const SizedBox(width: 10),
                        Text(tr('Life Lense', 'لائف لینز'), style: appText(15, weight: FontWeight.w700)),
                        const Spacer(),
                        Text(tr('$granted of ${requiredPermissions.length}', '${requiredPermissions.length} میں سے $granted'),
                            style: appText(13, weight: FontWeight.w600, color: AppColors.muted)),
                      ]),
                      const SizedBox(height: 22),
                      Semantics(
                        header: true,
                        child: Text(tr("Let's get you set up.", 'آئیے، شروع کرتے ہیں۔'),
                            style: appText(32, weight: FontWeight.w800, height: L10n.isUrdu ? 1.7 : 1.1)),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr('Life Lense works offline and needs all of these to help you. Nothing leaves your phone.',
                            'لائف لینز انٹرنیٹ کے بغیر کام کرتی ہے اور آپ کی مدد کے لیے اسے یہ سب اجازتیں چاہییں۔ کچھ بھی آپ کے فون سے باہر نہیں جاتا۔'),
                        style: appText(15, color: AppColors.textSoft, height: L10n.isUrdu ? 1.9 : 1.45),
                      ),
                      const SizedBox(height: 16),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.panel,
                            borderRadius: BorderRadius.circular(AppRadii.card),
                            border: Border.all(color: AppColors.hairline),
                          ),
                          child: ListView.separated(
                            padding: EdgeInsets.zero,
                            itemCount: requiredPermissions.length,
                            separatorBuilder: (_, __) => const Divider(height: 1, thickness: 1, color: AppColors.hairline),
                            itemBuilder: (_, i) => _PermissionRow(item: requiredPermissions[i], granted: gate.isGranted(requiredPermissions[i].permission)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      AppButton(
                        label: missing.isEmpty
                            ? tr('Continue', 'آگے چلیں')
                            : tr('Allow all permissions', 'سب اجازتیں دیں'),
                        icon: Icons.check_circle_outline,
                        height: 64,
                        onPressed: controller.requestPermissions,
                      ),
                      if (needsSettings) ...[
                        const SizedBox(height: 8),
                        AppButton(
                          label: tr('Open settings', 'سیٹنگز کھولیں'),
                          icon: Icons.settings_outlined,
                          primary: false,
                          height: 52,
                          onPressed: controller.openPermissionSettings,
                        ),
                      ],
                      const SizedBox(height: 10),
                      Text(
                        tr('Tap anywhere to allow. A sighted helper can do this for you.',
                            'اجازت دینے کے لیے کہیں بھی تھپتھپائیں۔ کوئی دیکھنے والا ساتھی یہ کر سکتا ہے۔'),
                        textAlign: TextAlign.center,
                        style: appText(12, color: AppColors.dim),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final RequiredPermission item;
  final bool granted;
  const _PermissionRow({required this.item, required this.granted});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${item.title()}. ${item.reason()}. ${granted ? tr('Allowed', 'اجازت ہے') : tr('Needed', 'درکار')}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: granted ? AppColors.accentSoft : AppColors.field,
                borderRadius: BorderRadius.circular(AppRadii.button),
              ),
              child: Icon(item.icon, size: 20, color: granted ? AppColors.accent : AppColors.text),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title(), style: appText(15, weight: FontWeight.w700, height: L10n.isUrdu ? 1.6 : 1.2)),
                  const SizedBox(height: 2),
                  Text(item.reason(), style: appText(13, color: AppColors.muted, height: L10n.isUrdu ? 1.7 : 1.35)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            granted
                ? const Icon(Icons.check, color: AppColors.accent, size: 22)
                : Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppRadii.chip),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(tr('Needed', 'درکار'), style: appText(12, weight: FontWeight.w700, color: AppColors.textSoft, height: 1.3)),
                  ),
          ],
        ),
      ),
    );
  }
}
