import 'package:camellia_remote_app/common.dart';
import 'package:camellia_remote_app/common/widgets/client_about_view.dart';
import 'package:camellia_remote_app/desktop/pages/desktop_home_page.dart';
import 'package:camellia_remote_app/models/peer_tab_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'e2e/harness/test_app_harness.dart';

void main() {
  setUp(TestAppHarness.setUp);

  testWidgets('home keeps connection input while crossing layout breakpoints', (
    tester,
  ) async {
    addTearDown(() => TestAppHarness.tearDown(tester));
    await TestAppHarness.pumpWidget(tester, child: const DesktopHomePage());
    final input = find
        .byWidgetPredicate((widget) => widget is TextField && !widget.readOnly)
        .first;
    await tester.enterText(input, '123456789/r');
    final controller = tester.widget<TextField>(input).controller!;
    for (final size in [
      const Size(1024, 600),
      const Size(760, 500),
      const Size(600, 400),
      const Size(1440, 900),
    ]) {
      tester.view.physicalSize = size;
      await tester.binding.setSurfaceSize(size);
      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.text, '123 456 789/r');
      expect(tester.takeException(), isNull);
    }
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await TestAppHarness.tearDown(tester);
  });

  testWidgets(
    'address book and accessible devices open and cancel the real login dialog',
    (tester) async {
      addTearDown(() => TestAppHarness.tearDown(tester));
      await TestAppHarness.pumpWidget(
        tester,
        surfaceSize: const Size(760, 500),
        child: const DesktopHomePage(),
      );
      for (final tab in [PeerTabIndex.ab, PeerTabIndex.group]) {
        gFFI.peerTabModel.setCurrentTab(tab.index);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.drag(find.byType(NestedScrollView), const Offset(0, -700));
        await tester.pump(const Duration(milliseconds: 400));
        final login = find.text('Login').last;
        await tester.ensureVisible(login);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(login);
        await tester.pump(const Duration(milliseconds: 400));
        expect(gFFI.dialogManager.activeDialogCount, 1);
        expect(find.byType(TextField), findsWidgets);
        await tester.tap(find.byTooltip('Close').last);
        await tester.pump(const Duration(milliseconds: 400));
        expect(gFFI.dialogManager.activeDialogCount, 0);
        expect(gFFI.userModel.isLogin, isFalse);
        expect(tester.takeException(), isNull);
      }
      await TestAppHarness.tearDown(tester);
    },
  );

  testWidgets(
    'compact about stays fixed with large text and opens separate details',
    (tester) async {
      addTearDown(() => TestAppHarness.tearDown(tester));
      await TestAppHarness.pumpWidget(
        tester,
        surfaceSize: const Size(390, 400),
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: const ClientAboutView(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SingleChildScrollView), findsNothing);
      expect(find.byTooltip('Copy Diagnostics'), findsNothing);
      await tester.tap(find.byTooltip('Details'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('Build Date'), findsOneWidget);
      expect(tester.takeException(), isNull);
      Navigator.of(globalKey.currentContext!).pop();
      await tester.pump(const Duration(milliseconds: 400));
      await TestAppHarness.tearDown(tester);
    },
  );
}
