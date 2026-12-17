// Alternate entry point for the native smoke test. Run in a disposable folder.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:nativeshell/nativeshell.dart' as ns;
import 'package:pomodoro/main.dart'
    show PomodoroWindow, channel, normalSize, dockSize;
import 'package:pomodoro/model.dart';
import 'package:pomodoro/timer_view.dart';
import 'package:pomodoro/shortcuts.dart';

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

void main() {
  if (Platform.environment['POMODORO_TEST_MODE'] != '1') exit(2);
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (error) => fail(error.exception, error.stack);
    Timer(const Duration(seconds: 15), () => fail('Timed out', null));
    runApp(ns.WindowWidget(onCreateState: (_) => SmokeWindow()));
  }, fail);
}

Never fail(Object error, StackTrace? stack) {
  stderr.writeln('$error\n$stack');
  exit(1);
}

class SmokeWindow extends PomodoroWindow {
  final state = ValueNotifier<Snapshot?>(null);

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: appTheme(),
    home: ValueListenableBuilder<Snapshot?>(
      valueListenable: state,
      builder:
          (_, current, _) =>
              current == null
                  ? const SizedBox.shrink()
                  : TimerView(
                    state: current,
                    command: (_, [_]) {},
                    settings: () {},
                    resize: (_) {},
                  ),
    ),
  );

  Future<Snapshot> send(String method, [String? argument]) async {
    final response = await channel.invokeMethod<Map>(method, argument);
    final snapshot = Snapshot.fromMap(response!);
    state.value = snapshot;
    return snapshot;
  }

  @override
  Future<void> initializeWindow(Size contentSize) async {
    stdout.writeln('NativeShell ready');
    await window.setTitle('Pomodoro test');
    await position(false);
    final original = await send('state');
    check(
      original.remaining == 25 && !original.running,
      'Expected fresh test settings',
    );
    final keys = GlobalKeys();
    await keys.bind({'toggle': 'Ctrl+Shift+Alt+KeyQ'}, (_) {});
    await keys.release();
    final draft = original.settings.copy();
    draft.active.parts[0]
      ..minutes = 1
      ..extendable = true;
    await send('save', draft.encode());
    final tick = Completer<Snapshot>();
    channel.setMethodCallHandler((call) async {
      check(call.method == 'tick', 'Unexpected event ${call.method}');
      state.value = Snapshot.fromMap(call.arguments);
      if (!tick.isCompleted) tick.complete(state.value!);
    });
    check((await send('start')).running, 'Start');
    check((await tick.future).overtime, 'Overtime');
    check((await send('pause')).paused, 'Pause');
    final skipped = await send('next');
    check(skipped.part == 1 && skipped.paused, 'Skip during pause');
    await position(true);
    await verifySize(dockSize);
    await position(false);
    await verifySize(normalSize);
    check(!(await send('resume')).paused, 'Resume');
    final end = await send('stop');
    check(!end.running && end.today >= 1 && end.part == 0, 'Stop and record');
    stdout.writeln(
      'Native timer, settings, shortcut registration, tick, controls, log and window sizes passed.',
    );
    exit(0);
  }

  Future<void> verifySize(Size expected) async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final actual = (await window.getGeometry()).contentSize!;
    check(
      (actual.width - expected.width).abs() < 2 &&
          (actual.height - expected.height).abs() < 2,
      'Expected $expected, found $actual',
    );
  }
}
