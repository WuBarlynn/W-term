import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

/// macOS window buttons. The native titlebar is hidden so tab drags reach
/// Flutter, therefore the traffic lights are drawn here for every app screen.
class MacWindowControlsOverlay extends StatefulWidget {
  const MacWindowControlsOverlay({super.key});

  @override
  State<MacWindowControlsOverlay> createState() =>
      _MacWindowControlsOverlayState();
}

class _MacWindowControlsOverlayState extends State<MacWindowControlsOverlay>
    with WindowListener {
  bool fullScreen = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    unawaited(_sync());
  }

  Future<void> _sync() async {
    try {
      final value = await windowManager.isFullScreen();
      if (mounted && value != fullScreen) setState(() => fullScreen = value);
    } catch (_) {
      // The buttons remain usable when window state is unavailable.
    }
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowEnterFullScreen() {
    if (mounted) setState(() => fullScreen = true);
  }

  @override
  void onWindowLeaveFullScreen() {
    if (mounted) setState(() => fullScreen = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isMacOS || fullScreen) return const SizedBox.shrink();
    return const Positioned(left: 8, top: 7, child: MacTrafficLights());
  }
}

class MacTrafficLights extends StatefulWidget {
  const MacTrafficLights({super.key});

  @override
  State<MacTrafficLights> createState() => _MacTrafficLightsState();
}

class _MacTrafficLightsState extends State<MacTrafficLights> {
  bool hovered = false;

  Future<void> _zoom() async {
    try {
      final fullScreen = await windowManager.isFullScreen();
      await windowManager.setFullScreen(!fullScreen);
    } catch (_) {
      // Keep the window usable if the platform rejects the transition.
    }
  }

  Widget _dot({
    required Key key,
    required Color color,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    label: tooltip,
    child: GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 20,
        height: 20,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: hovered
                ? Icon(icon, size: 8, color: const Color(0x99000000))
                : null,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => hovered = true),
    onExit: (_) => setState(() => hovered = false),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _dot(
          key: const ValueKey('mac-close'),
          color: const Color(0xffff5f57),
          icon: Icons.close,
          tooltip: '关闭',
          onTap: windowManager.close,
        ),
        _dot(
          key: const ValueKey('mac-minimize'),
          color: const Color(0xfffebc2e),
          icon: Icons.remove,
          tooltip: '最小化',
          onTap: windowManager.minimize,
        ),
        _dot(
          key: const ValueKey('mac-zoom'),
          color: const Color(0xff28c840),
          icon: Icons.open_in_full,
          tooltip: '全屏',
          onTap: _zoom,
        ),
      ],
    ),
  );
}

/// Moves the window while a pointer is held in a designated drag region.
/// Native titlebar dragging is disabled, so this also works on the borderless
/// macOS window and never steals gestures from tabs.
class MacWindowMover {
  Offset? _windowStart;
  Offset? _pointerStart;
  Offset? _pending;
  bool _sending = false;
  bool active = false;

  Future<void> start(Offset globalPosition) async {
    active = true;
    _pointerStart = globalPosition;
    _windowStart = null;
    _pending = null;
    try {
      _windowStart = await windowManager.getPosition();
    } catch (_) {
      active = false;
    }
  }

  void update(Offset globalPosition) {
    if (!active) return;
    final start = _windowStart;
    final pointer = _pointerStart;
    if (start == null || pointer == null) return;
    _pending = start + (globalPosition - pointer);
    if (!_sending) unawaited(_drain());
  }

  Future<void> _drain() async {
    _sending = true;
    while (_pending != null) {
      final target = _pending!;
      _pending = null;
      try {
        await windowManager.setPosition(target);
      } catch (_) {
        // Stop moving if the platform rejects the position.
        break;
      }
    }
    _sending = false;
  }

  void end() {
    active = false;
    _windowStart = null;
    _pointerStart = null;
    _pending = null;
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
class MacWindowDragArea extends StatefulWidget {
  final Widget child;
  const MacWindowDragArea({super.key, required this.child});

  @override
  State<MacWindowDragArea> createState() => _MacWindowDragAreaState();
}

class _MacWindowDragAreaState extends State<MacWindowDragArea> {
  final mover = MacWindowMover();

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onPanStart: (details) => unawaited(mover.start(details.globalPosition)),
    onPanUpdate: (details) => mover.update(details.globalPosition),
    onPanEnd: (_) => mover.end(),
    onPanCancel: mover.end,
    onDoubleTap: () => unawaited(macToggleWindowZoom()),
    child: widget.child,
  );
}
