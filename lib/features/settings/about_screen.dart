import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../design/colors.dart';
import '../../l10n/l10n.dart';
import '../../printer/ios_device.dart';

/// What this app is, which version, and whose.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const AboutScreen()));

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  final _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _Page(
      title: l10n.aboutApp,
      children: [
        Text(l10n.aboutWhat, style: context.text.titleLarge),
        const SizedBox(height: Gap.s),
        FutureBuilder(
          future: _info,
          builder: (context, info) => Text(switch (info.data) {
            final info? => l10n.aboutVersion(
              '${info.version} (${info.buildNumber})',
            ),
            // Keeps the place, so nothing jumps.
            null => '',
          }, style: context.text.bodyMedium),
        ),
        const SizedBox(height: Gap.s),
        Text(l10n.aboutUnaffiliated, style: context.text.bodyMedium),
        _Point(l10n.aboutFreeTitle, l10n.aboutFree),
        _Point(l10n.aboutThanksTitle, l10n.aboutThanks),
      ],
    );
  }
}

/// PRIVACY.md in short, in the language of the app.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const PrivacyScreen()));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _Page(
      title: l10n.aboutPrivacyTitle,
      children: [
        for (final (title, text) in [
          (l10n.aboutStaysTitle, l10n.aboutStays),
          (l10n.aboutOfflineTitle, onIos ? l10n.iosOffline : l10n.aboutOffline),
          (l10n.aboutBluetoothTitle, l10n.aboutBluetooth),
          if (onAndroid) (l10n.noticePrivacyTitle, l10n.noticePrivacy),
          (l10n.aboutPicturesTitle, l10n.aboutPictures),
          (l10n.aboutSharingTitle, l10n.aboutSharing),
          (l10n.aboutGoneTitle, onIos ? l10n.iosGone : l10n.aboutGone),
        ])
          _Point(title, text),
      ],
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: ListView(
      padding: EdgeInsets.fromLTRB(
        Gap.screen,
        Gap.s,
        Gap.screen,
        context.bottomRoom,
      ),
      children: children,
    ),
  );
}

class _Point extends StatelessWidget {
  const _Point(this.title, this.text);

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          header: true,
          child: Text(title, style: context.text.titleMedium),
        ),
        const SizedBox(height: Gap.xs),
        Text(text, style: context.text.bodyMedium),
      ],
    ),
  );
}
