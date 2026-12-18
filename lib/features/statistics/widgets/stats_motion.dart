import 'dart:async';
import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:material_ui/material_ui.dart';

/// Pure-math easing, stagger, and rolling-number helpers for the Statistics
/// dashboard viewport-reveal and incremental update choreography.
abstract final class StatsMotionSpec {
  /// Default duration for a card's first-entry bar-growth + rolling-number
  /// reveal animation.
  static const Duration defaultDuration = Duration(milliseconds: 880);

  /// Default duration for smooth incremental updates to changed numbers,
  /// progress bars, donut slices, and bar heights after initial reveal.
  static const Duration incrementalDuration = Duration(milliseconds: 380);

  /// Default deceleration curve for incremental data transitions.
  static const Curve incrementalCurve = Curves.easeOutCubic;

  /// Clamps [value] into `0.0..1.0`.
  static double clamp01(double value) => value.clamp(0.0, 1.0);

  /// Smooth, brisk-start / silky-settle deceleration curve for rolling numbers
  /// and continuous fills.
  static double rollEase(double t) {
    final double p = clamp01(t);
    return 1.0 - math.pow(1.0 - p, 3.2).toDouble();
  }

  /// Evaluates a staggered sub-interval `[start, end]` of [progress] with
  /// smooth cubic-out easing, ideal for wave-growing bars and rows.
  static double staggeredEase(
    double progress, {
    required int index,
    required int totalCount,
    double maxStaggerSpread = 0.34,
  }) {
    if (progress <= 0.0) {
      return 0.0;
    }
    if (progress >= 1.0) {
      return 1.0;
    }
    final int denom = math.max(1, totalCount - 1);
    final double frac = totalCount <= 1 ? 0.0 : (index / denom).clamp(0.0, 1.0);
    final double start = frac * maxStaggerSpread;
    final double span = math.max(0.25, 1.0 - maxStaggerSpread);
    final double localT = clamp01((progress - start) / span);
    return 1.0 - math.pow(1.0 - localT, 3.0).toDouble();
  }

  /// Slightly buoyant overshoot curve for vertical bars rising from zero so
  /// they feel tactile and physical without clipping above the plot area.
  static double barRiseEase(
    double progress, {
    required int index,
    required int totalCount,
    double maxStaggerSpread = 0.34,
  }) {
    if (progress <= 0.0) {
      return 0.0;
    }
    if (progress >= 1.0) {
      return 1.0;
    }
    final int denom = math.max(1, totalCount - 1);
    final double frac = totalCount <= 1 ? 0.0 : (index / denom).clamp(0.0, 1.0);
    final double start = frac * maxStaggerSpread;
    final double span = math.max(0.28, 1.0 - maxStaggerSpread);
    final double localT = clamp01((progress - start) / span);
    if (localT <= 0.0) {
      return 0.0;
    }
    if (localT >= 1.0) {
      return 1.0;
    }
    // Gentle spring-damped easeOutBack (peaks ~1.035 then settles cleanly to 1).
    const double overshoot = 0.65;
    final double inv = localT - 1.0;
    return (1.0 + inv * inv * ((overshoot + 1.0) * inv + overshoot))
        .clamp(0.0, 1.04);
  }

  /// Interpolates a [Money] amount from zero to [target] at raw [progress].
  static Money rollMoney(Money target, double progress) {
    final double eased = rollEase(progress);
    if (eased <= 0.0) {
      return Money.zero;
    }
    if (eased >= 1.0) {
      return target;
    }
    return Money((target.minorUnits * eased).round());
  }

  /// Formats a rolling [Money] value while preserving decimal places whenever
  /// [target] has fractional cents so digits never jitter horizontally.
  static String formatRollingMoney(
    Money target,
    double progress, {
    bool forceDecimals = false,
  }) {
    final bool keepDecimals =
        forceDecimals || (target.minorUnits.abs() % 100 != 0);
    return rollMoney(target, progress)
        .formatWithSymbol(forceDecimals: keepDecimals);
  }

  /// Formats a rolling percentage (`0.0..1.0` ratio -> `'XX.X%'`).
  static String formatRollingPercent(
    double targetRatio,
    double progress, {
    bool includeSign = false,
  }) {
    final double value = targetRatio * 100.0 * rollEase(progress);
    final String sign = includeSign && value >= 0 ? '+' : '';
    return '$sign${value.toStringAsFixed(1)}%';
  }

  /// Formats a rolling raw percentage value (already in `0..100` scale).
  static String formatRollingRawPercent(
    double targetPercent,
    double progress, {
    bool includeSign = false,
  }) {
    final double value = targetPercent * rollEase(progress);
    final String sign = includeSign && targetPercent >= 0 ? '+' : '';
    return '$sign${value.toStringAsFixed(1)}%';
  }

  /// Interpolates an integer count from `0` to [target] at raw [progress].
  static int rollInt(int target, double progress) {
    final double eased = rollEase(progress);
    if (eased <= 0.0) {
      return 0;
    }
    if (eased >= 1.0) {
      return target;
    }
    return (target * eased).round();
  }
}

/// Viewport-aware reveal controller for a Statistics card.
///
/// Remains poised at `progress = 0.0` (bars at zero height/width, numbers at
/// zero) until BOTH:
/// 1. [isPageVisible] is `true` (so hidden tabs inside an `IndexedStack` never
///    burn their entrance animation offscreen), AND
/// 2. This widget has actually entered the visible scroll viewport identified
///    by [viewportKey].
///
/// By default (`replayOnRevisit == false`), once a card has revealed for the
/// current [resetToken] (e.g., active month ledger), leaving and returning to
/// the Statistics tab keeps the card settled at `1.0` so incremental value
/// transitions can animate only the changed data. Switching [resetToken]
/// resets the reveal cleanly for the new month.
class ViewportRevealCard extends StatefulWidget {
  /// Creates a [ViewportRevealCard].
  const ViewportRevealCard({
    required this.viewportKey,
    required this.scrollListenable,
    required this.isPageVisible,
    required this.resetToken,
    required this.builder,
    super.key,
    this.duration = StatsMotionSpec.defaultDuration,
    this.leadInFraction = 0.0,
    this.replayOnRevisit = false,
  });

  /// Key attached to the parent `ListView` viewport container.
  final GlobalKey viewportKey;

  /// Scroll position listenable (usually the parent `ScrollController`).
  final Listenable scrollListenable;

  /// Whether the enclosing Statistics tab is currently the active visible tab.
  final bool isPageVisible;

  /// Token that resets the reveal animation when changed (e.g. month ledgerId).
  final Object resetToken;

  /// Duration of the `0.0 -> 1.0` chart & number reveal animation.
  final Duration duration;

  /// Optional leading fraction (`0.0..0.35`) before effective progress starts
  /// advancing, allowing above-the-fold cards to cascade smoothly without
  /// spawning separate timers.
  final double leadInFraction;

  /// When `false` (default), already-revealed cards stay settled at `1.0` when
  /// leaving and revisiting the tab for the same [resetToken]. When `true`,
  /// hiding the page resets the reveal back to `0.0`.
  final bool replayOnRevisit;

  /// Builds the card UI for the current animation [progress] (`0.0..1.0`).
  final Widget Function(BuildContext context, double progress) builder;

  @override
  State<ViewportRevealCard> createState() => _ViewportRevealCardState();
}

class _ViewportRevealCardState extends State<ViewportRevealCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _hasRevealedOnce = false;
  bool _checkScheduled = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 0.0,
    );
    widget.scrollListenable.addListener(_onScrollChanged);
    _scheduleVisibilityCheck();
  }

  @override
  void didUpdateWidget(ViewportRevealCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollListenable != widget.scrollListenable) {
      oldWidget.scrollListenable.removeListener(_onScrollChanged);
      widget.scrollListenable.addListener(_onScrollChanged);
    }
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }

    final bool tokenChanged = oldWidget.resetToken != widget.resetToken;
    final bool becameVisible = !oldWidget.isPageVisible && widget.isPageVisible;
    final bool becameHidden = oldWidget.isPageVisible && !widget.isPageVisible;

    if (tokenChanged) {
      _hasRevealedOnce = false;
      _resetToZero();
      if (widget.isPageVisible) {
        _scheduleVisibilityCheck();
      }
    } else if (becameHidden) {
      if (widget.replayOnRevisit) {
        _hasRevealedOnce = false;
        _resetToZero();
      } else if (_hasRevealedOnce && _controller.value < 1.0) {
        _controller.stop();
        _controller.value = 1.0;
      }
    } else if (becameVisible) {
      if (!_hasRevealedOnce) {
        _scheduleVisibilityCheck();
      }
    }
  }

  @override
  void dispose() {
    widget.scrollListenable.removeListener(_onScrollChanged);
    _controller.dispose();
    super.dispose();
  }

  void _resetToZero() {
    _controller.stop();
    _controller.value = 0.0;
  }

  void _onScrollChanged() {
    if (!mounted || !widget.isPageVisible || _hasRevealedOnce) {
      return;
    }
    _checkVisibilityNow();
  }

  void _scheduleVisibilityCheck() {
    if (_checkScheduled) {
      return;
    }
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (mounted && widget.isPageVisible && !_hasRevealedOnce) {
        _checkVisibilityNow();
      }
    });
  }

  void _checkVisibilityNow() {
    if (!mounted || !widget.isPageVisible || _hasRevealedOnce) {
      return;
    }
    final RenderObject? cardObj = context.findRenderObject();
    final RenderObject? viewportObj =
        widget.viewportKey.currentContext?.findRenderObject();
    if (cardObj is! RenderBox ||
        !cardObj.hasSize ||
        !cardObj.attached ||
        viewportObj is! RenderBox ||
        !viewportObj.hasSize ||
        !viewportObj.attached) {
      return;
    }

    final Offset cardTopInViewport = cardObj.localToGlobal(
      Offset.zero,
      ancestor: viewportObj,
    );
    final double cardTop = cardTopInViewport.dy;
    final double cardHeight = cardObj.size.height;
    final double cardBottom = cardTop + cardHeight;
    final double viewportHeight = viewportObj.size.height;

    // Trigger smoothly as soon as a card enters the visible viewport (~12px)
    // so partially-scrolled cards never pause showing ¥0.
    final double entryInset = math.min(12.0, cardHeight * 0.06);
    final bool isInViewport =
        cardTop < viewportHeight - entryInset && cardBottom > 12.0;

    if (isInViewport) {
      _triggerAnimation();
    }
  }

  void _triggerAnimation() {
    if (_hasRevealedOnce) {
      return;
    }
    _hasRevealedOnce = true;

    final bool reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _controller.value = 1.0;
      return;
    }

    unawaited(_controller.forward(from: 0.0));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? _) {
        final double raw = _controller.value;
        final double lead = widget.leadInFraction.clamp(0.0, 0.35);
        final double p = lead <= 0.0
            ? raw
            : StatsMotionSpec.clamp01((raw - lead) / (1.0 - lead));
        // Subtle crisp luminance arrival while keeping card bounds steady.
        final double opacity = 0.76 + 0.24 * StatsMotionSpec.clamp01(p / 0.24);
        return Opacity(
          opacity: opacity,
          child: widget.builder(context, p),
        );
      },
    );
  }
}

/// Smoothly interpolates a single numeric metric from its previous value to
/// [value] over [duration] (`easeOutCubic`) whenever data changes after the
/// initial reveal, while leaving unchanged values completely stationary.
///
/// - When [snapImmediately] is `true` (e.g., before the enclosing card has
///   revealed for the first time), the baseline snaps directly to [value] so
///   the initial `0 -> 1` reveal plays cleanly without double-animating.
/// - When [isActive] is `false` (tab hidden inside `IndexedStack`), the last
///   visible value is held so returning to the tab plays the delta cleanly on
///   screen instead of finishing invisibly offscreen.
/// - Whenever [resetToken] changes (switching months), the value snaps cleanly.
class AnimatedMetricValue extends StatefulWidget {
  /// Creates an [AnimatedMetricValue].
  const AnimatedMetricValue({
    required this.value,
    required this.builder,
    super.key,
    this.isActive = true,
    this.snapImmediately = false,
    this.resetToken,
    this.duration = StatsMotionSpec.incrementalDuration,
    this.curve = StatsMotionSpec.incrementalCurve,
  });

  /// Latest target numeric value.
  final double value;

  /// Whether transitions should play immediately (`true` when page is visible).
  final bool isActive;

  /// When `true`, snaps immediately to [value] without playing an incremental
  /// transition (used while the enclosing card's reveal progress is still `0`).
  final bool snapImmediately;

  /// Optional reset token (e.g. month `ledgerId`) that snaps immediately.
  final Object? resetToken;

  /// Incremental transition duration (~380ms).
  final Duration duration;

  /// Incremental transition curve (`easeOutCubic`).
  final Curve curve;

  /// Renders the widget for the current interpolated [animatedValue].
  final Widget Function(BuildContext context, double animatedValue) builder;

  @override
  State<AnimatedMetricValue> createState() => _AnimatedMetricValueState();
}

class _AnimatedMetricValueState extends State<AnimatedMetricValue>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late double _fromValue;
  late double _toValue;

  double get _currentValue {
    if (_controller.value >= 1.0) {
      return _toValue;
    }
    final double t = widget.curve.transform(_controller.value);
    return _fromValue + (_toValue - _fromValue) * t;
  }

  @override
  void initState() {
    super.initState();
    _fromValue = widget.value;
    _toValue = widget.value;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(AnimatedMetricValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }

    final bool tokenChanged = oldWidget.resetToken != widget.resetToken;
    if (tokenChanged || widget.snapImmediately) {
      _controller.stop();
      _fromValue = widget.value;
      _toValue = widget.value;
      _controller.value = 1.0;
      return;
    }

    if (!widget.isActive) {
      if (_controller.isAnimating) {
        final double frozen = _currentValue;
        _controller.stop();
        _fromValue = frozen;
        _toValue = frozen;
        _controller.value = 1.0;
      }
      return;
    }

    if ((widget.value - _toValue).abs() > 1e-6) {
      final double start = _currentValue;
      _fromValue = start;
      _toValue = widget.value;
      final bool reduceMotion =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (reduceMotion) {
        _fromValue = _toValue;
        _controller.value = 1.0;
      } else {
        unawaited(_controller.forward(from: 0.0));
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? _) {
        return widget.builder(context, _currentValue);
      },
    );
  }
}

/// Smoothly interpolates a keyed map of numeric values (e.g., stacked bar
/// segment fractions, donut slice shares, daily bar amounts, or monthly trend
/// amounts) so ONLY entries whose values actually changed animate over
/// [duration] (`easeOutCubic`), while untouched entries remain completely still.
class IncrementalMapBuilder<K> extends StatefulWidget {
  /// Creates an [IncrementalMapBuilder].
  const IncrementalMapBuilder({
    required this.values,
    required this.builder,
    super.key,
    this.isActive = true,
    this.snapImmediately = false,
    this.resetToken,
    this.duration = StatsMotionSpec.incrementalDuration,
    this.curve = StatsMotionSpec.incrementalCurve,
  });

  /// Latest keyed numeric target values.
  final Map<K, double> values;

  /// Whether transitions should play immediately (`true` when page is visible).
  final bool isActive;

  /// When `true`, snaps immediately to [values] without playing a tween.
  final bool snapImmediately;

  /// Optional reset token (e.g. month `ledgerId`) that snaps immediately.
  final Object? resetToken;

  /// Incremental transition duration (~380ms).
  final Duration duration;

  /// Incremental transition curve (`easeOutCubic`).
  final Curve curve;

  /// Builds the chart/row UI using the interpolated values map.
  final Widget Function(BuildContext context, Map<K, double> animatedValues)
      builder;

  @override
  State<IncrementalMapBuilder<K>> createState() =>
      _IncrementalMapBuilderState<K>();
}

class _IncrementalMapBuilderState<K> extends State<IncrementalMapBuilder<K>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Map<K, double> _fromValues;
  late Map<K, double> _toValues;

  Map<K, double> _evaluateCurrent() {
    if (_controller.value >= 1.0) {
      return _toValues;
    }
    final double t = widget.curve.transform(_controller.value);
    final Map<K, double> result = <K, double>{};
    for (final MapEntry<K, double> entry in _toValues.entries) {
      final double start = _fromValues[entry.key] ?? 0.0;
      final double end = entry.value;
      result[entry.key] =
          (end - start).abs() <= 1e-6 ? end : start + (end - start) * t;
    }
    return result;
  }

  bool _mapsApproximatelyEqual(Map<K, double> a, Map<K, double> b) {
    if (a.length != b.length) {
      return false;
    }
    for (final MapEntry<K, double> entry in a.entries) {
      final double? other = b[entry.key];
      if (other == null || (other - entry.value).abs() > 1e-6) {
        return false;
      }
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _fromValues = Map<K, double>.of(widget.values);
    _toValues = Map<K, double>.of(widget.values);
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(IncrementalMapBuilder<K> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }

    final bool tokenChanged = oldWidget.resetToken != widget.resetToken;
    if (tokenChanged || widget.snapImmediately) {
      _controller.stop();
      _fromValues = Map<K, double>.of(widget.values);
      _toValues = Map<K, double>.of(widget.values);
      _controller.value = 1.0;
      return;
    }

    if (!widget.isActive) {
      if (_controller.isAnimating) {
        final Map<K, double> frozen = _evaluateCurrent();
        _controller.stop();
        _fromValues = Map<K, double>.of(frozen);
        _toValues = Map<K, double>.of(frozen);
        _controller.value = 1.0;
      }
      return;
    }

    if (!_mapsApproximatelyEqual(widget.values, _toValues)) {
      final Map<K, double> current = _evaluateCurrent();
      final Map<K, double> nextFrom = <K, double>{};
      for (final K key in widget.values.keys) {
        nextFrom[key] = current[key] ?? 0.0;
      }
      _fromValues = nextFrom;
      _toValues = Map<K, double>.of(widget.values);

      final bool reduceMotion =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (reduceMotion) {
        _fromValues = Map<K, double>.of(_toValues);
        _controller.value = 1.0;
      } else {
        unawaited(_controller.forward(from: 0.0));
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? _) {
        return widget.builder(context, _evaluateCurrent());
      },
    );
  }
}

/// Renders a [Money] value that plays a `0 -> target` roll on first reveal and
/// smoothly transitions from its previous value to the new value whenever it
/// changes later, staying stationary when unchanged.
class AnimatedMoneyText extends StatelessWidget {
  /// Creates an [AnimatedMoneyText].
  const AnimatedMoneyText({
    required this.value,
    required this.revealProgress,
    super.key,
    this.isActive = true,
    this.resetToken,
    this.forceDecimals = false,
    this.prefix = '',
    this.suffix = '',
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  /// Target monetary amount.
  final Money value;

  /// Enclosing card's reveal progress (`0.0..1.0`).
  final double revealProgress;

  /// Whether incremental updates should play immediately.
  final bool isActive;

  /// Optional month reset token.
  final Object? resetToken;

  /// Whether to always display two decimal places.
  final bool forceDecimals;

  /// Optional prefix prepended before the formatted amount.
  final String prefix;

  /// Optional suffix appended after the formatted amount.
  final String suffix;

  /// Text style applied to the rendered string.
  final TextStyle? style;

  /// Optional max lines constraint.
  final int? maxLines;

  /// Optional text overflow handling.
  final TextOverflow? overflow;

  /// Optional text alignment.
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final bool keepDecimals =
        forceDecimals || (value.minorUnits.abs() % 100 != 0);
    return AnimatedMetricValue(
      value: value.minorUnits.toDouble(),
      isActive: isActive,
      snapImmediately: revealProgress <= 0.0,
      resetToken: resetToken,
      builder: (BuildContext context, double animatedMinor) {
        final Money rolled = StatsMotionSpec.rollMoney(
          Money(animatedMinor.round()),
          revealProgress,
        );
        return Text(
          '$prefix${rolled.formatWithSymbol(forceDecimals: keepDecimals)}$suffix',
          maxLines: maxLines,
          overflow: overflow,
          textAlign: textAlign,
          style: style,
        );
      },
    );
  }
}
