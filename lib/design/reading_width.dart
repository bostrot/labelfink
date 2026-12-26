import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Keeps what is inside as narrow as on a large phone and in the middle. On
/// an iPad a label over the whole width would push everything else away. Can
/// still be scrolled from the edges when it is inside of the scroll view.
class ReadingWidth extends StatelessWidget {
  const ReadingWidth({required this.child, super.key});

  static const double widest = 640;

  /// The same as padding for a list, on top of the usual distance.
  static double side(BuildContext context) =>
      math.max(0, (MediaQuery.sizeOf(context).width - widest) / 2);

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    widthFactor: 1,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: widest),
      child: child,
    ),
  );
}
