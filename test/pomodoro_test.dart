import 'dart:convert';

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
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
  String activeId = 'work',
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
    'activeSessionId': activeId,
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

Widget view(Snapshot snapshot, List<String> actions, {bool mobile = false}) =>
    TimerView(
      state: snapshot,
      command:
          (method, [arg]) => actions.add(arg == null ? method : '$method:$arg'),
      settings: () => actions.add('settings'),
      resize: mobile ? null : (dock) => actions.add(dock ? 'dock' : 'undock'),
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

  testWidgets('phone swipes select one session by ID and wrap both ways', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final settings = jsonDecode(sample().settings.encode());
    settings['sessions'].add({
      'id': 'rest',
      'name': 'Rest',
      'parts': [Part('Relax', 15).toJson()],
    });
    final selected = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'select') {
        selected.add(call.arguments as String);
        settings['activeSessionId'] = call.arguments;
      }
      final seconds =
          Settings.fromMap(settings).active.parts.first.minutes * 60;
      return {
        'settings': settings,
        'part': 0,
        'length': seconds,
        'remaining': seconds,
        'running': false,
        'paused': false,
        'today': 0,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await display(tester, const TimerHome(), size: const Size(360, 680));
    Future<void> swipe(String time, double dx, String expected) async {
      await tester.drag(find.text(time), Offset(dx, 0));
      await tester.pumpAndSettle();
      expect(find.text(expected), findsOneWidget);
    }

    await swipe('25:00', -150, 'Study');
    await swipe('10:00', 140, 'Pomodoro');
    tester.view.physicalSize = const Size(760, 360);
    await tester.pumpAndSettle();
    await swipe('25:00', 170, 'Rest');
    await swipe('15:00', -160, 'Pomodoro');
    expect(selected, ['other', 'work', 'rest', 'work']);
  });

  for (final mobile in [true, false]) {
    final kind = mobile ? PointerDeviceKind.touch : PointerDeviceKind.mouse;
    testWidgets('${kind.name} drag slides only the clock through a full page', (
      tester,
    ) async {
      final size = mobile ? const Size(360, 680) : normalSize;
      final actions = <String>[];
      var snapshot = sample();
      await display(
        tester,
        StatefulBuilder(
          builder:
              (_, update) => TimerView(
                state: snapshot,
                settings: () {},
                resize: mobile ? null : (_) {},
                command: (name, [id]) {
                  actions.add('$name:$id');
                  update(
                    () => snapshot = sample(activeId: id!, remaining: 600),
                  );
                },
              ),
        ),
        size: size,
      );

      final oldTime = find.text('25:00');
      final newTime = find.text('10:00');
      final origin = tester.getCenter(oldTime);
      final controls = [
        find.byTooltip('Settings'),
        find.text('Start'),
        find.byIcon(Icons.bar_chart_rounded),
      ];
      final fixed = controls.map(tester.getCenter).toList();
      final gesture = await tester.startGesture(origin, kind: kind);
      final drag = Offset(-size.width / 2, 0);
      await gesture.moveBy(drag);
      await tester.pump();
      expect(tester.getCenter(oldTime), origin + drag);
      expect(tester.getCenter(newTime), origin - drag);
      expect(find.text('Part 1 of 1'), findsOneWidget);
      expect(controls.map(tester.getCenter), fixed);
      expect(actions, isEmpty);

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(actions, ['select:other']);
      expect(tester.getCenter(oldTime).dx + 144, lessThan(0));
      expect(tester.getCenter(newTime).dx, greaterThanOrEqualTo(origin.dx));
      expect(controls.map(tester.getCenter), fixed);

      await tester.pumpAndSettle();
      expect(oldTime, findsNothing);
      expect(tester.getCenter(newTime), origin);
      expect(find.text('Study'), findsOneWidget);
      expect(actions, ['select:other']);
      await gesture.removePointer();
    });
  }

  testWidgets(
    'desktop clock accepts only a primary-button drag, even when docked',
    (tester) async {
      for (final size in [normalSize, dockSize]) {
        final actions = <String>[];
        await display(tester, view(sample(), actions), size: size);
        final center = tester.getCenter(find.text('25:00'));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: center);
        await mouse.moveBy(const Offset(80, 0));
        await mouse.removePointer();
        final right = await tester.startGesture(
          center,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await right.moveBy(const Offset(100, 0));
        await right.up();
        await right.removePointer();
        expect(actions, isEmpty);
        final left = await tester.startGesture(
          center,
          kind: PointerDeviceKind.mouse,
        );
        await left.moveBy(const Offset(100, 0));
        await tester.pump();
        expect(tester.getCenter(find.text('25:00')).dx, greaterThan(center.dx));
        await left.up();
        await left.removePointer();
        await tester.pumpAndSettle();
        expect(actions, ['select:other']);
      }
    },
  );

  testWidgets('short, vertical and cancelled drags leave the session alone', (
    tester,
  ) async {
    final actions = <String>[];
    await display(tester, view(sample(), actions, mobile: true));
    final dial = find.text('25:00');
    await tester.drag(dial, const Offset(-35, 0));
    await tester.pumpAndSettle();
    await tester.drag(dial, const Offset(70, -150));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(tester.getCenter(dial));
    await gesture.moveBy(const Offset(-110, 0));
    await tester.pump();
    expect(find.text('10:00'), findsOneWidget);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(find.text('10:00'), findsNothing);
    await tester.drag(find.text('Start'), const Offset(-160, 0));
    await tester.drag(find.text('Pomodoro'), const Offset(130, 0));
    await tester.pumpAndSettle();
    expect(actions, isEmpty);
    await tester.tap(find.text('Start'));
    expect(actions, ['start']);
  });

  testWidgets('swipes require a stopped timer and multiple sessions', (
    tester,
  ) async {
    final actions = <String>[];
    for (final snapshot in [
      sample()..settings.sessions.removeLast(),
      sample(running: true),
      sample(running: true, paused: true),
    ]) {
      await display(tester, view(snapshot, actions, mobile: true));
      await tester.drag(find.text('25:00'), const Offset(-130, 0));
      await tester.drag(find.text('25:00'), const Offset(130, 0));
      expect(actions, isEmpty);
    }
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
