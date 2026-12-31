import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/model/label_document.dart';
import '../design/colors.dart';
import '../features/cables/cable_screen.dart';
import '../features/editor/editor_screen.dart';
import '../features/home/home_screen.dart';
import '../features/home/new_label.dart';
import '../features/motifs/motifs_screen.dart';
import '../features/print/print_screen.dart';
import '../features/printer/connect_screen.dart';
import '../features/printer/printer_screen.dart';
import '../features/saved/saved_screen.dart';
import '../features/settings/licenses_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/several/several_screen.dart';
import '../features/start/start_screen.dart';
import '../features/templates/starter_templates.dart';
import '../features/templates/templates_screen.dart';
import '../l10n/l10n.dart';
import '../printer/printer_service.dart';
import 'routes.dart';

GoRouter createRouter({required String initialLocation}) {
  final root = GlobalKey<NavigatorState>();
  LabelDocument label(BuildContext context, Object? extra) => switch (extra) {
    final LabelDocument label => label,
    _ => LabelDocument(
      id: newLabelId(),
      media: ProviderScope.containerOf(context).read(currentMediaProvider),
    ),
  };
  StatefulShellBranch branch(String path, Widget screen) => StatefulShellBranch(
    routes: [GoRoute(path: path, builder: (_, _) => screen)],
  );
  return GoRouter(
    navigatorKey: root,
    initialLocation: initialLocation,
    routes: [
      GoRoute(path: Routes.start, builder: (_, _) => const StartScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => _Shell(shell),
        branches: [
          branch(Routes.home, const HomeScreen()),
          branch(Routes.saved, const SavedScreen()),
          branch(Routes.motifs, const MotifsScreen()),
          branch(Routes.settings, const SettingsScreen()),
        ],
      ),
      GoRoute(
        path: Routes.editor,
        builder: (context, state) => EditorScreen(
          label: label(context, state.extra),
          picture: switch (state.extra) {
            final Uint8List picture => picture,
            _ => null,
          },
        ),
      ),
      GoRoute(
        path: Routes.cable,
        builder: (context, state) => CableScreen(
          label: switch (state.extra) {
            final LabelDocument label => label,
            _ => newCableLabel(
              context.l10n,
              ProviderScope.containerOf(context).read(currentMediaProvider),
            ),
          },
        ),
      ),
      GoRoute(
        path: Routes.several,
        builder: (context, state) =>
            SeveralScreen(label: label(context, state.extra)),
      ),
      GoRoute(
        path: Routes.print,
        builder: (context, state) => switch (state.extra) {
          final PrintOutcome rest => PrintScreen(
            label: rest.job.label!,
            rest: rest,
          ),
          final extra => PrintScreen(label: label(context, extra)),
        },
      ),
      GoRoute(
        path: Routes.templates,
        builder: (_, _) => const TemplatesScreen(),
      ),
      GoRoute(path: Routes.printer, builder: (_, _) => const PrinterScreen()),
      GoRoute(path: Routes.connect, builder: (_, _) => const ConnectScreen()),
      GoRoute(path: Routes.licenses, builder: (_, _) => const LicensesScreen()),
    ],
  );
}

class _Shell extends StatelessWidget {
  const _Shell(this.shell);

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final places = [
      (Icons.label_rounded, l10n.navHome),
      (Icons.bookmark_rounded, l10n.savedTitle),
      (Icons.interests_rounded, l10n.motifsTitle),
      (Icons.settings_rounded, l10n.settingsTitle),
    ];
    // Back leads to the first place before it leaves the app.
    return PopScope(
      canPop: shell.currentIndex == 0,
      onPopInvokedWithResult: (left, _) {
        if (!left) shell.goBranch(0);
      },
      child: Scaffold(
        body: shell,
        bottomNavigationBar: MediaQuery.withClampedTextScaling(
          maxScaleFactor: _largest(context, [
            for (final (_, name) in places) name,
          ]),
          child: NavigationBar(
            selectedIndex: shell.currentIndex,
            onDestinationSelected: (index) => shell.goBranch(
              index,
              initialLocation: index == shell.currentIndex,
            ),
            destinations: [
              for (final (icon, name) in places)
                NavigationDestination(icon: Icon(icon), label: name),
            ],
          ),
        ),
      ),
    );
  }

  /// How much the words can grow before one of them breaks in the middle.
  static double _largest(BuildContext context, List<String> names) {
    final room = MediaQuery.sizeOf(context).width / names.length - Gap.s;
    final style = NavigationBarTheme.of(context).labelTextStyle
        ?.resolve({WidgetState.selected});
    final painter = TextPainter(textDirection: Directionality.of(context));
    var largest = 1.3;
    for (final name in names) {
      painter
        ..text = TextSpan(text: name, style: style ?? context.text.labelMedium)
        ..layout();
      largest = math.min(largest, room / painter.width);
    }
    painter.dispose();
    return math.max(1, largest);
  }
}
