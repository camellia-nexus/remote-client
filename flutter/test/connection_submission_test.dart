import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:camellia_remote_app/consts.dart';
import 'package:camellia_remote_app/desktop/pages/connection_page.dart';
import 'package:camellia_remote_app/models/platform_model.dart';

import 'e2e/harness/fake_remote_bridge.dart';
import 'e2e/harness/test_app_harness.dart';

class _FailingPermissionBridge extends FakeRemoteBridge {
  final pending = Completer<void>();
  int permissionWrites = 0;
  String? configuredPeerId;

  @override
  Future<void> mainSetPeerOption({
    required String id,
    required String key,
    required String value,
  }) async {
    if (key == kOptionViewOnly) {
      permissionWrites++;
      configuredPeerId = id;
      await pending.future;
      throw StateError('permission configuration unavailable');
    }
    return super.mainSetPeerOption(id: id, key: key, value: value);
  }
}

void main() {
  setUp(TestAppHarness.setUp);

  testWidgets('view-only failure blocks connection and repeated Enter submission', (
    tester,
  ) async {
    final bridge = _FailingPermissionBridge();
    platformFFI.ffiBind = bridge;
    await TestAppHarness.pumpWidget(
      tester,
      child: const ConnectionPage(showDevices: false),
    );
    await tester.enterText(find.byType(TextField), '123456789/r');
    // Invoke the same public field callback used by keyboard submission, including
    // a queued second Enter before the disabled state has reached the platform.
    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pump();
    final submit = tester
        .widget<TextField>(find.byType(TextField))
        .onSubmitted!;
    submit('123456789/r');
    submit('123456789/r');
    await tester.pump();
    expect(bridge.permissionWrites, 1);
    expect(bridge.configuredPeerId, '123456789');

    bridge.pending.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(bridge.addedSessions, isEmpty);
    expect(find.text('Connection Error'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await TestAppHarness.tearDown(tester);
  });
}
