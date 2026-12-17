import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'model.dart';
import 'shortcuts.dart';
import 'timer_view.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.initial,
    required this.preview,
    required this.save,
    this.showShortcuts = true,
  });
  final Settings initial;
  final bool showShortcuts;
  final Future<Settings> Function(String) preview;
  final Future<Map> Function(Settings) save;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late Settings draft = widget.initial;
  late int index = draft.index;
  Session get session => draft.sessions[index];
  String? recording;
  bool shortcutsTab = false;
  bool busy = false;
  final capture = FocusNode();

  @override
  void dispose() {
    capture.dispose();
    super.dispose();
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _perform(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      recording = null;
    });
    try {
      await task();
    } on PlatformException catch (e) {
      if (mounted) _message(e.message ?? e.code);
    } catch (e) {
      if (mounted) _message(e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _import() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null || text.trim().isEmpty) {
      _message('Copy settings JSON before importing.');
      return;
    }
    final result = await widget.preview(text);
    if (!mounted) return;
    setState(() {
      draft = result;
      index = draft.index;
      shortcutsTab = false;
    });
    _message('Imported for review. Save to apply.');
  }

  Future<void> _export() async {
    final validated = await widget.preview(draft.encode());
    await Clipboard.setData(ClipboardData(text: validated.encode()));
    if (mounted) _message('Settings copied to the clipboard.');
  }

  Future<void> _save() async {
    final problem =
        widget.showShortcuts ? validateShortcuts(draft.shortcuts) : null;
    if (problem != null) {
      setState(() => shortcutsTab = true);
      _message(problem);
      return;
    }
    final result = await widget.save(draft);
    if (mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      Navigator.of(context).pop(result);
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (recording != null) {
        setState(() => recording = null);
      } else if (!busy) {
        Navigator.of(context).pop();
      }
      return KeyEventResult.handled;
    }
    if (recording == null) return KeyEventResult.ignored;
    final key = recordKey(event);
    if (key != null) {
      setState(() {
        draft.shortcuts[recording!] = key;
        recording = null;
      });
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Cancel',
          icon: const Icon(Icons.close),
          onPressed: busy ? null : () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Settings',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 20),
        ),
        titleSpacing: 0,
        actions: [
          IconButton(
            tooltip: 'Import from clipboard',
            icon: const Icon(Icons.content_paste_rounded),
            onPressed: busy ? null : () => _perform(_import),
          ),
          IconButton(
            tooltip: 'Export to clipboard',
            icon: const Icon(Icons.copy_rounded),
            onPressed: busy ? null : () => _perform(_export),
          ),
          const SizedBox(width: 10),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Focus(
          autofocus: true,
          focusNode: capture,
          onKeyEvent: _key,
          child: IgnorePointer(
            ignoring: busy,
            child: Column(
              children: [
                if (widget.showShortcuts)
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Sessions')),
                      ButtonSegment(value: true, label: Text('Shortcuts')),
                    ],
                    showSelectedIcon: false,
                    selected: {shortcutsTab},
                    onSelectionChanged:
                        (s) => setState(() {
                          shortcutsTab = s.first;
                          recording = null;
                        }),
                    style: SegmentedButton.styleFrom(
                      minimumSize: const Size(155, 38),
                    ),
                  ),
                const SizedBox(height: 4),
                Expanded(child: shortcutsTab ? _keys() : _sessions()),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 9, 18, 11),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: () => _perform(_save),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sessions() {
    final sessions = draft.sessions;
    return ListView(
      key: ObjectKey(session),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButton<int>(
                value: index,
                isExpanded: true,
                isDense: true,
                items: [
                  for (var i = 0; i < sessions.length; ++i)
                    DropdownMenuItem(
                      value: i,
                      child: Text(
                        '${i + 1}  ·  ${sessions[i].name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (i) {
                  if (i != null) setState(() => index = i);
                },
              ),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Session'),
              onPressed:
                  sessions.length >= 5
                      ? null
                      : () => setState(() {
                        sessions.add(Session());
                        index = sessions.length - 1;
                      }),
            ),
            IconButton(
              tooltip: 'Delete session',
              icon: const Icon(Icons.delete_outline),
              onPressed:
                  sessions.length == 1
                      ? null
                      : () => setState(() {
                        sessions.removeAt(index);
                        if (index == sessions.length) index--;
                      }),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextFormField(
          initialValue: session.name,
          key: ObjectKey(session),
          decoration: const InputDecoration(labelText: 'Session name'),
          onChanged: (name) => setState(() => session.name = name),
        ),
        for (var i = 0; i < session.parts.length; i++)
          _part(i, session.parts[i]),
        TextButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Add part'),
          onPressed:
              session.parts.length >= 10
                  ? null
                  : () => setState(() {
                    session.parts.add(Part('Rest', 5));
                  }),
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
            'Overtime keeps counting past zero. Track adds time to today’s total.',
            style: TextStyle(fontSize: 13, color: muted),
          ),
        ),
      ],
    );
  }

  Widget _part(int index, Part part) {
    return Padding(
      key: ObjectKey(part),
      padding: const EdgeInsets.only(top: 13),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                height: 30,
                width: 4,
                color: accents[index % accents.length],
              ),
              const SizedBox(width: 9),
              Expanded(
                child: TextFormField(
                  initialValue: part.name,
                  decoration: InputDecoration(labelText: 'Part ${index + 1}'),
                  onChanged: (v) => part.name = v,
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 94,
                child: TextFormField(
                  initialValue:
                      part.minutes == 0 ? '' : part.minutes.toString(),
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(3),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Minutes',
                    hintText: '1–120',
                  ),
                  onChanged: (v) => part.minutes = int.tryParse(v) ?? 0,
                ),
              ),
              IconButton(
                tooltip: 'Remove part',
                icon: const Icon(Icons.close, size: 18),
                onPressed:
                    session.parts.length == 1
                        ? null
                        : () => setState(() => session.parts.removeAt(index)),
              ),
            ],
          ),
          Row(
            children: [
              _check('Overtime', part.extendable, (v) => part.extendable = v),
              const SizedBox(width: 18),
              _check('Track', part.track, (v) => part.track = v),
            ],
          ),
        ],
      ),
    );
  }

  Widget _check(String label, bool value, ValueChanged<bool> change) {
    void toggle() => setState(() => change(!value));
    return InkWell(
      onTap: toggle,
      child: Row(
        children: [
          Checkbox(
            value: value,
            onChanged: (_) => toggle(),
            visualDensity: VisualDensity.compact,
          ),
          Text(label, style: const TextStyle(fontSize: 13)),
        ],
      ),
    );
  }

  Widget _keys() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      const Text(
        'Choose a shortcut, then press a modifier with a letter, number or Space. Press Esc to cancel.',
        style: TextStyle(color: muted, height: 1.5),
      ),
      const SizedBox(height: 14),
      for (final entry in shortcutLabels.entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text(entry.value)),
              SizedBox(
                width: 178,
                child: OutlinedButton(
                  onPressed: () {
                    capture.requestFocus();
                    setState(() => recording = entry.key);
                  },
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      recording == entry.key
                          ? 'Press keys…'
                          : shortcutLabel(draft.shortcuts[entry.key]!),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Clear ${entry.value}',
                icon: const Icon(Icons.close, size: 18),
                onPressed:
                    () => setState(() {
                      recording = null;
                      draft.shortcuts[entry.key] = '';
                    }),
              ),
            ],
          ),
        ),
    ],
  );
}
