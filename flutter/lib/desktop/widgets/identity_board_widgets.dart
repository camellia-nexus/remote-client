import 'package:flutter/material.dart';
import '../../common.dart';
import '../../common/widgets/local_identity.dart';
import '../../ui/glass_components.dart';
import '../pages/connection_page.dart';
export '../../common/widgets/local_identity.dart';

class UnifiedIdentityCard extends StatelessWidget {
  const UnifiedIdentityCard({super.key, this.showStatus = true});
  final bool showStatus;

  @override
  Widget build(BuildContext context) => GlassCard(
    title: translate('Your Desktop'),
    leading: Icon(
      Icons.desktop_windows_outlined,
      color: Theme.of(context).colorScheme.primary,
      size: 22,
    ),
    trailing: showStatus ? const OnlineStatusWidget(compact: true) : null,
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: const [
        IdentityIdBoard(padding: EdgeInsets.zero),
        SizedBox(height: 12),
        IdentityPasswordBoard(padding: EdgeInsets.zero),
      ],
    ),
  );
}
