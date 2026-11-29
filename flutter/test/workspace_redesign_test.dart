import 'package:camellia_remote_app/common.dart';
import 'package:camellia_remote_app/common/widgets/client_about_view.dart';
import 'package:camellia_remote_app/common/widgets/peer_card.dart';
import 'package:camellia_remote_app/common/widgets/peers_view.dart';
import 'package:camellia_remote_app/desktop/pages/desktop_home_page.dart';
import 'package:camellia_remote_app/models/peer_tab_model.dart';
import 'package:camellia_remote_app/ui/glass_components.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'e2e/harness/test_app_harness.dart';

void main() {
  setUp(TestAppHarness.setUp);

  testWidgets(
    'single-line fields align text with their leading and trailing actions',
    (tester) async {
      addTearDown(() => TestAppHarness.tearDown(tester));
      const iconKey = ValueKey('input-leading');
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await TestAppHarness.pumpWidget(
        tester,
        child: Center(
          child: SizedBox(
            width: 280,
            child: GlassInput(
              controller: controller,
              hintText: 'Password',
              leading: const Icon(Icons.lock_outline, key: iconKey),
              trailing: const SizedBox.square(
                dimension: 48,
                child: Icon(Icons.visibility_outlined),
              ),
            ),
          ),
        ),
      );
      final editable = find.byType(EditableText);
      final emptyWidth = tester.getSize(editable).width;
      final baseline = tester.getCenter(find.byKey(iconKey)).dy;
      expect(tester.getCenter(editable).dy, closeTo(baseline, 0.5));
      await tester.enterText(find.byType(TextField), 'Test123');
      await tester.pump();
      expect(tester.getCenter(editable).dy, closeTo(baseline, 0.5));
      expect(tester.getSize(editable).width, closeTo(emptyWidth, 0.5));
      await TestAppHarness.tearDown(tester);
    },
  );

  testWidgets(
    'device tiles retain their size at column transitions and center hover actions',
    (tester) async {
      addTearDown(() => TestAppHarness.tearDown(tester));
      final previousMode = peerCardUiType.value;
      addTearDown(() => peerCardUiType.value = previousMode);
      peerCardUiType.value = PeerUiType.grid;
      await TestAppHarness.pumpWidget(
        tester,
        surfaceSize: const Size(529, 500),
        child: RecentPeersView(),
      );
      final cards = find.byType(RecentPeerCard);
      expect(cards, findsNWidgets(2));
      for (final (mode, threshold) in [
        (PeerUiType.grid, 530.0),
        (PeerUiType.tile, 612.0),
      ]) {
        peerCardUiType.value = mode;
        await tester.binding.setSurfaceSize(Size(threshold - 1, 500));
        await tester.pump(const Duration(milliseconds: 250));
        final before = tester.getSize(cards.first);
        final firstLeft = tester.getTopLeft(cards.first).dx;
        expect(
          tester.getTopLeft(cards.last).dy,
          greaterThan(tester.getTopLeft(cards.first).dy),
        );
        await tester.binding.setSurfaceSize(Size(threshold + 1, 500));
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.getSize(cards.first), before);
        expect(tester.getTopLeft(cards.first).dx, closeTo(firstLeft, 0.01));
        expect(
          tester.getTopLeft(cards.last).dy,
          closeTo(tester.getTopLeft(cards.first).dy, 0.01),
        );
        expect(tester.takeException(), isNull);
      }
      peerCardUiType.value = PeerUiType.grid;
      await tester.pump();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(cards.first));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final connect = find.descendant(
        of: cards.first,
        matching: find.byTooltip('Connect'),
      );
      final favorite = find.descendant(
        of: cards.first,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              (widget.message == 'Add to Favorites' ||
                  widget.message == 'Remove from Favorites'),
        ),
      );
      final actionsCenter =
          (tester.getCenter(connect).dx + tester.getCenter(favorite).dx) / 2;
      expect(actionsCenter, closeTo(tester.getCenter(cards.first).dx, 0.5));
      await mouse.removePointer();
      await TestAppHarness.tearDown(tester);
    },
  );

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
      expect(tester.takeException(), isNull);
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
