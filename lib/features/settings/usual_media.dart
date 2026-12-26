import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/model/label_media.dart';
import '../../design/colors.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import '../editor/media_picker.dart';

/// The size of new labels while the printer does not tell what is loaded.
class UsualMedia extends AsyncNotifier<LabelMedia> {
  static const _key = 'usualMedia';

  @override
  Future<LabelMedia> build() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    if (saved == null) return LabelMedia.standard;
    try {
      return LabelMedia.fromJson(
        (jsonDecode(saved) as Map).cast<String, Object?>(),
      );
    } on Object catch (error) {
      debugPrint('Usual label size not readable: $error');
      return LabelMedia.standard;
    }
  }

  Future<void> choose(LabelMedia media) async {
    // Otherwise reading could end later and bring the old size back.
    await future;
    state = AsyncData(media);
    await (await SharedPreferences.getInstance()).setString(
      _key,
      jsonEncode(media.toJson()),
    );
  }
}

final usualMediaProvider = AsyncNotifierProvider<UsualMedia, LabelMedia>(
  UsualMedia.new,
);

/// The row in the settings; opens the list of sizes.
class UsualMediaRow extends ConsumerWidget {
  const UsualMediaRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final media = ref.watch(usualMediaProvider).value ?? LabelMedia.standard;
    return SheetRow(
      icon: Icons.label_outline_rounded,
      title: mediaName(l10n, media),
      subtitle: l10n.settingsSize,
      onTap: () async {
        final chosen = await showModalBottomSheet<LabelMedia>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (context) => _Sizes(current: media),
        );
        if (chosen != null) {
          await ref.read(usualMediaProvider.notifier).choose(chosen);
        }
      },
    );
  }
}

class _Sizes extends StatelessWidget {
  const _Sizes({required this.current});

  final LabelMedia current;

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: EdgeInsets.only(bottom: context.bottomRoom),
    children: [
      SectionTitle(context.l10n.settingsSize),
      Padding(
        padding: const EdgeInsets.fromLTRB(Gap.screen, 0, Gap.screen, Gap.m),
        child: Text(
          context.l10n.settingsSizeHint,
          style: context.text.bodySmall,
        ),
      ),
      Sheet(
        children: [
          for (final media in LabelMedia.presets)
            Semantics(
              button: true,
              selected: media.fits(current),
              child: SheetRow(
                title: mediaName(context.l10n, media),
                trailing: media.fits(current)
                    ? Icon(Icons.check_rounded, color: context.colors.teal)
                    : const SizedBox.shrink(),
                onTap: () => Navigator.pop(context, media),
              ),
            ),
        ],
      ),
    ],
  );
}
