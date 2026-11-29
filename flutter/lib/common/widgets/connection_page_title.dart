import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../common.dart';

Widget getConnectionPageTitle(BuildContext context, bool isWeb) {
  return Row(
    children: [
      Expanded(
        child: Row(
          children: [
            AutoSizeText(
              translate('Control Remote Desktop'),
              maxLines: 1,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.merge(TextStyle(height: 1)),
            ).marginOnly(right: 4),
            ConnectionFormatsHelp(web: isWeb),
          ],
        ),
      ),
    ],
  );
}

/// The same discoverable hint works with a pointer, keyboard or touch.
class ConnectionFormatsHelp extends StatelessWidget {
  const ConnectionFormatsHelp({super.key, this.web = false});
  final bool web;
  @override
  Widget build(BuildContext context) {
    final hint = translate(
      web ? 'connection_formats_web_tip' : 'connection_formats_native_tip',
    );
    return IconButton(
      tooltip: hint,
      icon: const Icon(Icons.help_outline_rounded, size: 18),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(translate('Connection formats')),
          content: SingleChildScrollView(child: SelectableText(hint)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(translate('Close')),
            ),
          ],
        ),
      ),
    );
  }
}
