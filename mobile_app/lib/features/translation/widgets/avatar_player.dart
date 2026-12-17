import 'dart:math' as math;

import 'package:flutter/material.dart';

class AvatarPlayer extends StatefulWidget {
  final List<String> sequence;
  final bool playing;
  final bool large;
  final int restartToken;
  final ValueChanged<int>? onStepChanged;

  const AvatarPlayer({
    super.key,
    required this.sequence,
    required this.playing,
    this.large = false,
    this.restartToken = 0,
    this.onStepChanged,
  });

  @override
  State<AvatarPlayer> createState() => _AvatarPlayerState();
}

class _AvatarPlayerState extends State<AvatarPlayer> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) {
          _next();
        }
      });
    if (widget.playing && widget.sequence.isNotEmpty) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(covariant AvatarPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sequence.join('|') != widget.sequence.join('|')) {
      _index = 0;
    }
    if (oldWidget.restartToken != widget.restartToken) {
      _index = 0;
      _ctrl.stop();
      widget.onStepChanged?.call(0);
      if (widget.playing && widget.sequence.isNotEmpty) {
        _ctrl.forward(from: 0);
      }
      return;
    }
    if (widget.playing && widget.sequence.isNotEmpty) {
      if (!_ctrl.isAnimating) _ctrl.forward(from: 0);
    } else {
      _ctrl.stop();
    }
  }

  void _next() {
    if (!mounted || widget.sequence.isEmpty) return;
    if (_index < widget.sequence.length - 1) {
      setState(() => _index++);
      widget.onStepChanged?.call(_index);
      if (widget.playing) _ctrl.forward(from: 0);
    } else {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final token = widget.sequence.isEmpty
        ? 'SIAP'
        : widget.sequence[_index.clamp(0, widget.sequence.length - 1)];
    final pose = _poseFor(token);
    final size = widget.large ? 220.0 : 170.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: 'Avatar isyarat menampilkan gerakan $token',
          child: SizedBox(
            height: size,
            width: size,
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (context, _) {
                final t = Curves.easeInOut.transform(_ctrl.value);
                return CustomPaint(
                  painter: _AvatarPainter(
                    progress: t,
                    pose: pose,
                    color: Theme.of(context).colorScheme.primary,
                    accent: Theme.of(context).colorScheme.tertiary,
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Container(
            key: ValueKey(token),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              token,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: widget.large ? 18 : 15,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ),
        if (widget.sequence.length > 1) ...[
          const SizedBox(height: 6),
          Text(
            'Gerakan ${_index + 1} dari ${widget.sequence.length}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  _AvatarPose _poseFor(String token) {
    final t = token.toUpperCase();
    if (t.contains('TANYA') || t.contains('APA') || t.contains('DIMANA') || t.contains('KAPAN')) {
      return const _AvatarPose(leftArm: -0.8, rightArm: -1.4, headTilt: 0.12, bounce: 1);
    }
    if (t.contains('SAYA')) {
      return const _AvatarPose(leftArm: -0.3, rightArm: -2.2, headTilt: 0.0, bounce: 0.3);
    }
    if (t.contains('MAU') || t.contains('INGIN')) {
      return const _AvatarPose(leftArm: -1.2, rightArm: -1.2, headTilt: 0.05, bounce: 0.6);
    }
    if (t.contains('TERIMA') || t.contains('KASIH')) {
      return const _AvatarPose(leftArm: -0.6, rightArm: -0.6, headTilt: -0.12, bounce: 0.4);
    }
    if (t.contains('TIDAK') || t.contains('JANGAN')) {
      return const _AvatarPose(leftArm: -1.8, rightArm: -1.8, headTilt: 0.0, bounce: 0.2);
    }
    if (t.contains('HALO') || t.contains('HAI')) {
      return const _AvatarPose(leftArm: -0.4, rightArm: -2.6, headTilt: 0.08, bounce: 0.8);
    }
    // deterministic variety based on token
    final hash = t.codeUnits.fold<int>(0, (a, b) => a + b);
    final l = -0.5 - (hash % 5) * 0.2;
    final r = -0.8 - ((hash ~/ 3) % 5) * 0.25;
    return _AvatarPose(leftArm: l, rightArm: r, headTilt: ((hash % 3) - 1) * 0.06, bounce: 0.5);
  }
}

class _AvatarPose {
  final double leftArm;
  final double rightArm;
  final double headTilt;
  final double bounce;
  const _AvatarPose({required this.leftArm, required this.rightArm, required this.headTilt, required this.bounce});
}

class _AvatarPainter extends CustomPainter {
  final double progress;
  final _AvatarPose pose;
  final Color color;
  final Color accent;

  _AvatarPainter({required this.progress, required this.pose, required this.color, required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2 + 10);
    canvas.drawCircle(c, 82, Paint()..color = color.withValues(alpha: 0.05));
    canvas.drawCircle(c, 64, Paint()..color = color.withValues(alpha: 0.04));
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = color.withValues(alpha: 0.12);
    final accentStroke = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;

    final bob = math.sin(progress * math.pi) * 4 * pose.bounce;

    // head
    final headCenter = Offset(c.dx, c.dy - 58 + bob);
    canvas.drawCircle(headCenter, 22, fill);
    canvas.drawCircle(headCenter, 22, stroke);

    // face
    final eyePaint = Paint()..color = color;
    canvas.drawCircle(headCenter.translate(-7, -3 + pose.headTilt * 10), 2.2, eyePaint);
    canvas.drawCircle(headCenter.translate(7, -3 - pose.headTilt * 10), 2.2, eyePaint);
    final mouth = Path()
      ..moveTo(headCenter.dx - 6, headCenter.dy + 7)
      ..quadraticBezierTo(headCenter.dx, headCenter.dy + 11 + pose.headTilt * 6, headCenter.dx + 6, headCenter.dy + 7);
    canvas.drawPath(mouth, stroke..strokeWidth = 2.5);

    // body
    final neck = Offset(c.dx, c.dy - 36 + bob);
    final hip = Offset(c.dx, c.dy + 28 + bob);
    canvas.drawLine(neck, hip, stroke..strokeWidth = 6);

    // shoulders
    final shoulder = Offset(c.dx, c.dy - 24 + bob);
    // arms animated
    final wave = math.sin(progress * math.pi * 2) * 0.25;
    _drawArm(canvas, shoulder.translate(-2, 0), pose.leftArm + wave, 34, true, accentStroke);
    _drawArm(canvas, shoulder.translate(2, 0), pose.rightArm - wave, 34, false, accentStroke);

    // legs
    final legPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(hip, hip.translate(-16, 38), legPaint);
    canvas.drawLine(hip, hip.translate(16, 38), legPaint);

    // ground hint
    final base = Paint()
      ..color = color.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawLine(Offset(c.dx - 40, hip.dy + 42), Offset(c.dx + 40, hip.dy + 42), base);
  }

  void _drawArm(Canvas canvas, Offset shoulder, double angle, double len, bool left, Paint paint) {
    final dir = left ? -1.0 : 1.0;
    final elbow = Offset(
      shoulder.dx + dir * math.cos(angle) * len,
      shoulder.dy + math.sin(angle) * len,
    );
    final hand = Offset(
      elbow.dx + dir * math.cos(angle + 0.5 * dir) * (len * 0.75),
      elbow.dy + math.sin(angle + 0.5 * dir) * (len * 0.75),
    );
    canvas.drawLine(shoulder, elbow, paint);
    canvas.drawLine(elbow, hand, paint);
    canvas.drawCircle(hand, 4.5, Paint()..color = paint.color);
  }

  @override
  bool shouldRepaint(covariant _AvatarPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.pose != pose ||
        oldDelegate.color != color ||
        oldDelegate.accent != accent;
  }
}
