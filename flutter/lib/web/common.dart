import 'dart:js_interop';

import 'package:camellia_remote_app/web/js_interop_bridge.dart' as js;
import 'package:web/web.dart' as web;
// cycle imports, maybe we can improve this
import 'package:camellia_remote_app/consts.dart';

final isAndroid_ = false;
final isIOS_ = false;
final isWindows_ = false;
final isMacOS_ = false;
final isLinux_ = false;
final isWeb_ = true;
final isWebDesktop_ = !js.context.callMethod('isMobile');

final isDesktop_ = false;

String get screenInfo_ => js.context.callMethod('getByName', ['screen_info']);

final _localOs = js.context.callMethod('getByName', ['local_os', '']);
final isWebOnWindows_ = _localOs == kPeerPlatformWindows;
final isWebOnLinux_ = _localOs == kPeerPlatformLinux;
final isWebOnMacOS_ = _localOs == kPeerPlatformMacOS;

Future<bool> enterBrowserSessionFullscreen() async {
  final root = web.document.documentElement;
  if (root == null ||
      !web.document.fullscreenEnabled ||
      web.document.fullscreenElement != null) {
    return false;
  }
  try {
    await root.requestFullscreen().toDart;
    return true;
  } catch (_) {
    // Links and embedded browsers can open a session without a user gesture.
    return false;
  }
}

Future<void> exitBrowserSessionFullscreen() async {
  if (web.document.fullscreenElement != web.document.documentElement) return;
  try {
    await web.document.exitFullscreen().toDart;
  } catch (_) {
    // The browser may already have exited fullscreen.
  }
}
