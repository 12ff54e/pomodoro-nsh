import 'dart:convert';

class Part {
  Part(this.name, this.minutes, {this.extendable = false, this.track = false});
  String name;
  int minutes;
  bool extendable;
  bool track;

  Part.fromMap(Map data)
    : name = data['name'],
      minutes = data['minutes'],
      extendable = data['extendable'],
      track = data['track_time'];

  Map<String, dynamic> toJson() => {
    'name': name,
    'minutes': minutes,
    'extendable': extendable,
    'track_time': track,
  };
}

class Session {
  Session()
    : id = '',
      name = 'Work / Break',
      parts = [Part('Work', 25, track: true), Part('Break', 5)];

  final String id;
  String name;
  final List<Part> parts;

  String partName(int index) =>
      parts[index].name.isEmpty ? 'Part ${index + 1}' : parts[index].name;

  Session.fromMap(Map data)
    : id = data['id'],
      name = data['name'],
      parts = [for (final p in data['parts']) Part.fromMap(p)];

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'parts': parts};
}

class Settings {
  Settings.fromMap(Map data)
    : activeId = data['activeSessionId'],
      sessions = [for (final s in data['sessions']) Session.fromMap(s)],
      shortcuts = Map<String, String>.from(data['shortcuts']);

  final String activeId;
  final List<Session> sessions;
  final Map<String, String> shortcuts;

  int get index => sessions.indexWhere((s) => s.id == activeId);
  Session get active => sessions[index];
  Session relative(int offset) => sessions[(index + offset) % sessions.length];

  String encode() => const JsonEncoder.withIndent('  ').convert({
    'activeSessionId': activeId,
    'sessions': sessions,
    'shortcuts': shortcuts,
  });

  Settings copy() => Settings.fromMap(jsonDecode(encode()));
}

class Snapshot {
  Snapshot.fromMap(Map data)
    : settings = Settings.fromMap(data['settings']),
      _session =
          data['session'] == null ? null : Session.fromMap(data['session']),
      part = data['part'],
      length = data['length'],
      remaining = data['remaining'],
      running = data['running'],
      paused = data['paused'],
      today = data['today'];

  final Settings settings;
  final int part, remaining, length, today;
  final bool running, paused;
  final Session? _session;
  Session get session => _session ?? settings.active;
  bool get overtime => running && remaining <= 0;
  bool get hasNext => part + 1 < session.parts.length;
  String get name => partName(part);
  String partName(int i) => session.partName(i);
  String get toggle => running ? 'stop' : 'start';
  String get pause => paused ? 'resume' : 'pause';
}

String timeText(int seconds) {
  final absolute = seconds.abs();
  final minutes = (absolute ~/ 60).toString().padLeft(2, '0');
  final rest = (absolute % 60).toString().padLeft(2, '0');
  return '${seconds < 0 ? '−' : ''}$minutes:$rest';
}

String dailyText(int seconds) {
  if (seconds == 0) return '0m';
  if (seconds < 60) return '${seconds}s';
  final hours = seconds ~/ 3600;
  final minutes = seconds ~/ 60 % 60;
  return hours == 0 ? '${minutes}m' : '${hours}h ${minutes}m';
}
