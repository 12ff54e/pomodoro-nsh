import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nativeshell/src/keyboard_map_internal.dart'
    show KeyboardMapManager;
import 'package:pomodoro/main.dart';
import 'package:pomodoro/model.dart';
import 'package:pomodoro/settings.dart';
import 'package:pomodoro/shortcuts.dart';
import 'package:pomodoro/timer_view.dart';

Snapshot sample({
  bool running = false,
  bool paused = false,
  int part = 0,
  int remaining = 1500,
}) => Snapshot.fromMap({
  'settings': {
    'sessions': [
      {
        'id': 'work',
        'name': 'Pomodoro',
        'parts': [
          Part('Work', 25, track: true).toJson(),
          Part('Break', 5).toJson(),
        ],
      },
      {
        'id': 'other',
        'name': 'Study',
        'parts': [Part('', 10).toJson()],
      },
    ],
    'activeSessionId': 'work',
    'shortcuts': {
      'toggle': 'CmdOrCtrl+Shift+S',
      'pause': '',
      'nextPart': 'CmdOrCtrl+Shift+C',
    },
  },
  'part': part,
  'length': part == 0 ? 1500 : 300,
  'remaining': remaining,
  'today': 3660,
  'running': running,
  'paused': paused,
});

Future<void> display(
  WidgetTester tester,
  Widget child, {
  Size size = normalSize,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: appTheme(), home: child));
  await tester.pumpAndSettle();
}

Widget view(Snapshot snapshot, List<String> actions) => TimerView(
  state: snapshot,
  command:
      (method, [arg]) => actions.add(arg == null ? method : '$method:$arg'),
  settings: () => actions.add('settings'),
  resize: (dock) => actions.add(dock ? 'dock' : 'undock'),
);

void main() {
  testWidgets('phone controls and settings work without desktop shortcuts', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final methods = <String>[];
    final settings = sample().settings;
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      if (call.method == 'save') expect(call.arguments, settings.encode());
      return {
        'settings': jsonDecode(settings.encode()),
        'part': 0,
        'length': 1500,
        'remaining': 1500,
        'running': call.method != 'state',
        'paused': call.method == 'pause',
        'today': 0,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await display(tester, const TimerHome(), size: const Size(320, 568));
    expect(find.byTooltip('Dock to top'), findsNothing);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(720, 340);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(find.text('Resume'), findsOneWidget);
    expect(find.byTooltip('Next part'), findsOneWidget);

    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Shortcuts'), findsNothing);
    expect(find.text('Session name'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(methods, ['state', 'start', 'pause', 'save']);
    expect(find.byTooltip('Settings'), findsOneWidget);
  });

  test('formats overtime, long parts and daily totals', () {
    expect(timeText(3), '00:03');
    expect(timeText(-78), '−01:18');
    expect(timeText(7200), '120:00');
    expect(dailyText(48), '48s');
    expect(dailyText(3660), '1h 1m');
  });

  test('supports both shortcut formats, empty bindings and conflicts', () {
    expect(
      parseShortcut('CmdOrCtrl+Shift+S'),
      parseShortcut('Ctrl+Shift+KeyS'),
    );
    expect(parseShortcut('Alt+Digit2')!.key, PhysicalKeyboardKey.digit2);
    expect(parseShortcut('Alt+Space')!.key, PhysicalKeyboardKey.space);
    expect(parseShortcut('K'), isNull);
    expect(parseShortcut(''), isNull);
    expect(
      validateShortcuts({'pause': 'Ctrl+S', 'toggle': 'CmdOrCtrl+KeyS'}),
      isNotNull,
    );
  });

  testWidgets('only current settings can trigger native shortcut actions', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const keyboard = MethodChannel('nativeshell/keyboard-map-manager');
    const hotkeys = MethodChannel('nativeshell/hot-key-manager');
    messenger.setMockMethodCallHandler(
      keyboard,
      (_) async => {
        'keys': [
          {'physical': PhysicalKeyboardKey.keyP.usbHidUsage, 'platform': 25},
          {'physical': PhysicalKeyboardKey.keyQ.usbHidUsage, 'platform': 16},
        ],
      },
    );
    await KeyboardMapManager.instance.init();
    final registered = <int>[];
    final released = <int>[];
    messenger.setMockMethodCallHandler(hotkeys, (call) async {
      if (call.method == 'HotKey.create') {
        registered.add(call.arguments['platformKey']);
        return registered.length;
      }
      if (call.method == 'HotKey.destroy')
        released.add(call.arguments['handle']);
      return null;
    });
    Future<void> press(int handle) async {
      final event = MethodCall('HotKey.onPressed', {'handle': handle});
      await messenger.handlePlatformMessage(
        hotkeys.name,
        hotkeys.codec.encodeMethodCall(event),
        null,
      );
    }

    final keys = GlobalKeys();
    final actions = <String>[];
    await keys.bind({'pause': 'Alt+KeyP', 'nextPart': ''}, actions.add);
    await press(1);
    expect(actions, ['pause']);
    await keys.bind({'pause': 'Alt+KeyQ'}, actions.add);
    await press(1); // A late event from the old registration.
    expect(actions, ['pause']);
    await press(2);
    expect(actions, ['pause', 'pause']);
    await keys.bind({'pause': ''}, actions.add);
    await press(2);
    expect(registered, [25, 16]);
    expect(released, [1, 2]);
    expect(actions, ['pause', 'pause']);
  });

  testWidgets('idle controls switch by ID, open settings, dock and start', (
    tester,
  ) async {
    final actions = <String>[];
    await display(tester, view(sample(), actions));
    expect(find.text('25:00'), findsOneWidget);
    expect(find.text('1h 1m'), findsOneWidget);
    for (final label in [
      'Previous session',
      'Next session',
      'Settings',
      'Dock to top',
    ]) {
      await tester.tap(find.byTooltip(label));
    }
    await tester.tap(find.text('Start'));
    expect(actions, [
      'select:other',
      'select:other',
      'settings',
      'dock',
      'start',
    ]);
  });

  testWidgets('unassigned keys do not switch sessions or advance parts', (
    tester,
  ) async {
    final actions = <String>[];
    for (final size in [normalSize, dockSize]) {
      for (final state in [
        sample(),
        sample(running: true),
        sample(running: true, paused: true),
        sample(running: true, remaining: -1),
      ]) {
        state.settings.shortcuts.updateAll((_, _) => '');
        await display(tester, view(state, actions), size: size);
        for (final key in [
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.arrowRight,
          LogicalKeyboardKey.keyH,
          LogicalKeyboardKey.keyL,
          LogicalKeyboardKey.space,
          LogicalKeyboardKey.enter,
        ]) {
          await tester.sendKeyEvent(key);
          expect(actions, isEmpty, reason: '$key in $size');
        }
      }
    }
  });

  testWidgets('Tab still lets a user focus and activate a button', (
    tester,
  ) async {
    final actions = <String>[];
    await display(tester, view(sample(), actions));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(actions, ['select:other']);
  });

  testWidgets('running phase and last part have different actions', (
    tester,
  ) async {
    final actions = <String>[];
    await display(tester, view(sample(running: true, remaining: -3), actions));
    expect(find.text('Overtime'), findsOneWidget);
    expect(find.byTooltip('Next session'), findsNothing);
    await tester.tap(find.text('Pause'));
    await tester.tap(find.byTooltip('Next part'));
    await tester.tap(find.byTooltip('Stop'));
    expect(actions, ['pause', 'next', 'stop']);
    await display(
      tester,
      view(
        sample(running: true, paused: true, part: 1, remaining: 300),
        actions,
      ),
    );
    expect(find.byTooltip('Next part'), findsNothing);
    await tester.tap(find.text('Resume'));
    expect(actions.last, 'resume');
  });

  testWidgets('compact view retains controls even in overtime', (tester) async {
    final actions = <String>[];
    await display(
      tester,
      view(sample(running: true, paused: true, remaining: -7201), actions),
      size: dockSize,
    );
    expect(find.text('−120:01'), findsOneWidget);
    for (final label in ['Resume', 'Next part', 'Stop', 'Undock']) {
      await tester.tap(find.byTooltip(label));
    }
    expect(actions, ['resume', 'next', 'stop', 'undock']);
  });

  testWidgets('session edits stay in the draft until save', (tester) async {
    final original = sample().settings;
    Settings? saved;
    await display(
      tester,
      SettingsPage(
        initial: original.copy(),
        preview: (_) async => original,
        save: (s) async {
          saved = s;
          return {};
        },
      ),
    );
    await tester.enterText(find.byType(TextFormField).first, 'Reading');
    await tester.tap(find.text('Overtime').first);
    await tester.pump();
    expect(original.active.name, 'Pomodoro');
    expect(original.active.parts.first.extendable, isFalse);
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(saved!.active.name, 'Reading');
    expect(saved!.active.parts.first.extendable, isTrue);
  });

  testWidgets(
    'clipboard import waits for Save, export copies the current draft',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var clipboard = 'example';
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': clipboard};
        if (call.method == 'Clipboard.setData')
          clipboard = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final source = sample().settings;
      final imported = source.copy()..active.name = 'New plan';
      var saved = false;
      await display(
        tester,
        SettingsPage(
          initial: source.copy(),
          preview: (value) async {
            expect(value, anyOf('example', imported.encode()));
            return imported;
          },
          save: (_) async {
            saved = true;
            return {};
          },
        ),
      );
      await tester.tap(find.byTooltip('Import from clipboard'));
      await tester.pumpAndSettle();
      expect(find.text('New plan'), findsOneWidget);
      expect(source.active.name, 'Pomodoro');
      await tester.tap(find.byTooltip('Export to clipboard'));
      await tester.pumpAndSettle();
      expect(clipboard, imported.encode());
      expect(saved, isFalse);
    },
  );

  testWidgets('shortcut editor captures a chord and clears it', (tester) async {
    final draft = sample().settings.copy();
    await display(
      tester,
      SettingsPage(
        initial: draft,
        preview: (_) async => draft,
        save: (s) async => {},
      ),
    );
    await tester.tap(find.text('Shortcuts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disabled'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(draft.shortcuts['pause'], 'CmdOrCtrl+KeyP');
    await tester.tap(find.byTooltip('Clear Pause / Resume'));
    await tester.pump();
    expect(draft.shortcuts['pause'], '');
  });
}
