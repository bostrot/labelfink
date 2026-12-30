import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Wait for this before every step that makes a picture.
///
/// Without a window Android has nothing to draw on. Flutter 3.50 on OpenGL ES
/// then keeps a picture that was on its way in a queue, frees its memory, and
/// ends the whole app with the next picture, or when the window is back
/// (`BlitCopyBufferToTextureCommandGLES`). A running print job would end too.
/// From "inactive" on the window may go at any moment.
Future<void> inSight() async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  bool isThere() => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed => true,
    _ => false,
  };
  if (isThere()) return;
  final back = Completer<void>();
  final life = AppLifecycleListener(
    onStateChange: (_) {
      if (isThere() && !back.isCompleted) back.complete();
    },
  );
  await back.future;
  life.dispose();
}
