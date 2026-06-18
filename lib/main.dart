// SPDX-FileCopyrightText: 2026 Joel Winarske <joel.winarske@gmail.com>
// SPDX-License-Identifier: Apache-2.0
//
// micro_cluster — an interactive automotive micro-HMI for a 240x240 ST7789
// SPI LCD, driven by the ivi-homescreen software backend on a Radxa Zero 3.
//
// Input comes from the Waveshare 1.3" LCD HAT joystick + buttons (gpio-keys),
// surfaced as HardwareKeyboard events through the software backend's libinput
// seat:
//   joystick Left/Right (arrowLeft/Right) -> switch page  Climate / Fan / Drive
//   joystick Up/Down    (arrowUp/Down)    -> adjust the active value
//   joystick Press      (enter)           -> power / standby
//   KEY1/KEY2/KEY3      (A / B / C)       -> toggle  A/C · AUTO · RECIRC
//
// The panel tops out near 51 fps, so every transition is a short eased tween
// (no fast continuous motion) — it stays buttery at the panel's refresh.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const MicroClusterApp());
}

class MicroClusterApp extends StatelessWidget {
  const MicroClusterApp({super.key});
  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ClusterScreen(),
    );
  }
}

// ── Pages ────────────────────────────────────────────────────────────────
enum Page { climate, fan, drive }

const _coolBlue = Color(0xFF38BDF8);
const _warmAmber = Color(0xFFFB923C);
const _fanTeal = Color(0xFF2DD4BF);
const _driveColors = [Color(0xFF4ADE80), Color(0xFF60A5FA), Color(0xFFF87171)];
const _driveNames = ['ECO', 'COMFORT', 'SPORT'];

class ClusterScreen extends StatefulWidget {
  const ClusterScreen({super.key});
  @override
  State<ClusterScreen> createState() => _ClusterScreenState();
}

class _ClusterScreenState extends State<ClusterScreen>
    with TickerProviderStateMixin {
  Page _page = Page.climate;
  bool _power = true;

  // Per-page values.
  double _temp = 21.0; // 16.0 .. 28.0, step 0.5
  int _fan = 3; // 0 .. 7
  int _drive = 1; // index into _driveNames

  // Toggles (KEY1/2/3).
  bool _ac = true, _auto = true, _recirc = false;

  // Eased fill + accent that the gauge actually paints.
  late final AnimationController _ease = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  late Animation<double> _fillAnim = AlwaysStoppedAnimation(_targetFill);
  late Animation<Color?> _accentAnim = AlwaysStoppedAnimation(_targetAccent);
  double _fillFrom = 0;
  Color _accentFrom = _coolBlue;

  // Slow ambient breathing glow (well under the refresh rate).
  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    _fillFrom = _targetFill;
    _accentFrom = _targetAccent;
    _retarget(animate: false);
    // Handle the LCD-HAT keys on the global HardwareKeyboard handler so they
    // work regardless of widget focus (an embedded view has no window-manager
    // focus, and a focus-routed handler would never fire).
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _ease.dispose();
    _glow.dispose();
    super.dispose();
  }

  double get _targetFill {
    switch (_page) {
      case Page.climate:
        return (_temp - 16.0) / (28.0 - 16.0);
      case Page.fan:
        return _fan / 7.0;
      case Page.drive:
        return _drive / (_driveNames.length - 1);
    }
  }

  Color get _targetAccent {
    switch (_page) {
      case Page.climate:
        return Color.lerp(_coolBlue, _warmAmber, _targetFill)!;
      case Page.fan:
        return _fanTeal;
      case Page.drive:
        return _driveColors[_drive];
    }
  }

  void _retarget({bool animate = true}) {
    _fillFrom = _fillAnim.value;
    _accentFrom = _accentAnim.value ?? _accentFrom;
    _fillAnim = Tween(
      begin: _fillFrom,
      end: _targetFill,
    ).animate(CurvedAnimation(parent: _ease, curve: Curves.easeOutCubic));
    _accentAnim = ColorTween(
      begin: _accentFrom,
      end: _targetAccent,
    ).animate(CurvedAnimation(parent: _ease, curve: Curves.easeOutCubic));
    if (animate) {
      _ease.forward(from: 0);
    } else {
      _ease.value = 1;
    }
  }

  // ── Input ────────────────────────────────────────────────────────────
  // Global HardwareKeyboard handler. Returns true to consume the keys we own.
  bool _handleKey(KeyEvent e) {
    print('[KEY] ${e.runtimeType} id=${e.logicalKey.keyId}'); // TEMP probe
    final isPress = e is KeyDownEvent;
    final isRepeat = e is KeyRepeatEvent;
    if (!isPress && !isRepeat) return false;
    final k = e.logicalKey;

    // Up/Down adjust — allow auto-repeat for a held joystick.
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      if (_power) _adjust(k == LogicalKeyboardKey.arrowUp ? 1 : -1);
      return true;
    }
    // The rest only on a fresh press.
    if (!isPress) return false;
    if (k == LogicalKeyboardKey.arrowLeft) {
      _cyclePage(-1);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _cyclePage(1);
    } else if (k == LogicalKeyboardKey.enter) {
      setState(() => _power = !_power);
      _retarget();
    } else if (k == LogicalKeyboardKey.keyA) {
      setState(() => _recirc = !_recirc); // KEY1 -> RECIRC (rightmost chip)
    } else if (k == LogicalKeyboardKey.keyB) {
      setState(() => _auto = !_auto);
    } else if (k == LogicalKeyboardKey.keyC) {
      setState(() => _ac = !_ac); // KEY3 -> A/C (leftmost chip)
    } else {
      return false;
    }
    return true;
  }

  void _cyclePage(int dir) {
    setState(() {
      _page = Page.values[(_page.index + dir) % Page.values.length];
    });
    _retarget();
  }

  void _adjust(int dir) {
    setState(() {
      switch (_page) {
        case Page.climate:
          _temp = (_temp + dir * 0.5).clamp(16.0, 28.0);
          break;
        case Page.fan:
          _fan = (_fan + dir).clamp(0, 7);
          break;
        case Page.drive:
          _drive = (_drive + dir).clamp(0, _driveNames.length - 1);
          break;
      }
    });
    _retarget();
  }

  // ── Readout text ──────────────────────────────────────────────────────
  String get _pageLabel => switch (_page) {
    Page.climate => 'CLIMATE',
    Page.fan => 'FAN SPEED',
    Page.drive => 'DRIVE MODE',
  };

  String get _value => switch (_page) {
    Page.climate => _temp.toStringAsFixed(_temp % 1 == 0 ? 0 : 1),
    Page.fan => _fan == 0 ? 'OFF' : '$_fan',
    Page.drive => _driveNames[_drive],
  };

  String get _unit => switch (_page) {
    Page.climate => '°C',
    Page.fan => _fan == 0 ? '' : 'LVL',
    Page.drive => '',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF05070D),
      body: Center(
        child: SizedBox(
          width: 240,
          height: 240,
          child: AnimatedBuilder(
            animation: Listenable.merge([_ease, _glow]),
            builder: (context, _) {
              final accent = (_accentAnim.value ?? _targetAccent);
              final dim = _power ? 1.0 : 0.32;
              return Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: const Size(240, 240),
                    painter: GaugePainter(
                      fill: _fillAnim.value.clamp(0.0, 1.0),
                      accent: accent,
                      glow: _glow.value,
                      power: _power,
                    ),
                  ),
                  _centerReadout(accent, dim),
                  Positioned(top: 18, child: _pageDots(accent)),
                  Positioned(bottom: 16, child: _toggleRow(accent, dim)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _centerReadout(Color accent, double dim) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _power ? _pageLabel : 'STANDBY',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.45 * dim),
            fontSize: 11,
            letterSpacing: 3,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(scale: a, child: c),
          ),
          child: Row(
            key: ValueKey('${_page}_${_value}_$_power'),
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _power ? _value : '—',
                style: TextStyle(
                  color: Color.lerp(
                    Colors.white,
                    accent,
                    0.15,
                  )!.withValues(alpha: dim),
                  fontSize: _page == Page.drive ? 34 : 52,
                  height: 1.0,
                  fontWeight: FontWeight.w300,
                  letterSpacing: -1,
                ),
              ),
              if (_power && _unit.isNotEmpty) ...[
                const SizedBox(width: 3),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _unit,
                    style: TextStyle(
                      color: accent.withValues(alpha: 0.9),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _pageDots(Color accent) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(Page.values.length, (i) {
        final on = i == _page.index;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: on ? 16 : 5,
          height: 5,
          decoration: BoxDecoration(
            color: on ? accent : Colors.white.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(3),
          ),
        );
      }),
    );
  }

  Widget _toggleRow(Color accent, double dim) {
    Widget chip(IconData icon, String label, bool on) {
      final c = on ? accent : Colors.white.withValues(alpha: 0.30);
      return AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: dim,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: c),
            const SizedBox(height: 1),
            Text(
              label,
              style: TextStyle(
                color: c,
                fontSize: 8,
                fontWeight: FontWeight.w600,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chip(Icons.ac_unit, 'A/C', _ac),
        const SizedBox(width: 22),
        chip(Icons.auto_mode, 'AUTO', _auto),
        const SizedBox(width: 22),
        chip(Icons.sync, 'RECIRC', _recirc),
      ],
    );
  }
}

// ── Gauge painter ──────────────────────────────────────────────────────────
class GaugePainter extends CustomPainter {
  GaugePainter({
    required this.fill,
    required this.accent,
    required this.glow,
    required this.power,
  });

  final double fill; // 0..1
  final Color accent;
  final double glow; // 0..1 ambient
  final bool power;

  static const double _start = 3 * math.pi / 4; // 135°
  static const double _sweep = 3 * math.pi / 2; // 270°

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 22;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const stroke = 13.0;

    // Ambient outer glow (subtle breathing).
    if (power) {
      final gp = Paint()
        ..color = accent.withValues(alpha: 0.05 + 0.07 * glow)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke + 14
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
      canvas.drawArc(rect, _start, _sweep, false, gp);
    }

    // Track.
    final track = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, _start, _sweep, false, track);

    // Tick marks.
    const ticks = 28;
    final tickPaint = Paint()..strokeWidth = 1.4;
    for (int i = 0; i <= ticks; i++) {
      final t = i / ticks;
      final a = _start + _sweep * t;
      final lit = t <= fill && power;
      tickPaint.color = lit
          ? accent.withValues(alpha: 0.9)
          : Colors.white.withValues(alpha: 0.12);
      final r1 = radius + stroke / 2 + 3;
      final r2 = r1 + (i % 7 == 0 ? 6 : 3);
      canvas.drawLine(
        center + Offset(math.cos(a), math.sin(a)) * r1,
        center + Offset(math.cos(a), math.sin(a)) * r2,
        tickPaint,
      );
    }

    // Progress arc (gradient for depth, rounded caps).
    if (power && fill > 0.001) {
      final shader = SweepGradient(
        startAngle: _start,
        endAngle: _start + _sweep,
        colors: [accent.withValues(alpha: 0.45), accent],
        stops: const [0.0, 1.0],
        transform: GradientRotation(_start),
      ).createShader(rect);
      final prog = Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, _start, _sweep * fill, false, prog);

      // Marker dot with glow at the progress end.
      final ma = _start + _sweep * fill;
      final mp = center + Offset(math.cos(ma), math.sin(ma)) * radius;
      canvas.drawCircle(
        mp,
        7,
        Paint()
          ..color = accent.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawCircle(mp, 4.5, Paint()..color = Colors.white);
      canvas.drawCircle(mp, 2.4, Paint()..color = accent);
    }
  }

  @override
  bool shouldRepaint(GaugePainter old) =>
      old.fill != fill ||
      old.accent != accent ||
      old.glow != glow ||
      old.power != power;
}
