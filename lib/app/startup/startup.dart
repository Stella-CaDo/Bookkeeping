import 'dart:math';

import 'package:capsule_ledger/app/startup/bite_audio.dart';
import 'package:capsule_ledger/app/startup/jelly.dart';
import 'package:capsule_ledger/features/capsule_machine/audio/capsule_sound_engine.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keeps the same live navigator mounted through the entire cold start.
class StartupReveal extends ConsumerStatefulWidget {
  const StartupReveal({required this.theme, required this.child, super.key});
  final ThemeManifest theme;
  final Widget child;

  @override
  ConsumerState<StartupReveal> createState() => _StartupRevealState();
}

class _StartupRevealState extends ConsumerState<StartupReveal>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const duration = Duration(milliseconds: 2025);
  late final Ticker ticker = createTicker(_tick);
  final progress = ValueNotifier<double>(0);
  Duration previous = Duration.zero;
  bool started = false;
  int nextBite = 0;
  BiteAudio? audio;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      started = true;
      _finish();
    } else if (!started) {
      started = true;
      if (ref.read(soundEffectsEnabledProvider)) {
        audio = ref.read(biteAudioFactoryProvider)();
        audio!.prepare();
      }
      ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    // Do not jump over a capsule when first layout or a shader stalls a frame.
    final delta = elapsed - previous;
    previous = elapsed;
    final seconds = progress.value + min(delta.inMicroseconds, 50000) / 1e6;
    if (seconds >= duration.inMilliseconds / 1000) {
      _finish();
      return;
    }
    progress.value = seconds;
    // Trigger at mouth contact. A missed sound must never queue behind a bite.
    if (nextBite < bites.length && seconds >= bites[nextBite] - .040) {
      final index = nextBite++;
      if (ref.read(soundEffectsEnabledProvider)) audio?.play(index);
    }
    if (seconds >= 1.635) _release();
  }

  void _release() {
    audio?.dispose();
    audio = null;
  }

  void _finish() {
    ticker.stop();
    progress.value = duration.inMilliseconds / 1000;
    _release();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _finish();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker.dispose();
    progress.dispose();
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progress,
      child: widget.child,
      builder: (context, child) {
        final t = progress.value;
        final done = t >= duration.inMilliseconds / 1000;
        final elapsed = t - 1.635;
        final settle = ramp(elapsed / .39);
        final zoom = 1 - .065 * pow(1 - settle, 2) * cos(4.6 * settle);
        return AbsorbPointer(
          absorbing: !done,
          child: ExcludeSemantics(
            excluding: !done,
            child: CustomPaint(
              painter: done ? null : _JellyPainter(t, widget.theme),
              foregroundPainter:
                  done ? null : _EdgePainter(elapsed, widget.theme.isDark),
              child: ClipPath(
                clipBehavior: elapsed >= .335 ? Clip.none : Clip.antiAlias,
                clipper: _Window(elapsed),
                child: Opacity(
                  opacity: smooth(elapsed / .064),
                  child: Transform.scale(
                    alignment: const Alignment(0, 23 / 422),
                    scale: zoom,
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _JellyPainter extends CustomPainter {
  const _JellyPainter(this.time, this.theme);
  final double time;
  final ThemeManifest theme;
  @override
  void paint(Canvas canvas, Size size) => paintJelly(canvas, size, time, theme);
  @override
  bool shouldRepaint(_JellyPainter old) =>
      old.time != time || old.theme != theme;
}

// Fit the jelly uniformly, then let the opening cover the actual viewport.
RRect _opening(Size size, double elapsed) {
  final unit = min(size.width / 390, size.height / 844);
  final lift = smooth(elapsed / .335);
  final expand = 1 - pow(1 - ramp(elapsed / .335), 3).toDouble();
  final center = size.center(Offset(0, 23 * unit * (1 - lift)));
  final width = 213 * unit * (1 - expand) + (size.width + 4) * expand;
  final height = 18 * unit * (1 - lift) + (size.height + 7) * lift;
  return RRect.fromRectAndRadius(
    Rect.fromCenter(center: center, width: width, height: height),
    Radius.circular(min(height / 2, 85 * unit * (1 - lift))),
  );
}

class _Window extends CustomClipper<Path> {
  const _Window(this.elapsed);
  final double elapsed;
  @override
  Path getClip(Size size) => Path()..addRRect(_opening(size, elapsed));
  @override
  bool shouldReclip(_Window old) => old.elapsed != elapsed;
}

class _EdgePainter extends CustomPainter {
  const _EdgePainter(this.elapsed, this.dark);
  final double elapsed;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    if (elapsed <= 0 || elapsed >= .335) return;
    final shape = _opening(size, elapsed);
    final alpha = smooth(elapsed / .064);
    final lift = smooth(elapsed / .335);
    final edge = alpha * (1 - smooth(elapsed / .25));
    canvas.save();
    canvas.clipPath(Path()..addRRect(shape));
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..color = Color(dark ? 0xffff8359 : 0xffda6537)
            .withValues(alpha: .23 * alpha * (1 - lift))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.restore();
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6 * (1 - lift)
        ..color = const Color(0xffff8057).withValues(alpha: .82 * edge),
    );
    canvas.drawRRect(
      shape.deflate(2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xffffeed6).withValues(alpha: .9 * edge),
    );
  }

  @override
  bool shouldRepaint(_EdgePainter old) =>
      old.elapsed != elapsed || old.dark != dark;
}
