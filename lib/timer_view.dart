import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'model.dart';

const background = Color(0xff151621);
const surface = Color(0xff20222f);
const muted = Color(0xffa8abbd);
const accents = [
  Color(0xffff796f),
  Color(0xff57d4b1),
  Color(0xff88b9ff),
  Color(0xffffce72),
  Color(0xffbf9dfd),
];

ThemeData appTheme() {
  final colors = ColorScheme.fromSeed(
    seedColor: accents.first,
    brightness: Brightness.dark,
    surface: background,
  ).copyWith(primary: accents.first, onPrimary: background);
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: background,
    fontFamily: 'Segoe UI',
    iconTheme: const IconThemeData(color: muted, size: 21),
    dividerColor: const Color(0xff303342),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        textStyle: const TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        foregroundColor: background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
  );
}

typedef Command = FutureOr<void> Function(String name, [String? argument]);

class TimerView extends StatelessWidget {
  const TimerView({
    super.key,
    required this.state,
    required this.command,
    required this.settings,
    this.resize,
  });
  final Snapshot state;
  final Command command;
  final VoidCallback settings;
  final ValueChanged<bool>? resize;

  bool get _canSwitch => !state.running && state.settings.sessions.length > 1;

  Color get accent =>
      state.overtime ? accents.first : accents[state.part % accents.length];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Arrow keys must not arm a button for the next Space or Enter.
      // Tab still lets keyboard users deliberately focus a control.
      body: Actions(
        actions: {DirectionalFocusIntent: DoNothingAction()},
        child: Focus(
          autofocus: true,
          child: LayoutBuilder(
            builder: (_, size) {
              if (resize == null) {
                return SafeArea(child: Center(child: _mobile()));
              }
              if (size.maxHeight < 160) return _compact();
              return Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                    width: 420,
                    height: 520,
                    child: Column(
                      children: [
                        _header(),
                        const SizedBox(height: 5),
                        _dial(),
                        const SizedBox(height: 22),
                        _buttons(),
                        const Spacer(),
                        _footer(),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _mobile() => LayoutBuilder(
    builder: (_, size) {
      if (size.maxWidth >= 600 && size.maxHeight < 520) {
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(child: _dial()),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: 390,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _header(),
                      const SizedBox(height: 20),
                      _buttons(),
                      const SizedBox(height: 28),
                      _footer(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      }
      // Let the dial travel to the edges even when the controls are narrower.
      const controls = BoxConstraints(maxWidth: 480);
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 800),
        child: Column(
          children: [
            ConstrainedBox(constraints: controls, child: _header()),
            Expanded(child: Center(child: _dial())),
            const SizedBox(height: 16),
            FittedBox(fit: BoxFit.scaleDown, child: _buttons()),
            const SizedBox(height: 32),
            ConstrainedBox(constraints: controls, child: _footer()),
          ],
        ),
      );
    },
  );

  FutureOr<void> _select(String id) => command('select', id);

  Widget _sessionClock(Widget Function(Session) clock) =>
      _canSwitch
          ? _SessionSwipe(
            settings: state.settings,
            onSelect: _select,
            clock: clock,
          )
          : clock(state.session);

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 14, 10),
      child: Row(
        children: [
          if (_canSwitch)
            IconButton(
              tooltip: 'Previous session',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _select(state.settings.relative(-1).id),
            )
          else ...[
            Icon(Icons.timer_outlined, color: accent, size: 24),
            const SizedBox(width: 9),
          ],
          Expanded(
            child: Text(
              state.session.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          if (_canSwitch)
            IconButton(
              tooltip: 'Next session',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => _select(state.settings.relative(1).id),
            ),
          if (resize != null)
            IconButton(
              tooltip: 'Dock to top',
              icon: const Icon(Icons.vertical_align_top_rounded),
              onPressed: () => resize!(true),
            ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: settings,
          ),
        ],
      ),
    );
  }

  Widget _dial() => SizedBox(
    width: double.infinity,
    height: 296,
    child: _sessionClock(
      (session) => Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: _face(session),
          ),
        ),
      ),
    ),
  );

  Widget _face(Session session) {
    final label =
        state.paused
            ? 'Paused'
            : state.overtime
            ? 'Overtime'
            : 'Part ${state.part + 1} of ${session.parts.length}';
    return CustomPaint(
      painter: DialPainter(
        accent,
        state.running ? (state.remaining / state.length).clamp(0, 1) : 1,
        state.overtime,
      ),
      child: SizedBox.square(
        dimension: 288,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 170,
              child: Text(
                session.partName(state.part).toUpperCase(),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: accent,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.8,
                ),
              ),
            ),
            const SizedBox(height: 5),
            SizedBox(
              width: 212,
              height: 85,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _clock(session, 73),
              ),
            ),
            const SizedBox(height: 9),
            Text(
              label,
              style: TextStyle(
                color: state.paused || state.overtime ? accent : muted,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _clock(Session session, double size) => Text(
    timeText(
      session.id == state.session.id
          ? state.remaining
          : session.parts.first.minutes * 60,
    ),
    maxLines: 1,
    style: TextStyle(
      fontSize: size,
      height: 1.1,
      letterSpacing: -size * .04,
      fontFeatures: const [FontFeature.tabularFigures()],
      fontWeight: FontWeight.w600,
      color: state.overtime ? accents.first : const Color(0xfffaf9fd),
    ),
  );

  Widget _buttons() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (state.running) ...[
        _roundButton('Stop', Icons.stop_rounded, () => command('stop')),
        const SizedBox(width: 12),
      ],
      SizedBox(
        width: state.running ? 160 : 204,
        height: 54,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: accent),
          onPressed: () => command(state.running ? state.pause : 'start'),
          icon: Icon(
            state.running && !state.paused
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
            size: 24,
          ),
          label: Text(
            state.paused
                ? 'Resume'
                : state.running
                ? 'Pause'
                : 'Start',
          ),
        ),
      ),
      if (state.running && state.hasNext) ...[
        const SizedBox(width: 12),
        _roundButton(
          'Next part',
          Icons.skip_next_rounded,
          () => command('next'),
        ),
      ],
    ],
  );

  Widget _roundButton(String label, IconData icon, VoidCallback action) =>
      IconButton.filledTonal(
        tooltip: label,
        onPressed: action,
        icon: Icon(icon, size: 25),
        style: IconButton.styleFrom(
          fixedSize: const Size.square(54),
          backgroundColor: surface,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      );

  Widget _footer() => Container(
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: Color(0xff303342))),
    ),
    height: 58,
    margin: const EdgeInsets.symmetric(horizontal: 24),
    child: Row(
      children: [
        Expanded(
          flex: 4,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.bar_chart_rounded, size: 19),
                const SizedBox(width: 7),
                const Text('Today  ', style: TextStyle(color: muted)),
                Text(
                  dailyText(state.today),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 6,
          child: Text.rich(
            TextSpan(
              children: [
                if (state.hasNext) ...[
                  const TextSpan(
                    text: 'Next  ',
                    style: TextStyle(color: muted),
                  ),
                  TextSpan(text: state.partName(state.part + 1)),
                  TextSpan(
                    text:
                        ' · ${state.session.parts[state.part + 1].minutes} min',
                    style: const TextStyle(color: muted),
                  ),
                ] else
                  const TextSpan(
                    text: 'Last part',
                    style: TextStyle(color: muted),
                  ),
              ],
            ),
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );

  Widget _compact() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Row(
      children: [
        Container(
          width: 4,
          height: 38,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _sessionClock(
            (session) => Align(
              alignment: Alignment.centerLeft,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    state.paused ? 'Paused' : session.partName(state.part),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _clock(session, 29),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (state.running)
          IconButton(
            tooltip: 'Stop',
            icon: const Icon(Icons.stop_rounded),
            onPressed: () => command('stop'),
          ),
        IconButton(
          tooltip:
              state.paused
                  ? 'Resume'
                  : state.running
                  ? 'Pause'
                  : 'Start',
          color: accent,
          icon: Icon(
            state.running && !state.paused
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
          ),
          onPressed: () => command(state.running ? state.pause : 'start'),
        ),
        if (state.running && state.hasNext)
          IconButton(
            tooltip: 'Next part',
            icon: const Icon(Icons.skip_next_rounded),
            onPressed: () => command('next'),
          ),
        IconButton(
          tooltip: 'Undock',
          icon: const Icon(Icons.open_in_full_rounded, size: 18),
          onPressed: () => resize!(false),
        ),
      ],
    ),
  );
}

class _SessionSwipe extends StatefulWidget {
  const _SessionSwipe({
    required this.settings,
    required this.onSelect,
    required this.clock,
  });

  final Settings settings;
  final FutureOr<void> Function(String) onSelect;
  final Widget Function(Session) clock;

  @override
  State<_SessionSwipe> createState() => _SessionSwipeState();
}

class _SessionSwipeState extends State<_SessionSwipe>
    with SingleTickerProviderStateMixin {
  static const _swipeDistance = 48.0;
  late final _slide = AnimationController(
    vsync: this,
    lowerBound: -1,
    upperBound: 1,
    value: 0,
  );
  PointerDownEvent? _start;
  // Keep both faces anchored to the original session while Rust saves the new one.
  Settings? _origin;

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  void _begin(PointerDownEvent event) {
    if (_start != null) {
      _settle(0);
    } else if (_origin == null && event.buttons == kPrimaryButton) {
      setState(() {
        _start = event;
        _origin = widget.settings;
      });
    }
  }

  void _drag(PointerEvent event) {
    final start = _start;
    if (start == null || event.pointer != start.pointer) return;
    final delta = event.localPosition - start.localPosition;
    final dx = delta.dx.abs() > delta.dy.abs() ? delta.dx : 0.0;
    _slide.value = dx / context.size!.width;
    if (event is PointerUpEvent) {
      _settle(dx.abs() >= _swipeDistance ? dx.sign.toInt() : 0);
    }
  }

  Future<void> _settle(int side) async {
    if (_start == null) return;
    setState(() => _start = null);
    final animation = _slide.animateTo(
      side.toDouble(),
      duration: Duration(milliseconds: side == 0 ? 160 : 240),
      curve: Curves.easeOutCubic,
    );
    if (side != 0) await widget.onSelect(_origin!.relative(-side).id);
    await animation;
    if (!mounted) return;
    setState(() {
      _origin = null;
      _slide.value = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = _origin ?? widget.settings;
    return MouseRegion(
      cursor:
          _start == null
              ? SystemMouseCursors.grab
              : SystemMouseCursors.grabbing,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _begin,
        onPointerMove: _drag,
        onPointerUp: _drag,
        onPointerCancel: (_) => _settle(0),
        child: ClipRect(
          child: AnimatedBuilder(
            animation: _slide,
            builder: (_, current) {
              final x = _slide.value;
              return Stack(
                fit: StackFit.expand,
                children: [
                  FractionalTranslation(
                    translation: Offset(x, 0),
                    child: current,
                  ),
                  if (x != 0)
                    FractionalTranslation(
                      translation: Offset(x - x.sign, 0),
                      child: ExcludeSemantics(
                        child: widget.clock(settings.relative(-x.sign.toInt())),
                      ),
                    ),
                ],
              );
            },
            child: widget.clock(settings.active),
          ),
        ),
      ),
    );
  }
}

class DialPainter extends CustomPainter {
  const DialPainter(this.accent, this.fraction, this.overtime);
  final Color accent;
  final double fraction;
  final bool overtime;

  @override
  void paint(Canvas canvas, Size size) {
    const cycle = math.pi * 2;
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 5;
    final arc = Rect.fromCircle(center: center, radius: radius);
    final stroke =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 7;
    canvas.drawCircle(center, radius, stroke..color = const Color(0xff2d3041));
    canvas.drawArc(
      arc,
      -math.pi / 2,
      cycle * (overtime ? 1 : fraction),
      false,
      stroke..color = accent,
    );
    for (var i = 0; i < 60; i++) {
      final unit = Offset.fromDirection(cycle * i / 60 - math.pi / 2);
      final major = i % 5 == 0;
      stroke
        ..color = major ? const Color(0xff727487) : const Color(0xff383b4e)
        ..strokeWidth = major ? 2 : 1.4;
      canvas.drawLine(
        center + unit * (radius - 14),
        center + unit * (radius - (major ? 23 : 18)),
        stroke,
      );
    }
    if (!overtime) {
      final point =
          center + Offset.fromDirection(cycle * fraction - math.pi / 2, radius);
      canvas.drawCircle(point, 7, Paint()..color = accent);
      canvas.drawCircle(point, 3.4, Paint()..color = background);
    }
  }

  @override
  bool shouldRepaint(DialPainter old) =>
      fraction != old.fraction ||
      accent != old.accent ||
      overtime != old.overtime;
}
