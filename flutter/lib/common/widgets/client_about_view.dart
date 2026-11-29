import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../common.dart' hide Dialog;
import '../../models/platform_model.dart';
import '../../ui/camellia_design.dart';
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

class ClientAboutDialog extends StatelessWidget {
  const ClientAboutDialog({super.key, required this.onClose});
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: math.min(720, size.width - 32),
        height: math.min(540, size.height - 64),
        child: ClientAboutView(onClose: onClose),
      ),
    );
  }
}

class _AboutInfo {
  const _AboutInfo(this.version, this.date, this.fingerprint, this.license);
  final String version;
  final String date;
  final String fingerprint;
  final String license;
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
    final license = isWeb ? 'GNU AGPL-3.0-only' : await bind.mainGetLicense();
    return _AboutInfo(version, date, fingerprint, license);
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
      content: SingleChildScrollView(
        child: SelectionArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${translate('Version')}: ${data.version}'),
              const SizedBox(height: 16),
              Text('${translate('Build Date')}: ${data.date}'),
              if (data.fingerprint.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('${translate('Fingerprint')}: ${data.fingerprint}'),
              ],
              const SizedBox(height: 20),
              Text(data.license),
            ],
          ),
        ),
      ),
      actions: [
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
    builder: (context, snapshot) {
      final data = snapshot.data;
      final theme = Theme.of(context);
      return Material(
        color: theme.colorScheme.surface,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxHeight < 420 ||
                constraints.maxWidth < 440 ||
                MediaQuery.textScalerOf(context).scale(14) > 20;
            final mark = CamelliaBrandMark(
              size: compact ? 32 : 88,
              withPlate: true,
            );
            final menu = PopupMenuButton<String>(
              tooltip: translate('More'),
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (action) {
                if (data == null) return;
                switch (action) {
                  case 'details':
                    _details(data);
                  case 'version':
                    _copy(data.version);
                  case 'diagnostics':
                    _copy(
                      '$appName ${data.version}\n${data.date}\n${data.fingerprint}',
                    );
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'details',
                  enabled: data != null,
                  child: Text(translate('Details')),
                ),
                PopupMenuItem(
                  value: 'version',
                  enabled: data != null,
                  child: Text(translate('Copy')),
                ),
                PopupMenuItem(
                  value: 'diagnostics',
                  enabled: data != null,
                  child: Text(translate('Copy Diagnostics')),
                ),
              ],
            );
            Widget action(
              IconData icon,
              String label,
              VoidCallback? callback,
            ) => compact
                ? IconButton(
                    tooltip: label,
                    icon: Icon(icon, size: 20),
                    onPressed: callback,
                  )
                : TextButton.icon(
                    onPressed: callback,
                    icon: Icon(icon, size: 18),
                    label: Text(label),
                  );
            return Padding(
              padding: EdgeInsets.all(compact ? 16 : 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      if (compact) ...[
                        mark,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            appName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                      ] else
                        const Spacer(),
                      menu,
                      if (widget.onClose != null)
                        IconButton(
                          tooltip: translate('Close'),
                          icon: const Icon(Icons.close_rounded),
                          onPressed: widget.onClose,
                        ),
                    ],
                  ),
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!compact) ...[
                            mark,
                            const SizedBox(height: 20),
                            Text(
                              appName,
                              style: theme.textTheme.headlineMedium,
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (snapshot.hasError)
                            TextButton.icon(
                              icon: const Icon(Icons.refresh_rounded),
                              onPressed: () => setState(() => _info = _load()),
                              label: Text(translate('Retry')),
                            )
                          else
                            SelectableText(
                              data == null ? '—' : 'v${data.version}',
                              style: CamelliaTypography.tabular(
                                theme.textTheme.titleLarge?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Divider(color: theme.colorScheme.outline),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: compact ? 4 : 12,
                    runSpacing: 4,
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
            );
          },
        ),
      );
    },
  );
}
