import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nativeshell/nativeshell.dart' as ns;

import 'model.dart';
import 'settings.dart';
import 'shortcuts.dart';
import 'timer_view.dart';

const channel = MethodChannel('pomodoro/timer');
const normalSize = Size(420, 520);
const dockSize = Size(360, 72);

void main() {
  ns.disableShaderWarmUp();
  runApp(ns.WindowWidget(onCreateState: (_) => PomodoroWindow()));
}

class PomodoroWindow extends ns.WindowState {
  @override
  ns.WindowSizingMode get windowSizingMode => ns.WindowSizingMode.manual;

  Offset? _origin;

  Future<void> position(bool dock) async {
    final screen = await window.getScreen() ?? await ns.Screen.getMainScreen();
    final area = screen?.workArea;
    final size = dock ? dockSize : normalSize;
    if (dock) _origin = (await window.getGeometry()).frameOrigin;
    final centered =
        area == null
            ? null
            : Offset(
              area.center.dx - size.width / 2,
              dock ? area.top : area.center.dy - size.height / 2,
            );
    await window.setStyle(
      ns.WindowStyle(
        frame: dock ? ns.WindowFrame.noFrame : ns.WindowFrame.regular,
        canResize: false,
        canFullScreen: false,
        canMaximize: false,
        alwaysOnTop: dock,
      ),
    );
    await window.setGeometry(
      ns.Geometry(
        contentSize: size,
        frameOrigin: dock ? centered : _origin ?? centered,
      ),
    );
  }

  @override
  Future<void> initializeWindow(Size contentSize) async {
    await window.setTitle('Pomodoro');
    await position(false);
    await window.show();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Pomodoro',
    theme: appTheme(),
    home: DesktopTimer(position: position),
  );
}

class DesktopTimer extends StatefulWidget {
  const DesktopTimer({super.key, required this.position});
  final Future<void> Function(bool) position;

  @override
  State<DesktopTimer> createState() => _DesktopTimerState();
}

class _DesktopTimerState extends State<DesktopTimer> {
  Snapshot? data;
  String? error;
  bool editing = false;
  bool docking = false;
  bool busy = false;
  final keys = GlobalKeys();

  @override
  void initState() {
    super.initState();
    channel.setMethodCallHandler((call) async {
      if (call.method == 'tick') _accept(call.arguments);
      if (call.method == 'error') _error(call.arguments);
    });
    _load();
  }

  @override
  void dispose() {
    channel.setMethodCallHandler(null);
    keys.release();
    super.dispose();
  }

  Future<void> _load() async {
    await _send('state');
    if (data != null) await _bind();
  }

  void _accept(Map response) {
    if (mounted) setState(() => data = Snapshot.fromMap(response));
  }

  void _error(String message) {
    if (!mounted) return;
    if (data == null) {
      setState(() => error = message);
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _send(String method, [String? argument]) async {
    if (busy) return;
    busy = true;
    try {
      _accept((await channel.invokeMethod<Map>(method, argument))!);
    } on PlatformException catch (e) {
      _error(e.message ?? e.code);
    } finally {
      busy = false;
    }
  }

  Future<void> _bind() async {
    final bindings = data!.settings.shortcuts;
    try {
      await keys.bind(bindings, (action) {
        if (editing || !mounted) return;
        final state = data!;
        if (action == 'toggle') _send(state.toggle);
        if (action == 'pause' && state.running) _send(state.pause);
        if (action == 'nextPart' && state.running) _send('next');
      });
    } catch (e) {
      _error('Could not register shortcuts. $e');
    }
  }

  Future<void> _settings() async {
    if (editing || busy) return;
    editing = true;
    try {
      await keys.release();
      if (!mounted) return;
      final saved = await Navigator.of(context).push<Map>(
        MaterialPageRoute(
          builder:
              (_) => SettingsPage(
                initial: data!.settings.copy(),
                preview:
                    (json) async => Settings.fromMap(
                      (await channel.invokeMethod<Map>('preview', json))!,
                    ),
                save:
                    (settings) async =>
                        (await channel.invokeMethod<Map>(
                          'save',
                          settings.encode(),
                        ))!,
              ),
        ),
      );
      if (saved != null) _accept(saved);
    } finally {
      editing = false;
      if (mounted) await _bind();
    }
  }

  Future<void> _resize(bool dock) async {
    if (docking) return;
    docking = true;
    try {
      await widget.position(dock);
    } catch (e) {
      _error('Could not resize the window. $e');
    } finally {
      docking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = data;
    if (state == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child:
                error == null
                    ? const CircularProgressIndicator()
                    : SelectableText(
                      'Could not open Pomodoro.\n\n$error\n\nCheck the files beside the app and reopen it.',
                    ),
          ),
        ),
      );
    }
    return TimerView(
      state: state,
      command: _send,
      resize: _resize,
      settings: _settings,
    );
  }
}
