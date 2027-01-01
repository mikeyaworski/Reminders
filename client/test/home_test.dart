import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reminders/api.dart';
import 'package:reminders/app_model.dart';
import 'package:reminders/ui/home.dart';
import 'package:reminders/ui/message.dart';
import 'package:reminders/ui/theme.dart';
import 'package:reminders/ui/upcoming.dart';

AppModel fakeApp() => AppModel()
  ..online = true
  ..fetched = true
  ..reminders = [
    for (final (i, text) in ['Water the plants', 'Call the bank'].indexed)
      Reminder.fromJson({
        'id': '$i',
        'time': 4000000000,
        'next_time': 4000000001,
        'interval': i == 0 ? null : 86400,
        'end_time': i == 0 ? null : 4100000000,
      }, text),
  ]
  ..history = [
    for (final (i, text) in ['Milk', 'Eggs', 'Milk again'].indexed)
      Fired.fromJson({'id': 3 - i, 'time': 1700000000}, text),
  ];

Future<void> show(WidgetTester tester, AppModel app) => tester.pumpWidget(
  MaterialApp(
    theme: buildTheme(Accent.blue),
    home: ListenableBuilder(
      listenable: app,
      builder: (_, _) => Home(app: app),
    ),
  ),
);

class MarkingApp extends AppModel {
  final marked = <String>[];
  @override
  Future<void> markPast(Set<int> ids, {required bool unread}) async =>
      marked.add('${ids.toList()..sort()} $unread');
}

class SavingApp extends AppModel {
  final saved = <Map<String, dynamic>>[];
  @override
  Future<void> put(Map<String, dynamic> fields, {String? id}) async =>
      saved.add(fields);
}

void main() {
  testWidgets('saves whether a reminder is sensitive and silent', (
    tester,
  ) async {
    final app = SavingApp()
      ..online = true
      ..fetched = true
      ..reminders = [
        Reminder.fromJson({
          'id': '1',
          'time': 4000000000,
          'next_time': 4000000001,
          'sensitive': true,
        }, 'Secret'),
      ];
    await show(tester, app);
    expect(find.byTooltip('Sensitive'), findsOne);
    expect(find.byTooltip('Silent'), findsNothing);
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    // Level with the first line, not with the middle of both.
    expect(
      tester.getCenter(find.byType(Checkbox).last).dy,
      moreOrLessEquals(tester.getCenter(find.text('Silent')).dy, epsilon: 1),
    );
    await tester.tap(find.text('Silent'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New reminder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10 min'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      [for (final f in app.saved) (f['sensitive'], f['silent'])],
      [(true, true), (false, false)],
    );
  });

  testWidgets('searches, and deletes only what is selected', (tester) async {
    await show(tester, fakeApp());
    expect(find.text('Repeats'), findsOne);
    expect(
      find.textContaining(RegExp(r'^in \d+y \d+d \d+h')),
      findsNWidgets(2),
    );
    await tester.enterText(find.byType(TextField), 'bank');
    await tester.pump();
    expect(find.byType(ReminderCard), findsOne);
    await tester.enterText(find.byType(TextField), 'nope');
    await tester.pump();
    expect(find.text('Nothing found'), findsOne);

    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('Past'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all'), findsOne);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(find.text('3 selected'), findsOne);
    await tester.enterText(find.byType(TextField), 'milk');
    await tester.pump();
    expect(find.text('2 selected'), findsOne);
    await tester.tap(find.text('Delete selected'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 past reminders?'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete this past reminder?'), findsOne);
  });

  testWidgets('shows what is unread, and marks it', (tester) async {
    final app = MarkingApp()
      ..online = true
      ..fetched = true
      ..history = [
        for (final (i, state) in ['new', 'unread', 'read'].indexed)
          Fired.fromJson({
            'id': 3 - i,
            'time': 1700000000,
            'state': state,
          }, state),
      ];
    await show(tester, app);
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, true);
    await tester.tap(find.text('Past'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Mark as read'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Mark as unread'));
    await tester.tap(find.byTooltip('Mark as read').first);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    await tester.tap(find.byTooltip('Mark as read').first);
    expect(app.marked, ['[1] true', '[3] false', '[1, 2, 3] false']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('handles the buttons of notifications', (tester) async {
    final opened = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('reminders/native'),
      (call) async {
        if (call.method == 'openLink') opened.add(call.arguments);
        return true;
      },
    );
    final app = MarkingApp()
      ..fetched = true
      ..history = [
        Fired.fromJson({'id': 2, 'time': 1}, 'Pay at https://a.b/c.'),
        Fired.fromJson({'id': 1, 'time': 1}, 'https://d.e'),
      ];
    await app.onButton(1, openLink: false);
    await app.onButton(2, openLink: true);
    await app.onButton(3, openLink: true);
    expect(opened, ['https://a.b/c']);
    expect(app.marked, ['[1] false', '[2] false']);
  });

  testWidgets('shows that it is loading, or why not', (tester) async {
    final app = AppModel();
    await show(tester, app);
    expect(find.byType(LoadingCards), findsOne);
    app.unreachable = true;
    await show(tester, app..setSort(Sort.created));
    await tester.pump();
    expect(find.textContaining("Can't reach the server"), findsOne);
  });

  testWidgets('has a hand over all buttons', (tester) async {
    Future<void> check() async {
      await tester.pumpAndSettle();
      final buttons = find.byWidgetPredicate(
        (w) =>
            w is ButtonStyleButton && w.enabled ||
            w is IconButton ||
            w is FloatingActionButton ||
            w is Checkbox ||
            w is Switch ||
            w is Tab ||
            w is ActionChip ||
            w is SwitchListTile ||
            w is PopupMenuItem && w.enabled ||
            w is DropdownButton,
      );
      expect(buttons, findsWidgets);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      for (final e in buttons.hitTestable().evaluate()) {
        await mouse.moveTo(tester.getCenter(find.byWidget(e.widget)));
        await tester.pump();
        expect(
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.click,
          reason: '${e.widget}',
        );
      }
      await mouse.removePointer();
    }

    await show(tester, fakeApp());
    await check();
    await tester.tap(find.byTooltip('Account'));
    await check();
    await tester.tap(find.text('Settings'));
    await check();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New reminder'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await check();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Past'));
    await check();
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('gives the text all of the width on phones', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show(tester, fakeApp());
    final card = tester.getRect(find.byType(ReminderCard).first);
    expect(card.width, greaterThan(330));
    expect(card.height, lessThan(140));
    final buttons = tester.getRect(find.byTooltip('Edit').first);
    final text = tester.getRect(find.byType(MessageText).first);
    expect(buttons.top, greaterThan(text.bottom));
  });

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
      ..fetched = true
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
