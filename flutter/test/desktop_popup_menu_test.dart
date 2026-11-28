import 'package:camellia_remote_app/desktop/widgets/material_mod_popup_menu.dart'
    as mod_menu;
import 'package:camellia_remote_app/desktop/widgets/popup_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  testWidgets('open menus follow changing action and submenu availability', (
    tester,
  ) async {
    for (final kind in ['button', 'switch', 'radio', 'subradio', 'submenu']) {
      final enabled = true.obs;
      var calls = 0;
      var selected = false;
      var radio = 'old';
      final action = MenuEntryButton<String>(
        enabled: enabled,
        proc: () => calls++,
        childBuilder: (style) => Text('Action', style: style),
      );
      final MenuEntryBase<String> entry;
      switch (kind) {
        case 'switch':
          entry = MenuEntrySwitch<String>(
            switchType: SwitchType.scheckbox,
            text: 'Action',
            enabled: enabled,
            getter: () async => selected,
            setter: (value) async {
              selected = value;
              calls++;
            },
          );
        case 'radio':
        case 'subradio':
          final options = [
            MenuEntryRadioOption(
              text: 'Action',
              value: 'new',
              enabled: enabled,
            ),
          ];
          if (kind == 'radio') {
            entry = MenuEntryRadios<String>(
              text: 'Options',
              optionsGetter: () => options,
              curOptionGetter: () async => radio,
              optionSetter: (_, value) async {
                radio = value;
                calls++;
              },
            );
          } else {
            entry = MenuEntrySubRadios<String>(
              text: 'Options',
              optionsGetter: () => options,
              curOptionGetter: () async => radio,
              optionSetter: (_, value) async {
                radio = value;
                calls++;
              },
            );
          }
        case 'submenu':
          entry = MenuEntrySubMenu<String>(
            text: 'Options',
            enabled: enabled,
            entries: [action],
          );
        default:
          entry = action;
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => mod_menu.showMenu<String>(
                  context: context,
                  position: const RelativeRect.fromLTRB(10, 10, 10, 10),
                  items: entry.build(context, const MenuConfig()),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      if (kind == 'subradio') {
        await tester.tap(find.text('Options'));
        await tester.pumpAndSettle();
      }
      enabled.value = false;
      await tester.pumpAndSettle();
      await tester.tap(
        find.text(kind == 'submenu' ? 'Options' : 'Action'),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(calls, 0, reason: kind);
      if (kind == 'submenu') expect(find.text('Action'), findsNothing);
      enabled.value = true;
      await tester.pumpAndSettle();
      if (kind == 'submenu') {
        await tester.tap(find.text('Options'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Action'));
      await tester.pumpAndSettle();
      expect(calls, 1, reason: kind);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('desktop command menu is bounded and has one action layer', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(460, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Align(
              alignment: Alignment.topRight,
              child: FilledButton(
                onPressed: () {
                  mod_menu.showMenu<String>(
                    context: context,
                    position: const RelativeRect.fromLTRB(448, 20, 12, 780),
                    items:
                        MenuEntryButton<String>(
                          dismissOnClicked: true,
                          proc: () => selected = true,
                          childBuilder: (style) =>
                              Text('Connect', style: style),
                        ).build(
                          context,
                          const MenuConfig(
                            commonColor: Colors.blue,
                            height: CustomPopupMenuTheme.height,
                            dividerHeight: CustomPopupMenuTheme.dividerHeight,
                          ),
                        ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final menuItem = find.byType(mod_menu.PopupMenuItem<String>);
    expect(menuItem, findsOneWidget);
    expect(
      find.descendant(of: menuItem, matching: find.byType(TextButton)),
      findsNothing,
    );
    final menuSize = tester.getSize(find.byType(ListBody));
    expect(menuSize.width, inInclusiveRange(224, 320));
    expect(
      tester.getTopRight(find.byType(ListBody)).dx,
      lessThanOrEqualTo(448),
    );

    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(selected, isTrue);
    expect(find.text('Connect'), findsNothing);
  });
}
