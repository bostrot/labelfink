import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../core/model/label_media.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/label_view.dart';
import '../../design/reading_width.dart';
import '../../l10n/l10n.dart';

class StartScreen extends ConsumerWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    Future<void> done(String next) async {
      await ref
          .read(settingsProvider.notifier)
          .change((s) => s.copyWith(introDone: true));
      if (!context.mounted) return;
      context.go(Routes.home);
      if (next != Routes.home) await context.push(next);
    }

    LabelDocument line(String id, String motif, String text) => LabelDocument(
      id: id,
      media: LabelMedia.standard,
      elements: [
        MotifElement(
          id: 'm',
          box: const ElementBox(12, 12, 72, 72),
          motifId: motif,
        ),
        TextElement(
          id: 't',
          box: const ElementBox(98, 8, 210, 80),
          text: text,
          style: const InkTextStyle(
            size: 72,
            bold: true,
            align: InkAlign.start,
          ),
        ),
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: ReadingWidth(
                child: Padding(
                  padding: const EdgeInsets.all(Gap.xl),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: Gap.xxl,
                            horizontal: Gap.l,
                          ),
                          child: Column(
                            spacing: Gap.l,
                            children: [
                              line('a', 'animals-bird', l10n.startLabelHello),
                              line('b', 'spices-herb', l10n.startLabelSpice),
                              line('c', 'cables-wifi', l10n.startLabelCable),
                            ].map((l) => LabelView(label: l)).toList(),
                          ),
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Headline(l10n.startTitle),
                          const SizedBox(height: Gap.m),
                          Text(l10n.startText, style: context.text.bodyLarge),
                          const SizedBox(height: Gap.xl),
                          KeyButton(
                            tone: KeyTone.main,
                            expand: true,
                            icon: Icons.bluetooth_rounded,
                            label: l10n.printerConnect,
                            onPressed: () => done(Routes.connect),
                          ),
                          const SizedBox(height: Gap.s),
                          TextButton(
                            onPressed: () => done(Routes.home),
                            child: Text(l10n.startLater),
                          ),
                          const SizedBox(height: Gap.s),
                          Text(
                            l10n.aboutUnaffiliated,
                            style: context.text.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ],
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

/// One sentence per line, in every script. In very large letters the whole
/// headline gets just small enough that no word breaks.
class _Headline extends StatelessWidget {
  const _Headline(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final lines = title.replaceAll(RegExp('(?<=[.।]) '), '\n');
    final text = Text(lines, style: context.text.displaySmall);
    // Without sentences of its own, as in Chinese, it may break anywhere.
    if (lines == title) return text;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: text,
    );
  }
}
