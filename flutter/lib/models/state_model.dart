import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:camellia_remote_app/common.dart';
import 'package:get/get.dart';

import '../consts.dart';
import '../ui/glass_components.dart';
import './platform_model.dart';

enum SvcStatus {
  stopped,
  connecting,
  ready,
  retrying,
  unavailable,
  actionRequired,
}

class NetworkStatus {
  const NetworkStatus({
    this.state = SvcStatus.connecting,
    this.reason = 'none',
    this.retryAfter = 0,
  });
  final SvcStatus state;
  final String reason;
  final int retryAfter;

  factory NetworkStatus.fromJson(Map<String, dynamic> value) => NetworkStatus(
    state: switch (value['state']) {
      'stopped' => SvcStatus.stopped,
      'connecting' => SvcStatus.connecting,
      'ready' => SvcStatus.ready,
      'retrying' => SvcStatus.retrying,
      'action_required' => SvcStatus.actionRequired,
      _ => SvcStatus.unavailable,
    },
    reason: value['reason'] as String? ?? 'ipc_unavailable',
    retryAfter: (value['retry_after_seconds'] as num?)?.toInt() ?? 0,
  );

  bool get isReady => state == SvcStatus.ready;
  String get label => translate(
    reason == 'outbound_only'
        ? 'network_outbound_only'
        : switch (state) {
            SvcStatus.stopped => 'Service is not running',
            SvcStatus.connecting => 'network_connecting',
            SvcStatus.ready => 'Ready',
            SvcStatus.retrying => 'network_retrying',
            SvcStatus.unavailable => 'network_unavailable',
            SvcStatus.actionRequired =>
              reason == 'needs_deployment'
                  ? 'network_needs_deployment'
                  : 'network_action_required',
          },
  );
  String get description {
    final key = switch (reason) {
      'identity_unreachable' => 'network_identity_unreachable',
      'timeout' => 'network_timeout',
      'connection_refused' => 'network_connection_refused',
      'invalid_key' || 'key_mismatch' => 'network_key_mismatch',
      'api_unavailable' => 'network_api_unavailable',
      'needs_deployment' => 'network_deployment_tip',
      'authorization_revoked' => 'network_authorization_revoked',
      'invalid_authorization' => 'network_invalid_authorization',
      'configuration_error' => 'network_configuration_error',
      'ipc_unavailable' => 'network_ipc_unavailable',
      _ => '',
    };
    final detail = key.isEmpty ? label : translate(key);
    return retryAfter > 0
        ? '$detail\n${translate('network_retry_after').replaceAll('{}', '$retryAfter')}'
        : detail;
  }

  GlassBadgeTone get tone => switch (state) {
    SvcStatus.ready =>
      reason == 'api_unavailable'
          ? GlassBadgeTone.warning
          : GlassBadgeTone.online,
    SvcStatus.connecting => GlassBadgeTone.connecting,
    SvcStatus.stopped ||
    SvcStatus.retrying ||
    SvcStatus.actionRequired => GlassBadgeTone.warning,
    SvcStatus.unavailable => GlassBadgeTone.danger,
  };
  @override
  bool operator ==(Object other) =>
      other is NetworkStatus &&
      state == other.state &&
      reason == other.reason &&
      retryAfter == other.retryAfter;
  @override
  int get hashCode => Object.hash(state, reason, retryAfter);
}

class StateGlobal {
  int _windowId = -1;
  final RxBool _fullscreen = false.obs;
  bool _isMinimized = false;
  final RxBool isMaximized = false.obs;
  final RxBool _showTabBar = true.obs;
  final RxDouble _resizeEdgeSize = RxDouble(windowResizeEdgeSize);
  final RxDouble _windowBorderWidth = RxDouble(kWindowBorderWidth);
  final RxBool showRemoteToolBar = false.obs;
  final networkStatus = const NetworkStatus().obs;
  final RxInt videoConnCount = 0.obs;
  final RxBool isFocused = false.obs;
  // for mobile and web
  bool isInMainPage = true;
  bool isWebVisible = true;

  final isPortrait = false.obs;

  String _inputSource = '';

  // Track relative mouse mode state for each peer connection.
  // Key: peerId, Value: true if relative mouse mode is active.
  // Note: This is session-only runtime state, NOT persisted to config.
  final RxMap<String, bool> relativeMouseModeState = <String, bool>{}.obs;

  // Use for desktop -> remote toolbar -> resolution
  final Map<String, Map<int, String?>> _lastResolutionGroupValues = {};

  int get windowId => _windowId;
  RxBool get fullscreen => _fullscreen;
  bool get isMinimized => _isMinimized;
  double get tabBarHeight => fullscreen.isTrue ? 0 : kDesktopRemoteTabBarHeight;
  RxBool get showTabBar => _showTabBar;
  RxDouble get resizeEdgeSize => _resizeEdgeSize;
  RxDouble get windowBorderWidth => _windowBorderWidth;

  resetLastResolutionGroupValues(String peerId) {
    _lastResolutionGroupValues[peerId] = {};
  }

  setLastResolutionGroupValue(
    String peerId,
    int currentDisplay,
    String? value,
  ) {
    if (!_lastResolutionGroupValues.containsKey(peerId)) {
      _lastResolutionGroupValues[peerId] = {};
    }
    _lastResolutionGroupValues[peerId]![currentDisplay] = value;
  }

  String? getLastResolutionGroupValue(String peerId, int currentDisplay) {
    return _lastResolutionGroupValues[peerId]?[currentDisplay];
  }

  setWindowId(int id) => _windowId = id;
  setMaximized(bool v) {
    if (!_fullscreen.isTrue) {
      if (isMaximized.value != v) {
        isMaximized.value = v;
        refreshResizeEdgeSize();
      }
      if (!isMacOS) {
        _windowBorderWidth.value = v ? 0 : kWindowBorderWidth;
      }
    }
  }

  setMinimized(bool v) => _isMinimized = v;

  setFullscreen(bool v, {bool procWnd = true}) {
    if (_fullscreen.value != v) {
      _fullscreen.value = v;
      _showTabBar.value = !_fullscreen.value;
      if (isWebDesktop) {
        procFullscreenWeb();
      } else {
        procFullscreenNative(procWnd);
      }
    }
  }

  procFullscreenWeb() {
    final isFullscreen = ffiGetByName('fullscreen') == 'Y';
    String fullscreenValue = '';
    if (isFullscreen && _fullscreen.isFalse) {
      fullscreenValue = 'N';
    } else if (!isFullscreen && fullscreen.isTrue) {
      fullscreenValue = 'Y';
    }
    if (fullscreenValue.isNotEmpty) {
      ffiSetByName('fullscreen', fullscreenValue);
    }
  }

  procFullscreenNative(bool procWnd) {
    refreshResizeEdgeSize();
    print("fullscreen: $fullscreen, resizeEdgeSize: ${_resizeEdgeSize.value}");
    _windowBorderWidth.value = fullscreen.isTrue ? 0 : kWindowBorderWidth;
    if (procWnd) {
      final wc = WindowController.fromWindowId(windowId);
      wc.setFullscreen(_fullscreen.isTrue).then((_) {
        // We remove the redraw (width + 1, height + 1), because this issue cannot be reproduced.
        // https://github.com/rustdesk/rustdesk/issues/9675
      });
    }
  }

  refreshResizeEdgeSize() => _resizeEdgeSize.value = fullscreen.isTrue
      ? kFullScreenEdgeSize
      : isMaximized.isTrue
      ? kMaximizeEdgeSize
      : windowResizeEdgeSize;

  String getInputSource({bool force = false}) {
    if (force || _inputSource.isEmpty) {
      _inputSource = bind.mainGetInputSource();
    }
    return _inputSource;
  }

  setInputSource(SessionID sessionId, String v) async {
    await bind.mainSetInputSource(sessionId: sessionId, value: v);
    _inputSource = bind.mainGetInputSource();
  }

  StateGlobal._() {
    if (isWebDesktop) {
      platformFFI.setFullscreenCallback((v) {
        _fullscreen.value = v;
      });
    }
  }

  static final StateGlobal instance = StateGlobal._();
}

// This final variable is initialized when the first time it is accessed.
final stateGlobal = StateGlobal.instance;
