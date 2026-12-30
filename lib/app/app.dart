import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/model/label_document.dart';
import '../design/theme.dart';
import '../features/editor/tools/image/picture_source.dart';
import '../features/home/new_label.dart';
import '../features/printer/job_notice.dart';
import '../features/printer/printer_keeper.dart';
import '../features/saved/file_arrived.dart';
import '../features/saved/label_files.dart';
import '../l10n/l10n.dart';
import '../printer/printer_service.dart';
import 'providers.dart';
import 'router.dart';
import 'routes.dart';

class LabelfinkApp extends ConsumerStatefulWidget {
  const LabelfinkApp({this.initialLocation, super.key});

  /// For tests; otherwise the start screen shows once, then home.
  final String? initialLocation;

  @override
  ConsumerState<LabelfinkApp> createState() => _LabelfinkAppState();
}

class _LabelfinkAppState extends ConsumerState<LabelfinkApp> {
  late final _router = createRouter(
    initialLocation:
        widget.initialLocation ??
        (ref.read(settingsProvider).introDone ? Routes.home : Routes.start),
  );

  @override
  void initState() {
    super.initState();
    LabelFiles.instance.listen(_fileArrived);
    WidgetsBinding.instance.addPostFrameCallback((_) => _resume());
  }

  /// A photo from before Android closed the app.
  Future<void> _resume() async {
    try {
      final picture = await takeLostPicture();
      if (picture != null && mounted) {
        await _router.push(Routes.editor, extra: picture);
      }
    } on MissingPluginException {
      // Only Android closes apps like this.
    } on Object catch (error) {
      debugPrint('No photo to bring back: $error');
    }
  }

  void _fileArrived() {
    if (!mounted) return;
    ref.read(fileArrivedProvider.notifier).arrived();
    _router.go(Routes.saved);
  }

  /// A notification was tapped: to the running job, or to how it ended.
  void _openJob() {
    final printer = ref.read(printerServiceProvider).state.value;
    final outcome = printer.last ?? printer.rests.firstOrNull;
    final label = (printer.job ?? outcome?.job)?.label;
    // Its end was seen already, or the job is not from a label.
    if (label == null) return;
    final now = _router.state;
    if (now.uri.path == Routes.print) {
      final shown = switch (now.extra) {
        final PrintOutcome rest => rest.job.label,
        final extra => extra,
      };
      if (shown is LabelDocument && shown.id == label.id) return;
    }
    _router.push(Routes.print, extra: printer.job == null ? outcome : label);
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final language = settings.language;
    // Read from the phone once, so that the first new label has it already.
    ref.listen(currentMediaProvider, (_, _) {});
    return MaterialApp.router(
      title: 'Labelfink',
      debugShowCheckedModeBanner: false,
      theme: finkTheme(Brightness.light),
      darkTheme: finkTheme(Brightness.dark),
      themeMode: settings.themeMode,
      locale: language == null
          ? null
          : appLocales.firstWhere((l) => l.languageCode == language),
      supportedLocales: appLocales,
      localizationsDelegates: const [
        AppL10n.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      routerConfig: _router,
      builder: (context, child) => AnnotatedRegion(
        value: _systemBars(Theme.of(context)),
        child: PrinterKeeper(
          child: JobNotice(
            onOpen: _openJob,
            child: _LanguageReporter(child: child!),
          ),
        ),
      ),
    );
  }
}

/// Clock and buttons of the phone, dark on light and light on dark, also on
/// screens without a bar of their own. Before Android 15 the phone's buttons
/// sit on a bar of their own, black unless it gets the colour of the screen.
SystemUiOverlayStyle _systemBars(ThemeData theme) {
  final app = theme.brightness;
  final icons = app == Brightness.light ? Brightness.dark : Brightness.light;
  return SystemUiOverlayStyle(
    // Else a grey band on screens without a bar, up to Android 14.
    statusBarColor: Colors.transparent,
    statusBarBrightness: app,
    statusBarIconBrightness: icons,
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarColor: theme.scaffoldBackgroundColor,
  );
}

/// Tells the renderer which language is on screen, for dates on labels.
class _LanguageReporter extends ConsumerStatefulWidget {
  const _LanguageReporter({required this.child});

  final Widget child;

  @override
  ConsumerState<_LanguageReporter> createState() => _LanguageReporterState();
}

class _LanguageReporterState extends ConsumerState<_LanguageReporter> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final language = Localizations.localeOf(context).languageCode;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(languageProvider.notifier).show(language);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
