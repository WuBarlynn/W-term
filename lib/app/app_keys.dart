import 'package:flutter/material.dart';

/// Root navigator and messenger used by background file transfers that may
/// outlive the file pane which started them.
final appNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'wterm-root-navigator',
);
final appScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>(
  debugLabel: 'wterm-root-messenger',
);

/// Set by the mounted workspace when it can show the close confirmation.
Future<void> Function()? appWindowCloseHandler;
