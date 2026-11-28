import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:camellia_remote_app/common.dart';
import 'package:camellia_remote_app/main.dart';
import 'package:camellia_remote_app/models/platform_model.dart';

void main() {
  testWidgets('native startup failure reveals an opaque, closable window', (
    tester,
  ) async {
    isTest = true;
    kWindowId = null;
    final calls = <MethodCall>[];
    const channel = MethodChannel('window_manager');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      if (call.method.startsWith('is')) return false;
      if (call.method == 'getBounds') {
        return {'x': 0.0, 'y': 0.0, 'width': 600.0, 'height': 420.0};
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    const screenChannel = MethodChannel('screen_retriever');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      screenChannel,
      (call) async {
        if (call.method == 'getPrimaryDisplay') {
          return {
            'id': 0,
            'size': {'width': 1920.0, 'height': 1080.0},
          };
        }
        if (call.method == 'getAllDisplays') return {'displays': <dynamic>[]};
        return {'x': 0.0, 'y': 0.0};
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        screenChannel,
        null,
      ),
    );

    await showStartupFailure(
      const StartupResult.failure(
        StartupStage.libraryLoaded,
        'Library unavailable',
      ),
    );
    await tester.pump();

    expect(find.text('Library unavailable'), findsOneWidget);
    expect(
      calls.map((call) => call.method),
      containsAll(['setPreventClose', 'setOpacity', 'show', 'focus']),
    );
    expect(
      calls.firstWhere((call) => call.method == 'setPreventClose').arguments,
      {'isPreventClose': false},
    );
    expect(calls.firstWhere((call) => call.method == 'setOpacity').arguments, {
      'opacity': 1.0,
    });
  });

  testWidgets('startup failure remains readable in a small scaled viewport', (
    tester,
  ) async {
    isTest = true;
    tester.view.physicalSize = const Size(360, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      StartupErrorFallbackApp(
        stage: 'libraryLoaded',
        error: List.filled(40, 'Library could not be loaded. ').join(),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(Scrollable), findsOneWidget);
  });
}
