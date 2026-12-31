import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'colors.dart';
import 'keys.dart';

/// Heading of a part of a screen, with an optional link at the end.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {this.action, this.onAction, super.key});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(Gap.screen, Gap.l, Gap.s, 0),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.m),
              child: Text(title, style: context.text.titleLarge),
            ),
          ),
        ),
        if (action != null)
          TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

/// Shows that labels are being worked out. Only two steps a second: a bar in
/// motion takes turns with the labels, which made them ten times slower.
class WaitBar extends StatefulWidget {
  const WaitBar({super.key});

  @override
  State<WaitBar> createState() => _WaitBarState();
}

class _WaitBarState extends State<WaitBar> {
  static const _places = 6;

  late final Timer _steps = Timer.periodic(
    const Duration(milliseconds: 500),
    (_) => setState(() => _place = (_place + 1) % _places),
  );
  int _place = 0;

  @override
  void initState() {
    super.initState();
    _steps;
  }

  @override
  void dispose() {
    _steps.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ColoredBox(
      color: context.colors.line,
      child: SizedBox(
        height: Gap.xs,
        child: Align(
          alignment: AlignmentDirectional(2 * _place / (_places - 1) - 1, 0),
          child: FractionallySizedBox(
            widthFactor: 1 / _places,
            heightFactor: 1,
            child: ColoredBox(color: context.colors.teal),
          ),
        ),
      ),
    ),
  );
}

/// A group of rows on one sheet.
class Sheet extends StatelessWidget {
  const Sheet({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
    child: Material(
      color: context.colors.sheet,
      borderRadius: BorderRadius.circular(Corner.card),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) const Divider(indent: Gap.l, endIndent: Gap.l),
            child,
          ],
        ],
      ),
    ),
  );
}

/// One row: what, how it is, and something to change it.
class SheetRow extends StatelessWidget {
  const SheetRow({
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.onTap,
    this.color,
    super.key,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap == null ? null : true,
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Gap.l,
            vertical: Gap.m,
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, color: color ?? context.colors.inkSoft),
                const SizedBox(width: Gap.l),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: context.text.titleMedium!.copyWith(color: color),
                    ),
                    if (subtitle != null)
                      Text(subtitle!, style: context.text.bodySmall),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: Gap.m),
                trailing!,
              ] else if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  color: context.colors.inkSoft,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Nothing here, or something is wrong: says so and offers a way on.
class Notice extends StatelessWidget {
  const Notice({
    required this.title,
    required this.text,
    this.icon,
    this.picture,
    this.action,
    this.onAction,
    this.tone = KeyTone.main,
    this.trouble = false,
    super.key,
  });

  final String title;
  final String text;
  final IconData? icon;
  final Widget? picture;
  final String? action;
  final VoidCallback? onAction;
  final KeyTone tone;
  final bool trouble;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(Gap.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (picture != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: picture,
            ),
          if (icon != null)
            Icon(
              icon,
              size: 48,
              color: trouble ? context.colors.face : context.colors.inkSoft,
            ),
          const SizedBox(height: Gap.xl),
          Semantics(
            header: true,
            child: Text(
              title,
              style: context.text.titleLarge,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: Gap.s),
          Text(
            text,
            style: context.text.bodyMedium!.copyWith(
              color: context.colors.inkSoft,
            ),
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[
            const SizedBox(height: Gap.xl),
            KeyButton(label: action!, onPressed: onAction, tone: tone),
          ],
        ],
      ),
    ),
  );
}

/// Less and more, with the number between.
class CountStepper extends StatelessWidget {
  const CountStepper({
    required this.value,
    required this.onChanged,
    required this.lessLabel,
    required this.moreLabel,
    this.min = 1,
    this.max = 99,
    super.key,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final String lessLabel;
  final String moreLabel;

  static ButtonStyle _key(BuildContext context) => IconButton.styleFrom(
    side: BorderSide(color: context.colors.line, width: 1.5),
  );

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        style: _key(context),
        tooltip: lessLabel,
        onPressed: value > min ? () => onChanged(value - 1) : null,
        icon: const Icon(Icons.remove_rounded),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48),
        child: Text(
          '$value',
          textAlign: TextAlign.center,
          style: context.text.titleLarge,
        ),
      ),
      IconButton(
        style: _key(context),
        tooltip: moreLabel,
        onPressed: value < max ? () => onChanged(value + 1) : null,
        icon: const Icon(Icons.add_rounded),
      ),
    ],
  );
}
