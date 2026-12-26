import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../core/render/painters/image_painter.dart';
import '../../../../design/pieces.dart';
import '../../../../design/colors.dart';
import '../../../../l10n/l10n.dart';

enum PictureSource { gallery, camera, file }

/// Asks another app for a picture; null when the user backs out. None of
/// these ways needs a permission.
typedef PicturePicker = Future<Uint8List?> Function(PictureSource source);

/// Replaced in tests.
PicturePicker pickPicture = _pick;

/// No picture file of a phone is this large.
const int _mostBytes = 80 << 20;

Future<Uint8List?> _pick(PictureSource source) async {
  final file = switch (source) {
    PictureSource.gallery => await ImagePicker().pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
    ),
    PictureSource.camera => await ImagePicker().pickImage(
      source: ImageSource.camera,
      requestFullMetadata: false,
    ),
    PictureSource.file => await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          mimeTypes: ['image/*'],
          uniformTypeIdentifiers: ['public.image'],
        ),
      ],
    ),
  };
  return file == null ? null : _read(file);
}

/// The photo that was taken while Android had closed the app to make room for
/// the camera; null nearly always.
Future<Uint8List?> takeLostPicture() async {
  final lost = await ImagePicker().retrieveLostData();
  final file = lost.file;
  return file == null ? null : _read(file);
}

Future<Uint8List> _read(XFile file) async {
  try {
    if (await file.length() > _mostBytes) throw const PictureTooLarge();
    return await file.readAsBytes();
  } finally {
    unawaited(_forget(file.path));
  }
}

/// Android hands over a copy. It would stay on the phone for no reason.
Future<void> _forget(String path) async {
  try {
    final folder = await getTemporaryDirectory();
    if (p.isWithin(folder.path, path)) await File(path).delete();
  } on Object catch (error) {
    debugPrint('A copied picture stays in the cache: $error');
  }
}

Future<PictureSource?> askForSource(BuildContext context) =>
    showModalBottomSheet<PictureSource>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: EdgeInsets.only(bottom: context.bottomRoom),
        children: [
          SectionTitle(context.l10n.imageSource),
          Sheet(
            children: [
              for (final (source, icon, name) in [
                (
                  PictureSource.gallery,
                  Icons.photo_library_outlined,
                  context.l10n.imageGallery,
                ),
                (
                  PictureSource.camera,
                  Icons.photo_camera_outlined,
                  context.l10n.imageCamera,
                ),
                (
                  PictureSource.file,
                  Icons.folder_open_rounded,
                  context.l10n.imageFile,
                ),
              ])
                SheetRow(
                  icon: icon,
                  title: name,
                  onTap: () => Navigator.pop(context, source),
                ),
            ],
          ),
        ],
      ),
    );
