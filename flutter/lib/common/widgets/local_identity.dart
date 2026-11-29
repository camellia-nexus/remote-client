import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../common.dart';
import '../../models/server_model.dart';
import '../../models/platform_model.dart';
import '../../ui/camellia_design.dart';
import '../../ui/glass_components.dart';

/// Clipboard feedback is committed only after the platform accepts the write.
class AppCopyFeedbackButton extends StatefulWidget {
  const AppCopyFeedbackButton({
    super.key,
    required this.text,
    required this.tooltip,
    this.copiedTooltip,
    this.size = 34,
    this.iconSize = 18,
  });
  final String text;
  final String tooltip;
  final String? copiedTooltip;
  final double size;
  final double iconSize;

  @override
  State<AppCopyFeedbackButton> createState() => _AppCopyFeedbackButtonState();
}

class _AppCopyFeedbackButtonState extends State<AppCopyFeedbackButton> {
  bool _copied = false;
  bool _busy = false;
  Timer? _timer;

  Future<void> _copy() async {
    if (_busy ||
        widget.text.isEmpty ||
        widget.text == '-' ||
        widget.text == '—' ||
        widget.text == translate('Generating ...')) {
      return;
    }
    _busy = true;
    try {
      await Clipboard.setData(ClipboardData(text: widget.text));
      if (!mounted) return;
      setState(() => _copied = true);
      showToast(translate('Copied'));
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() => _copied = false);
      });
    } catch (_) {
      if (mounted) showToast(translate('Could not copy to clipboard'));
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active =
        widget.text.isNotEmpty &&
        widget.text != '-' &&
        widget.text != '—' &&
        widget.text != translate('Generating ...');
    return IconButton(
      tooltip: _copied
          ? (widget.copiedTooltip ?? translate('Copied'))
          : widget.tooltip,
      constraints: BoxConstraints.tightFor(
        width: isMobile ? 48 : widget.size,
        height: isMobile ? 48 : widget.size,
      ),
      padding: EdgeInsets.zero,
      onPressed: active ? _copy : null,
      icon: Icon(
        _copied ? CamelliaIcons.check : CamelliaIcons.copy,
        size: widget.iconSize,
        color: _copied ? CamelliaGlassTokens.of(context).statusOnline : null,
      ),
    );
  }
}

class IdentityIdBoard extends StatelessWidget {
  const IdentityIdBoard({
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
  });
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) =>
      Padding(padding: padding, child: const _IdCredential());
}

class IdentityPasswordBoard extends StatelessWidget {
  const IdentityPasswordBoard({
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
  });
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) =>
      Padding(padding: padding, child: const _PasswordCredential());
}

class _IdCredential extends StatelessWidget {
  const _IdCredential();
  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: gFFI.serverModel.serverId,
        builder: (context, value, _) => _CredentialSection(
          label: translate('ID'),
          controller: gFFI.serverModel.serverId,
          actions: [
            AppCopyFeedbackButton(
              text: value.text,
              tooltip: translate('Copy ID'),
            ),
          ],
        ),
      );
}

class _PasswordCredential extends StatefulWidget {
  const _PasswordCredential();
  @override
  State<_PasswordCredential> createState() => _PasswordCredentialState();
}

class _PasswordCredentialState extends State<_PasswordCredential> {
  bool _obscure = false;
  bool _refreshing = false;

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await bind.mainUpdateTemporaryPassword();
      await gFFI.serverModel.updatePasswordModel();
      if (mounted) showToast(translate('Refreshed'));
    } catch (_) {
      if (mounted) showToast(translate('Unable to refresh password'));
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: gFFI.serverModel,
    child: Consumer<ServerModel>(
      builder: (context, model, _) {
        final permanent = model.verificationMethod == kUsePermanentPassword;
        final available = model.approveMode != 'click' && !permanent;
        return ValueListenableBuilder<TextEditingValue>(
          valueListenable: model.serverPasswd,
          builder: (context, value, _) => _CredentialSection(
            label: translate(
              permanent
                  ? 'Permanent Password'
                  : available
                  ? 'One-time Password'
                  : 'Password',
            ),
            controller: available ? model.serverPasswd : null,
            obscure: available && _obscure,
            actions: available
                ? [
                    IconButton(
                      tooltip: translate(
                        _obscure ? 'Show Password' : 'Hide Password',
                      ),
                      constraints: BoxConstraints.tightFor(
                        width: isMobile ? 48 : 34,
                        height: isMobile ? 48 : 34,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                      ),
                    ),
                    AppCopyFeedbackButton(
                      text: value.text,
                      tooltip: translate('Copy Password'),
                    ),
                    IconButton(
                      tooltip: translate('Refresh Password'),
                      constraints: BoxConstraints.tightFor(
                        width: isMobile ? 48 : 34,
                        height: isMobile ? 48 : 34,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: _refreshing || value.text == '-'
                          ? null
                          : _refresh,
                      icon: _refreshing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(CamelliaIcons.refresh, size: 18),
                    ),
                  ]
                : const [],
          ),
        );
      },
    ),
  );
}

class _CredentialSection extends StatelessWidget {
  const _CredentialSection({
    required this.label,
    required this.actions,
    this.controller,
    this.obscure = false,
  });
  final String label;
  final TextEditingController? controller;
  final List<Widget> actions;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skin = CamelliaGlassTokens.of(context).themeStyle;
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: skin == CamelliaThemeStyle.editorialPaper
            ? Colors.transparent
            : scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(skin.controlRadius),
        border: skin == CamelliaThemeStyle.precisionConsole
            ? Border(left: BorderSide(color: scheme.primary, width: 2))
            : Border.all(color: scheme.outline.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final separateActions =
                constraints.maxWidth < 280 ||
                MediaQuery.textScalerOf(context).scale(14) > 20;
            final field = controller == null
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text('—', style: theme.textTheme.headlineSmall),
                  )
                : TextFormField(
                    controller: controller,
                    readOnly: true,
                    obscureText: obscure,
                    textAlignVertical: TextAlignVertical.center,
                    style: CamelliaTypography.tabular(
                      theme.textTheme.headlineSmall?.copyWith(
                        fontSize: 24,
                        height: 1.35,
                        letterSpacing: 0.8,
                      ),
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      isCollapsed: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 6),
                    ),
                  ).workaroundFreezeLinuxMint();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(child: field),
                    if (!separateActions) ...actions,
                  ],
                ),
                if (separateActions && actions.isNotEmpty)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: actions,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
