import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reminders/app_model.dart';
import 'package:reminders/ui/message.dart';
import 'package:reminders/ui/theme.dart';
import 'package:reminders/ui/update.dart';
import 'package:reminders/updater.dart';

const _releases = 'https://github.com/mikeyaworski/Reminders/releases';

void main() {
  testWidgets('shows where an update comes from', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('reminders/native'),
      (call) async {
        if (call.method == 'openLink') opened.add(call.arguments);
        return true;
      },
    );
    final updater =
        Updater(
            version: '1.3.0',
            asset: 'reminders.apk',
            folder: Directory('unused'),
            install: (_) async => true,
          )
          ..stage = UpdateStage.available
          ..latest = '1.4.0'
          ..page = Uri.parse('$_releases/tag/v1.4.0')
          ..download = Uri.parse('$_releases/download/v1.4.0/reminders.apk');
    addTearDown(updater.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Accent.blue),
        home: Scaffold(body: UpdateStatus(AppModel(), updater)),
      ),
    );
    final link = find.widgetWithText(MessageText, '$_releases/tag/v1.4.0');
    expect(link, findsOneWidget); // In the settings.
    await tester.tap(find.text('Update…'));
    await tester.pumpAndSettle();
    expect(find.text('Release'), findsOneWidget);
    expect(find.text('${updater.download}'), findsOneWidget);
    await tester.tapAt(tester.getTopLeft(link.last) + const Offset(20, 8));
    await tester.pumpAndSettle();
    expect(opened, ['${updater.page}']);
  });
}
