import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reminders/api.dart';
import 'package:reminders/app_model.dart';
import 'package:reminders/ui/home.dart';
import 'package:reminders/ui/message.dart';
import 'package:reminders/ui/theme.dart';

void main() {
  testWidgets('links open, and only the pencil edits', (tester) async {
    final opened = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('reminders/native'),
      (call) async {
        if (call.method == 'openLink') opened.add(call.arguments);
        return true;
      },
    );
    final app = AppModel()
      ..online = true
      ..reminders = [
        Reminder.fromJson({
          'id': '1',
          'time': 4000000000,
          'next_time': 4000000000,
        }, 'https://a.b/c and more text'),
      ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Accent.red),
        home: Home(app: app),
      ),
    );

    final text = find.byType(MessageText);
    await tester.tapAt(tester.getTopLeft(text) + const Offset(20, 10));
    await tester.pumpAndSettle();
    expect(opened, ['https://a.b/c']);

    await tester.tapAt(tester.getTopRight(text) + const Offset(-5, 10));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this reminder?'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(app.reminders, hasLength(1));

    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit reminder'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
}
