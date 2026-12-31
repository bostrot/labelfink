import 'package:material_ui/material_ui.dart';

import '../../../../design/colors.dart';
import '../../../../l10n/l10n.dart';

/// A value with its name, and keys for less and more.
class ValueStepper extends StatelessWidget {
  const ValueStepper({
    required this.name,
    required this.value,
    required this.onLess,
    required this.onMore,
    super.key,
  });

  final String name;
  final String value;
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final key = IconButton.styleFrom(
      side: BorderSide(color: context.colors.line, width: 1.5),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.xs),
      child: Row(
        spacing: Gap.s,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: context.text.titleMedium),
                Semantics(
                  liveRegion: true,
                  child: Text(value, style: context.text.bodyMedium),
                ),
              ],
            ),
          ),
          IconButton(
            style: key,
            tooltip: context.l10n.textLess(name),
            onPressed: onLess,
            icon: const Icon(Icons.remove_rounded),
          ),
          IconButton(
            style: key,
            tooltip: context.l10n.textMore(name),
            onPressed: onMore,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
    );
  }
}
