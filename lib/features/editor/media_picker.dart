import 'package:material_ui/material_ui.dart';

import '../../core/model/label_media.dart';
import '../../design/colors.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import 'editor_controller.dart';

String mediaName(AppL10n l10n, LabelMedia media) {
  final size = l10n.mediaSize(media.widthMm.round(), media.lengthMm.round());
  return switch (media.kind) {
    MediaKind.continuous => '$size · ${l10n.mediaContinuous}',
    MediaKind.cable => '$size · ${l10n.mediaCable}',
    MediaKind.gapped || MediaKind.blackMark => size,
  };
}

Future<void> showMediaPicker(
  BuildContext context,
  EditorController controller,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => ListView(
    shrinkWrap: true,
    padding: EdgeInsets.only(bottom: context.bottomRoom),
    children: [
      SectionTitle(context.l10n.mediaTitle),
      Sheet(
        children: [
          for (final media in LabelMedia.presets)
            Semantics(
              button: true,
              selected: media.fits(controller.label.media),
              child: SheetRow(
                title: mediaName(context.l10n, media),
                trailing: media.fits(controller.label.media)
                    ? Icon(Icons.check_rounded, color: context.colors.teal)
                    : const SizedBox.shrink(),
                onTap: () {
                  // The same size again would only lose the colour.
                  if (!media.fits(controller.label.media)) {
                    controller.setMedia(media);
                  }
                  Navigator.pop(context);
                },
              ),
            ),
        ],
      ),
    ],
  ),
);
