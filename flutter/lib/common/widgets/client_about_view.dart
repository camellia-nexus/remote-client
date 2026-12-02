import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../common.dart' hide Dialog;
import '../../models/platform_model.dart';
import '../../ui/camellia_design.dart';
import '../../ui/glass_components.dart';
import 'brand_shell.dart';

const _sourceHome = String.fromEnvironment(
  'CAMELLIA_REMOTE_DOCS_HOME_URL',
  defaultValue: 'https://github.com/camellia-nexus/remote-client',
);

Future<void> showClientAbout(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) =>
      ClientAboutDialog(onClose: () => Navigator.of(context).pop()),
);

Future<void> showFullValueDialog(
  BuildContext context,
  String title,
  String value,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    scrollable: true,
    content: SelectableText(value),
    actions: [
      TextButton.icon(
        icon: const Icon(Icons.copy_rounded, size: 18),
        label: Text(translate('Copy')),
        onPressed: () async {
          try {
            await Clipboard.setData(ClipboardData(text: value));
            showToast(translate('Copied'), tone: AppTone.success);
          } catch (error) {
            showToast(
              formatUserFriendlyError(error.toString()),
              tone: AppTone.danger,
            );
          }
        },
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(translate('Close')),
      ),
    ],
  ),
);

class ClientAboutDialog extends StatelessWidget {
  const ClientAboutDialog({super.key, required this.onClose});
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: math.min(536, size.width - 32),
        child: ClientAboutView(onClose: onClose),
      ),
    );
  }
}

class _AboutInfo {
  const _AboutInfo(this.version, this.date, this.fingerprint);
  final String version;
  final String date;
  final String fingerprint;
}

/// A fixed overview shared by desktop, mobile and Web. Long content has its own route.
class ClientAboutView extends StatefulWidget {
  const ClientAboutView({super.key, this.onClose});
  final VoidCallback? onClose;
  @override
  State<ClientAboutView> createState() => _ClientAboutViewState();
}

class _ClientAboutViewState extends State<ClientAboutView> {
  late Future<_AboutInfo> _info;
  @override
  void initState() {
    super.initState();
    _info = _load();
  }

  Future<_AboutInfo> _load() async {
    final version = await bind.mainGetVersion();
    final date = await bind.mainGetBuildDate();
    final fingerprint = await bind.mainGetFingerprint();
    return _AboutInfo(version, date, fingerprint);
  }

  Future<void> _copy(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) showToast(translate('Copied'));
    } catch (_) {
      if (mounted) showToast(translate('Could not copy to clipboard'));
    }
  }

  Future<void> _openLink(String url) async {
    try {
      if (await launchUrl(Uri.parse(url))) return;
    } catch (_) {}
    if (mounted) showToast(translate('Failed'));
  }

  void _details(_AboutInfo data) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(translate('Details')),
      scrollable: true,
      content: SelectionArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _AboutFact(label: translate('Version'), value: data.version),
            const SizedBox(height: 16),
            _AboutFact(label: translate('Build Date'), value: data.date),
            if (data.fingerprint.isNotEmpty) ...[
              const SizedBox(height: 16),
              _AboutFact(
                label: translate('Fingerprint'),
                value: data.fingerprint,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _copy(
            '$appName ${data.version}\n${data.date}\n${data.fingerprint}',
          ),
          child: Text(translate('Copy Diagnostics')),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(translate('Close')),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<_AboutInfo>(
    future: _info,
    builder: (context, snapshot) => LayoutBuilder(
      builder: (context, constraints) {
        final data = snapshot.data;
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final largeText = MediaQuery.textScalerOf(context).scale(14) > 22;
        final compact =
            constraints.maxWidth < 370 ||
            constraints.maxHeight < 332 ||
            largeText;
        final dense =
            constraints.maxHeight < (largeText ? 520 : 280) ||
            constraints.maxWidth < 310;
        final padding = compact ? 12.0 : 20.0;

        Widget action(IconData icon, String label, VoidCallback? callback) {
          return dense
              ? IconButton(
                  icon: Icon(icon),
                  tooltip: label,
                  onPressed: callback,
                )
              : Tooltip(
                  message: label,
                  excludeFromSemantics: true,
                  child: TextButton.icon(
                    onPressed: callback,
                    icon: Icon(icon, size: 18),
                    label: Text(label),
                  ),
                );
        }

        return Align(
          alignment: Alignment.topCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 588),
            child: Padding(
              padding: EdgeInsets.all(padding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GlassSurface(
                    layer: CamelliaGlassLayer.floating,
                    padding: EdgeInsets.all(padding),
                    enableBlur: false,
                    showShadow: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            CamelliaBrandMark(
                              size: compact ? 34 : 44,
                              withPlate: true,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    appName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: compact
                                        ? theme.textTheme.titleMedium
                                        : theme.textTheme.headlineSmall,
                                  ),
                                  if (snapshot.hasError)
                                    TextButton.icon(
                                      icon: const Icon(
                                        Icons.refresh_rounded,
                                        size: 16,
                                      ),
                                      onPressed: () =>
                                          setState(() => _info = _load()),
                                      label: Text(translate('Retry')),
                                    )
                                  else
                                    SelectableText(
                                      data == null ? '—' : 'v${data.version}',
                                      maxLines: 1,
                                      style: CamelliaTypography.tabular(
                                        theme.textTheme.bodyMedium?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (widget.onClose != null)
                              IconButton(
                                tooltip: translate('Close'),
                                icon: const Icon(CamelliaIcons.close),
                                onPressed: widget.onClose,
                              ),
                          ],
                        ),
                        if (!compact && data != null) ...[
                          const SizedBox(height: 12),
                          Divider(height: 1, color: scheme.outlineVariant),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: _AboutFact(
                                  label: translate('Build Date'),
                                  value: data.date,
                                  maxLines: 1,
                                ),
                              ),
                              if (data.fingerprint.isNotEmpty) ...[
                                const SizedBox(width: 16),
                                Expanded(
                                  child: _AboutFact(
                                    label: translate('Fingerprint'),
                                    value: data.fingerprint,
                                    maxLines: 1,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 4,
                    runSpacing: 2,
                    children: [
                      action(
                        Icons.info_outline_rounded,
                        translate('Details'),
                        data == null ? null : () => _details(data),
                      ),
                      action(
                        Icons.copyright_outlined,
                        translate('License'),
                        () => showLicensePage(
                          context: context,
                          applicationName: appName,
                          applicationVersion: data?.version,
                          applicationLegalese: 'GNU AGPL-3.0-only',
                        ),
                      ),
                      action(
                        Icons.privacy_tip_outlined,
                        translate('Privacy Statement'),
                        () =>
                            _openLink('$_sourceHome/blob/main/docs/privacy.md'),
                      ),
                      action(
                        Icons.open_in_new_rounded,
                        translate('Website'),
                        () => _openLink(_sourceHome),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _AboutFact extends StatelessWidget {
  const _AboutFact({required this.label, required this.value, this.maxLines});

  final String label;
  final String value;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 3),
        Tooltip(
          message: value,
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: value.isEmpty || maxLines == null
                ? null
                : () => showFullValueDialog(context, label, value),
            child: Text(
              value.isEmpty ? '—' : value,
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
              style: CamelliaTypography.tabular(theme.textTheme.bodyMedium),
            ),
          ),
        ),
      ],
    );
  }
}
