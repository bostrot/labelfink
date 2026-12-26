import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../l10n/l10n.dart';

/// Shows all of the report before any of it can leave the phone.
class ReportScreen extends StatelessWidget {
  const ReportScreen({required this.report, super.key});

  final String report;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.firstprintReportTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.screen, 0, Gap.screen, Gap.xxl),
        children: [
          Text(l10n.firstprintReportHint, style: context.text.bodyMedium),
          const SizedBox(height: Gap.l),
          // English and numbers, whatever the app speaks.
          Directionality(
            textDirection: TextDirection.ltr,
            child: SelectableText(
              report,
              style: context.text.bodySmall!.copyWith(
                fontFamily: 'monospace',
                color: context.colors.ink,
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Gap.l),
          child: Row(
            spacing: Gap.m,
            children: [
              Expanded(
                child: KeyButton(
                  label: l10n.firstprintCopy,
                  icon: Icons.copy_rounded,
                  expand: true,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: report));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.firstprintCopied)),
                    );
                  },
                ),
              ),
              Expanded(
                child: KeyButton(
                  label: l10n.firstprintShare,
                  icon: Icons.share_rounded,
                  tone: KeyTone.main,
                  expand: true,
                  onPressed: () =>
                      SharePlus.instance.share(ShareParams(text: report)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
