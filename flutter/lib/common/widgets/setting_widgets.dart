import 'package:camellia_remote_app/common.dart';
import 'package:camellia_remote_app/consts.dart';
import 'package:camellia_remote_app/ui/camellia_design.dart';
import 'package:camellia_remote_app/ui/glass_components.dart';
import 'package:debounce_throttle/debounce_throttle.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

List<Widget> ServerConfigImportExportWidgets(
  List<TextEditingController> controllers,
  List<RxString> errMsgs, {
  bool Function()? isClosed,
}) {
  Future<void> import() async {
    try {
      final value = await Clipboard.getData(Clipboard.kTextPlain);
      if (isClosed?.call() == true) return;
      final text = value?.text?.trim() ?? '';
      if (text.isEmpty) {
        showToast(translate('Clipboard is empty'));
        return;
      }
      final draft = ServerConfig.decode(text);
      controllers[0].text = draft.idServer;
      if (!isIOS) controllers[1].text = draft.relayServer;
      controllers[2].text = draft.apiServer;
      controllers[3].text = draft.key;
      for (final message in errMsgs) {
        message.value = '';
      }
      showToast(
        translate('Review the server configuration, then select OK to save.'),
      );
    } catch (e) {
      debugPrint('Failed to import server config: $e');
      if (isClosed?.call() != true) {
        showToast(translate('Invalid server configuration'));
      }
    }
  }

  Future<void> export() async {
    if (isClosed?.call() == true) return;
    final text = ServerConfig(
      idServer: controllers[0].text.trim(),
      relayServer: controllers[1].text.trim(),
      apiServer: controllers[2].text.trim(),
      key: controllers[3].text.trim(),
    ).encode();
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (isClosed?.call() != true) {
        showToast(translate('Export server configuration successfully'));
      }
    } catch (e) {
      debugPrint('Failed to export server config: $e');
      if (isClosed?.call() != true) showToast(translate('Failed'));
    }
  }

  return [
    GlassIconButton(
      icon: CamelliaIcons.paste,
      size: 36,
      iconSize: 18,
      tooltip: translate('Import server config'),
      onPressed: import,
    ),
    const SizedBox(width: 6),
    GlassIconButton(
      icon: CamelliaIcons.copy,
      size: 36,
      iconSize: 18,
      tooltip: translate('Export Server Config'),
      onPressed: export,
    ),
  ];
}

List<(String, String)> otherDefaultSettings() {
  final v = <(String, String)>[
    ('View Mode', kOptionViewOnly),
    if (isDesktop || isWebDesktop) ('show_monitors_tip', kKeyShowMonitorsToolbar),
    if (isDesktop || isWebDesktop) ('Collapse toolbar', kOptionCollapseToolbar),
    ('Show remote cursor', kOptionShowRemoteCursor),
    ('Follow remote cursor', kOptionFollowRemoteCursor),
    ('Follow remote window focus', kOptionFollowRemoteWindow),
    if (isDesktop || isWebDesktop) ('Zoom cursor', kOptionZoomCursor),
    ('Show quality monitor', kOptionShowQualityMonitor),
    if (!isWeb) ('Mute', kOptionDisableAudio),
    if (isDesktop) ('Enable file copy and paste', kOptionEnableFileCopyPaste),
    ('Disable clipboard', kOptionDisableClipboard),
    ('Lock after session end', kOptionLockAfterSessionEnd),
    ('Privacy mode', kOptionPrivacyMode),
    ('Reverse mouse wheel', kKeyReverseMouseWheel),
    ('swap-left-right-mouse', kOptionSwapLeftRightMouse),
    if (isDesktop)
      (
        'Show displays as individual windows',
        kKeyShowDisplaysAsIndividualWindows,
      ),
    if (isDesktop)
      (
        'Use all my displays for the remote session',
        kKeyUseAllMyDisplaysForTheRemoteSession,
      ),
    ('Keep terminal sessions on disconnect', kOptionTerminalPersistent),
  ];

  return v;
}

class TrackpadSpeedWidget extends StatefulWidget {
  final SimpleWrapper<int> value;
  // If null, no debouncer will be applied.
  final Function(int)? onDebouncer;

  const TrackpadSpeedWidget({
    super.key,
    required this.value,
    this.onDebouncer,
  });

  @override
  TrackpadSpeedWidgetState createState() => TrackpadSpeedWidgetState();
}

class TrackpadSpeedWidgetState extends State<TrackpadSpeedWidget> {
  static final RegExp _kTrackpadSpeedRegex = RegExp(r'^$|^[0-9]{1,4}$');
  final TextEditingController _controller = TextEditingController();
  late final Debouncer<int> debouncerSpeed;

  set value(int v) => widget.value.value = v;
  int get value => widget.value.value;

  void updateValue(int newValue) {
    setState(() {
      value = newValue.clamp(kMinTrackpadSpeed, kMaxTrackpadSpeed);
      _controller.text = value.toString();
      if (widget.onDebouncer != null) {
        debouncerSpeed.setValue(value);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    debouncerSpeed = Debouncer<int>(
      const Duration(milliseconds: 1000),
      onChanged: widget.onDebouncer,
      initialValue: widget.value.value,
    );
  }

  @override
  void dispose() {
    debouncerSpeed.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_controller.text.isEmpty) {
      _controller.text = value.toString();
    }
    final clamped = value
        .clamp(kMinTrackpadSpeed, kMaxTrackpadSpeed)
        .toDouble();
    return Row(
      children: [
        Expanded(
          child: Slider(
            value: clamped,
            min: kMinTrackpadSpeed.toDouble(),
            max: kMaxTrackpadSpeed.toDouble(),
            divisions: ((kMaxTrackpadSpeed - kMinTrackpadSpeed) / 10).round(),
            onChanged: (double v) => updateValue(v.round()),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 78,
          child: GlassInput(
            controller: _controller,
            tabularNums: true,
            showClearButton: false,
            minHeight: 38,
            keyboardType: TextInputType.number,
            inputFormatters: [
              TextInputFormatter.withFunction(
                (oldValue, newValue) =>
                    _kTrackpadSpeedRegex.hasMatch(newValue.text)
                    ? newValue
                    : oldValue,
              ),
            ],
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 0,
            ),
            trailing: Text(
              '%',
              style: CamelliaTypography.tabular(
                theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            onSubmitted: (text) {
              final v = int.tryParse(text);
              if (v != null) {
                updateValue(v);
              } else {
                _controller.text = value.toString();
              }
            },
          ),
        ),
      ],
    );
  }
}
