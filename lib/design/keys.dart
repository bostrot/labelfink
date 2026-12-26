import 'package:material_ui/material_ui.dart';

import 'colors.dart';

enum KeyTone { main, plain, ink }

/// A button like a key on a label maker: it has a front edge and goes down
/// when pressed. One [KeyTone.main] per screen.
class KeyButton extends StatefulWidget {
  const KeyButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = KeyTone.plain,
    this.busy = false,
    this.expand = false,
    super.key,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final KeyTone tone;
  final bool busy;

  /// As wide as the space allows.
  final bool expand;

  @override
  State<KeyButton> createState() => _KeyButtonState();
}

class _KeyButtonState extends State<KeyButton> {
  static const double _edge = 4;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = widget.onPressed != null && !widget.busy;
    final (top, edge, ink) = switch (widget.tone) {
      _ when !enabled && !widget.busy => (
        colors.line.withValues(alpha: 0.5),
        Colors.transparent,
        colors.inkSoft,
      ),
      KeyTone.main => (colors.wing, colors.wingEdge, colors.onWing),
      KeyTone.plain => (colors.sheet, colors.line, colors.ink),
      KeyTone.ink => (colors.ink, colors.inkSoft, colors.liner),
    };
    final down = _down && enabled;
    final still = MediaQuery.disableAnimationsOf(context);
    final shape = BorderRadius.circular(Corner.key);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      excludeSemantics: true,
      onTap: enabled ? widget.onPressed : null,
      child: DecoratedBox(
        decoration: BoxDecoration(color: edge, borderRadius: shape),
        child: AnimatedPadding(
          duration: Duration(milliseconds: still ? 0 : 60),
          padding: EdgeInsets.only(
            top: down ? _edge : 0,
            bottom: down ? 0 : _edge,
          ),
          child: Material(
            color: top,
            borderRadius: shape,
            child: InkWell(
              borderRadius: shape,
              onTap: enabled ? widget.onPressed : null,
              onHighlightChanged: (down) => setState(() => _down = down),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52, minWidth: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: widget.expand
                        ? MainAxisSize.max
                        : MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (widget.busy)
                        SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: ink,
                          ),
                        )
                      else if (widget.icon != null)
                        Icon(widget.icon, size: 22, color: ink),
                      if (widget.busy || widget.icon != null)
                        const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          widget.label,
                          textAlign: TextAlign.center,
                          style: context.text.labelLarge!.copyWith(color: ink),
                        ),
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

/// A small key that stays down while [selected]: categories, choices.
class ChoiceKey extends StatelessWidget {
  const ChoiceKey({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    super.key,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ink = selected ? colors.liner : colors.ink;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? colors.ink : colors.sheet,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? colors.ink : colors.line,
            width: 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) Icon(icon, size: 20, color: ink),
                  if (icon != null && label.isNotEmpty)
                    const SizedBox(width: 6),
                  // Long words in very large letters go on in a second line.
                  Flexible(
                    child: Text(
                      label,
                      style: context.text.titleSmall!.copyWith(color: ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A [ChoiceKey] with only an icon; [name] is for screen readers and shows on
/// a long press.
class IconToggle extends StatelessWidget {
  const IconToggle({
    required this.icon,
    required this.name,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String name;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      selected: selected,
      child: IconButton(
        tooltip: name,
        onPressed: onTap,
        icon: Icon(icon),
        style: IconButton.styleFrom(
          foregroundColor: selected ? colors.liner : colors.ink,
          backgroundColor: selected ? colors.ink : colors.sheet,
          side: BorderSide(
            color: selected ? colors.ink : colors.line,
            width: 1.5,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}
