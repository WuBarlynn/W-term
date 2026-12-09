import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

const _windowChannel = MethodChannel('dev.wterm/window');

/// Starts an AppKit mouse-tracking loop for region-aware window dragging.
/// Flutter only decides whether the pointer is on a tab; the native monitor
/// moves the frame directly, avoiding channel round-trip jitter.
Future<void> beginNativeWindowDrag() async {
  if (!Platform.isMacOS) return;
  try {
    await _windowChannel.invokeMethod<void>('beginDrag');
  } catch (_) {
    // Keep the window usable if the native channel is unavailable.
  }
}

Future<void> macToggleWindowZoom() async {
  try {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  } catch (_) {
    // Keep the window usable if the platform rejects the transition.
  }
}

/// Window drag surface used where there are no tabs or controls. Double click
/// mirrors the macOS titlebar zoom behavior.
class MacWindowDragArea extends StatelessWidget {
  final Widget child;
  const MacWindowDragArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (event.buttons & kPrimaryButton != 0) {
        unawaited(beginNativeWindowDrag());
      }
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: () => unawaited(macToggleWindowZoom()),
      child: child,
    ),
  );
}
