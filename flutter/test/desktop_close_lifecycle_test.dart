import 'package:flutter_test/flutter_test.dart';
import 'package:camellia_remote_app/desktop/pages/desktop_home_page.dart';
import 'package:window_manager/window_manager.dart';

import 'e2e/harness/test_app_harness.dart';

void main() {
  setUp(TestAppHarness.setUp);

  testWidgets('overlapping close events hide once and allow a later close', (
    tester,
  ) async {
    TestAppHarness.fakeBridge.localOptions[kOptionCloseToTray] = 'Y';
    await TestAppHarness.pumpWidget(tester, child: const DesktopHomePage());
    final listener =
        tester.state(find.byType(DesktopHomePage)) as WindowListener;
    final before = TestAppHarness.windowController.hideCallCount;
    listener.onWindowClose();
    listener.onWindowClose();
    await tester.pump(const Duration(milliseconds: 100));
    expect(TestAppHarness.windowController.hideCallCount, before + 1);

    listener.onWindowClose();
    await tester.pump(const Duration(milliseconds: 100));
    expect(TestAppHarness.windowController.hideCallCount, before + 2);
    await TestAppHarness.tearDown(tester);
  });
}
