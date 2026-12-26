import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/colors.dart';

/// One licence with everything that has to stand next to it.
class LicenseTextScreen extends StatefulWidget {
  const LicenseTextScreen({
    required this.title,
    required this.load,
    this.notes = const [],
    super.key,
  });

  final String title;

  /// Who made it, the copyright line, what was changed, where it is from.
  final List<String> notes;
  final Future<List<LicenseParagraph>> Function() load;

  static Future<void> open(
    BuildContext context, {
    required String title,
    required Future<List<LicenseParagraph>> Function() load,
    List<String> notes = const [],
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LicenseTextScreen(title: title, load: load, notes: notes),
    ),
  );

  /// The text of the licence with this SPDX id.
  static Future<List<LicenseParagraph>> bundled(String license) async =>
      LicenseEntryWithLineBreaks(
        const [],
        await rootBundle.loadString(
          'assets/licenses/$license.txt',
          cache: false,
        ),
      ).paragraphs.toList();

  @override
  State<LicenseTextScreen> createState() => _LicenseTextScreenState();
}

class _LicenseTextScreenState extends State<LicenseTextScreen> {
  late final _paragraphs = widget.load();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: FutureBuilder(
      future: _paragraphs,
      builder: (context, loaded) {
        final notes = [
          for (final note in widget.notes)
            if (note.isNotEmpty) note,
        ];
        final paragraphs = loaded.data ?? const <LicenseParagraph>[];
        return SelectionArea(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(
              Gap.screen,
              Gap.s,
              Gap.screen,
              context.bottomRoom,
            ),
            itemCount: notes.length + paragraphs.length,
            itemBuilder: (context, index) => index < notes.length
                ? Padding(
                    padding: const EdgeInsets.only(bottom: Gap.s),
                    child: Text(notes[index], style: context.text.bodyMedium),
                  )
                : _Paragraph(paragraphs[index - notes.length]),
          ),
        );
      },
    ),
  );
}

class _Paragraph extends StatelessWidget {
  const _Paragraph(this.paragraph);

  final LicenseParagraph paragraph;

  @override
  Widget build(BuildContext context) {
    final centered = paragraph.indent == LicenseParagraph.centeredIndent;
    // Licence texts are English, whatever the app speaks.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          top: Gap.m,
          start: centered ? 0 : Gap.l * paragraph.indent.clamp(0, 4),
        ),
        child: Text(
          paragraph.text,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: context.text.bodySmall,
        ),
      ),
    );
  }
}
