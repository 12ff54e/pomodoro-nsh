import 'package:flutter/services.dart';
import 'package:nativeshell/nativeshell.dart' as ns;

const shortcutLabels = {
  'toggle': 'Start / Stop',
  'pause': 'Pause / Resume',
  'nextPart': 'Next part',
};

// The USB HID codes are consecutive for A–Z and for 1–9 on a PC keyboard.
final _keys = <String, PhysicalKeyboardKey>{
  for (var i = 0; i < 26; i++)
    'Key${String.fromCharCode(65 + i)}': PhysicalKeyboardKey(
      PhysicalKeyboardKey.keyA.usbHidUsage + i,
    ),
  for (var i = 1; i <= 9; i++)
    'Digit$i': PhysicalKeyboardKey(
      PhysicalKeyboardKey.digit1.usbHidUsage + i - 1,
    ),
  'Digit0': PhysicalKeyboardKey.digit0,
  'Space': PhysicalKeyboardKey.space,
};

String shortcutLabel(String value) =>
    value.isEmpty
        ? 'Disabled'
        : value
            .replaceAll('CmdOrCtrl', 'Ctrl')
            .replaceAll(RegExp('Key|Digit'), '');

ns.Accelerator? parseShortcut(String value) {
  final tokens = value.split('+');
  if (tokens.length < 2) return null;
  var code = tokens.removeLast();
  if (RegExp(r'^[a-zA-Z]$').hasMatch(code)) code = 'Key${code.toUpperCase()}';
  if (RegExp(r'^[0-9]$').hasMatch(code)) code = 'Digit$code';
  final key = _keys[code];
  const modifiers = {'CmdOrCtrl', 'Ctrl', 'Control', 'Shift', 'Alt', 'Meta'};
  if (key == null || tokens.any((t) => !modifiers.contains(t))) return null;
  return ns.Accelerator(
    key: key,
    control: tokens.any({'CmdOrCtrl', 'Ctrl', 'Control'}.contains),
    alt: tokens.contains('Alt'),
    shift: tokens.contains('Shift'),
    meta: tokens.contains('Meta'),
  );
}

String? recordKey(KeyEvent event) {
  final keyboard = HardwareKeyboard.instance;
  final modifiers = [
    if (keyboard.isControlPressed) 'CmdOrCtrl',
    if (keyboard.isShiftPressed) 'Shift',
    if (keyboard.isAltPressed) 'Alt',
    if (keyboard.isMetaPressed) 'Meta',
  ];
  if (modifiers.isEmpty) return null;
  for (final key in _keys.entries) {
    if (key.value == event.physicalKey)
      return [...modifiers, key.key].join('+');
  }
  return null;
}

String? validateShortcuts(Map<String, String> shortcuts) {
  final seen = <ns.Accelerator>{};
  for (final entry in shortcuts.entries) {
    if (entry.value.isEmpty) continue;
    final key = parseShortcut(entry.value);
    if (key == null)
      return 'Unsupported shortcut for ${shortcutLabels[entry.key]}.';
    if (!seen.add(key)) return 'Choose a different shortcut for each action.';
  }
  return null;
}

class GlobalKeys {
  final _active = <ns.HotKey>[];
  int _generation = 0;

  Future<void> release() {
    _generation++;
    return _disposeActive();
  }

  Future<void> _disposeActive() async {
    final keys = _active.toList();
    _active.clear();
    for (final key in keys) {
      await key.dispose();
    }
  }

  Future<void> bind(
    Map<String, String> bindings,
    void Function(String) handle,
  ) async {
    final generation = ++_generation;
    await _disposeActive();
    for (final action in shortcutLabels.keys) {
      if (generation != _generation) return;
      final key = parseShortcut(bindings[action] ?? '');
      if (key == null) continue;
      final hotkey = await ns.HotKey.create(
        accelerator: key,
        callback: () {
          // NativeShell can deliver a queued event after disposal.
          if (generation == _generation) handle(action);
        },
      );
      if (generation != _generation) {
        await hotkey.dispose();
        return;
      }
      _active.add(hotkey);
    }
  }
}
