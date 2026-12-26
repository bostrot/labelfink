import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/model/label_document.dart';
import '../../design/colors.dart';
import '../../design/label_view.dart';

/// A [LabelView] for long lists: blank paper while the list flies by, so
/// hundreds of labels nobody sees are not drawn.
class LabelThumb extends StatefulWidget {
  const LabelThumb({required this.label, super.key});

  final LabelDocument label;

  @override
  State<LabelThumb> createState() => _LabelThumbState();
}

class _LabelThumbState extends State<LabelThumb> {
  bool _show = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_show) _show = !Scrollable.recommendDeferredLoadingForContext(context);
    if (!_show) _lookAgain();
  }

  void _lookAgain() => SchedulerBinding.instance.scheduleFrameCallback((_) {
    if (!mounted) return;
    if (Scrollable.recommendDeferredLoadingForContext(context)) {
      _lookAgain();
    } else {
      setState(() => _show = true);
    }
  });

  @override
  Widget build(BuildContext context) {
    final media = widget.label.media;
    return _show
        ? LabelView(label: widget.label)
        : AspectRatio(
            aspectRatio: media.lengthMm / media.widthMm,
            child: ColoredBox(color: context.colors.paper),
          );
  }
}
