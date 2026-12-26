import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../design/colors.dart';
import '../../l10n/l10n.dart';
import '../home/new_label.dart';
import 'motif_browser.dart';

class MotifsScreen extends ConsumerWidget {
  const MotifsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      titleSpacing: Gap.screen,
      title: Text(context.l10n.motifsTitle),
    ),
    body: MotifBrowser(
      onPick: (id) {
        final media = currentMedia(ref);
        context.push(
          Routes.editor,
          extra: LabelDocument(
            id: newLabelId(),
            media: media,
            elements: [
              MotifElement(
                id: 'motif',
                box: ElementBox((media.dotsX - 88) / 2, 4, 88, 88),
                motifId: id,
              ),
            ],
          ),
        );
      },
    ),
  );
}
