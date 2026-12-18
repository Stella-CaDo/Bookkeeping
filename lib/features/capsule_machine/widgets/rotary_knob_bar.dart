import 'dart:async';
import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/machine_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Deterministic specular light-sweep arc geometry computed for a tapped
/// rotary knob's anodized perimeter ring.
class KnobLightSweepArc {
  /// Creates a [KnobLightSweepArc].
  const KnobLightSweepArc({
    required this.startAngleRad,
    required this.sweepAngleRad,
    required this.opacity,
  });

  /// Tail start angle along the perimeter ring in radians.
  final double startAngleRad;

  /// Positive clockwise arc span in radians.
  final double sweepAngleRad;

  /// Normalized opacity in `0.0..1.0` (`0.0` at rest and once completed).
  final double opacity;

  /// Whether the light-sweep arc has visible intensity this frame.
  bool get isVisible => opacity > 0.005 && sweepAngleRad > 0.005;
}

/// Evaluates the rotating specular light-sweep arc around a rotary knob's
/// colored perimeter ring for normalized animation [progress] (`0.0..1.0`).
///
/// Travel follows [Curves.easeOutCubic] over ~340ms, whipping clockwise (or
/// counter-clockwise when [reverse] is `true`, e.g. for Undo) around the
/// anodized ring while smoothly fading out.
KnobLightSweepArc computeKnobLightSweepArc(
  double progress, {
  double anchorAngleRad = -math.pi * 0.75,
  bool reverse = false,
}) {
  final double p = progress.clamp(0.0, 1.0);
  if (p <= 0.001 || p >= 0.999) {
    return KnobLightSweepArc(
      startAngleRad: anchorAngleRad,
      sweepAngleRad: 0.0,
      opacity: 0.0,
    );
  }

  final double eased = Curves.easeOutCubic.transform(p);
  final double fadeIn = (p / 0.14).clamp(0.0, 1.0);
  final double fadeOut = math.pow(1.0 - p, 1.25).toDouble().clamp(0.0, 1.0);
  final double opacity = (fadeIn * fadeOut).clamp(0.0, 1.0);

  // Whip ~243° around the bezel ring with a tapered comet arc length.
  final double travelRad = (reverse ? -1.0 : 1.0) * eased * (math.pi * 1.35);
  final double sweepRad =
      0.34 + math.sin(eased * math.pi) * 0.72 + (1.0 - eased) * 0.16;
  final double startRad = reverse
      ? anchorAngleRad + travelRad - sweepRad * 0.35
      : anchorAngleRad + travelRad - sweepRad * 0.65;

  return KnobLightSweepArc(
    startAngleRad: startRad,
    sweepAngleRad: sweepRad,
    opacity: opacity,
  );
}

/// Display data for a single column inside [RotaryKnobBar].
class RotaryKnobItem {
  /// Creates a [RotaryKnobItem].
  const RotaryKnobItem({
    required this.category,
    required this.remaining,
    this.isOverspent,
    this.quickStep,
  });

  /// Budget category controlled by this knob column.
  final BudgetCategory category;

  /// Current displayed remaining balance (may include pending tray deductions).
  final Money remaining;

  /// Explicit overspent override; defaults to `remaining.isNegative`.
  final bool? isOverspent;

  /// Optional quick-dispense increment displayed beneath the category name
  /// (`¥xx/次`) and announced in semantic accessibility hints.
  final Money? quickStep;

  /// Resolved overspend flag.
  bool get resolvedOverspent => isOverspent ?? remaining.isNegative;
}

/// Matte hardware control deck containing the row of tactile rotary gachapon
/// knobs with inlaid anodized category color rings, 6-detent directional index
/// ticks, machined grip grooves, category names, per-tap quick amounts, and
/// recessed tabular counters.
///
/// Each knob depresses smoothly over `65ms` on touch, rotates clockwise by
/// `60°` with a crisp detent spring (~130–160ms settle) on tap, supports
/// counter-clockwise reverse rotation tokens for Undo, and triggers
/// [HapticFeedback.lightImpact] + [onDispense] on tap and
/// [HapticFeedback.mediumImpact] + [onCategoryLongPress] on long-press.
class RotaryKnobBar extends StatelessWidget {
  /// Creates a [RotaryKnobBar].
  const RotaryKnobBar({
    required this.manifest,
    required this.items,
    required this.onDispense,
    super.key,
    this.onCategoryTap,
    this.onCategoryLongPress,
    this.horizontalPadding = 6.0,
    this.highlightedCategoryId,
    this.compact = false,
    this.reverseTurnTokenByCategoryId = const <String, int>{},
  });

  /// Active theme manifest governing palette and layout dimensions.
  final ThemeManifest manifest;

  /// Ordered list of category columns matching the acrylic tubes above.
  final List<RotaryKnobItem> items;

  /// Called with `categoryId` when the user turns/taps a rotary knob.
  final ValueChanged<String> onDispense;

  /// Optional callback when tapping the category label / numeric readout box.
  ///
  /// When `null`, tapping the label/readout also triggers [onDispense].
  final ValueChanged<String>? onCategoryTap;

  /// Optional callback when long-pressing a knob or category slot.
  final ValueChanged<String>? onCategoryLongPress;

  /// Outer horizontal inset matching the acrylic rack side end-caps.
  final double horizontalPadding;

  /// Optional category identifier currently receiving focus or recent input.
  final String? highlightedCategoryId;

  /// Tightens vertical spacing slightly for compact screens such as 375×667.
  final bool compact;

  /// Monotonically increasing per-category undo tokens. Incrementing the token
  /// for a category triggers a `-60°` counter-clockwise spring rewind on its
  /// rotary knob with a reverse specular light-sweep arc.
  final Map<String, int> reverseTurnTokenByCategoryId;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final double gap = manifest.layout.tubeGap;

    return Container(
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(6),
          bottom: Radius.circular(18),
        ),
        gradient: manifest.isSpecial
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const <double>[0.0, 0.16, 0.78, 1.0],
                colors: isDark
                    ? const <Color>[
                        Color(0xFF262227),
                        Color(0xFF1E1B20),
                        Color(0xFF19161B),
                        Color(0xFF141216),
                      ]
                    : const <Color>[
                        Color(0xFFFFFCF7),
                        Color(0xFFF8EFE3),
                        Color(0xFFF1E4D4),
                        Color(0xFFE6D5C0),
                      ],
              ),
        border: Border.all(
          color: isDark
              ? const Color(0xFFF3E2D2).withValues(alpha: 0.12)
              : Colors.white.withValues(alpha: 0.90),
          width: 0.9,
        ),
        boxShadow: manifest.isSpecial
            ? [
                BoxShadow(
                  color: manifest.isCrystal
                      ? const Color(0x446966da)
                      : const Color(0x66141623),
                  blurRadius: 9,
                  offset: const Offset(0, 5),
                ),
              ]
            : isDark
                ? <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.60),
                      blurRadius: 22,
                      offset: const Offset(0, 11),
                      spreadRadius: -2,
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.42),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : <BoxShadow>[
                    BoxShadow(
                      color: const Color(0xFF7B573A).withValues(alpha: 0.20),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
                      spreadRadius: -3,
                    ),
                    BoxShadow(
                      color: const Color(0xFF5D4028).withValues(alpha: 0.10),
                      blurRadius: 6,
                      offset: const Offset(0, 2.5),
                    ),
                  ],
      ),
      child: Stack(
        children: <Widget>[
          if (manifest.isSpecial)
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: MachinePlate(manifest.isCrystal, dark: isDark),
                ),
              ),
            )
          else
            // Subtle top shelf edge where the transparent acrylic rack rests.
            Positioned(
              top: 0,
              left: 1,
              right: 1,
              height: 2.5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: isDark
                        ? <Color>[
                            const Color(0xFFDCEBFF).withValues(alpha: 0.15),
                            Colors.transparent,
                          ]
                        : <Color>[
                            const Color(0xFFFFFDF9).withValues(alpha: 0.92),
                            Colors.transparent,
                          ],
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              compact ? 6.0 : 9.0,
              horizontalPadding,
              compact ? 6.5 : 10.0,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: List<Widget>.generate(items.length, (int index) {
                final RotaryKnobItem item = items[index];
                final double leftPad = index == 0 ? 0.0 : gap / 2.0;
                final double rightPad =
                    index == items.length - 1 ? 0.0 : gap / 2.0;

                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: leftPad, right: rightPad),
                    child: _RotaryKnobSlot(
                      key: ValueKey<String>('knob_slot_${item.category.id}'),
                      manifest: manifest,
                      palette: palette,
                      item: item,
                      isHighlighted: highlightedCategoryId == item.category.id,
                      compact: compact,
                      reverseTurnToken:
                          reverseTurnTokenByCategoryId[item.category.id] ?? 0,
                      onDispense: () => onDispense(item.category.id),
                      onLabelTap: onCategoryTap != null
                          ? () => onCategoryTap!(item.category.id)
                          : null,
                      onLongPress: onCategoryLongPress != null
                          ? () {
                              unawaited(HapticFeedback.mediumImpact());
                              onCategoryLongPress!(item.category.id);
                            }
                          : null,
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}

class _RotaryKnobSlot extends StatefulWidget {
  const _RotaryKnobSlot({
    required this.manifest,
    required this.palette,
    required this.item,
    required this.isHighlighted,
    required this.compact,
    required this.onDispense,
    this.reverseTurnToken = 0,
    this.onLabelTap,
    this.onLongPress,
    super.key,
  });

  final ThemeManifest manifest;
  final ThemePalette palette;
  final RotaryKnobItem item;
  final bool isHighlighted;
  final bool compact;
  final int reverseTurnToken;
  final VoidCallback onDispense;
  final VoidCallback? onLabelTap;
  final VoidCallback? onLongPress;

  @override
  State<_RotaryKnobSlot> createState() => _RotaryKnobSlotState();
}

class _RotaryKnobSlotState extends State<_RotaryKnobSlot>
    with TickerProviderStateMixin {
  static const double _stepAngleRad = math.pi / 3.0; // 60° per detent click.
  static const Duration _pressDuration = Duration(milliseconds: 65);
  static const Duration _lightSweepDuration = Duration(milliseconds: 340);

  // Tuned for a snappy ~130–160ms mechanical detent settle across 60°
  // (omega_0 ≈ 30.3 rad/s, zeta ≈ 0.76 — crisp ~2.5% detent click settle)
  // while remaining 100% interruptible on rapid repeated taps.
  static const SpringDescription _detentSpring = SpringDescription(
    mass: 1.0,
    stiffness: 920.0,
    damping: 46.0,
  );

  late final AnimationController _angleController;
  late final AnimationController _pressController;
  late final AnimationController _sweepController;
  late final Listenable _knobAnimation;
  double _targetAngleRad = 0.0;
  double _sweepAnchorAngleRad = -math.pi * 0.5;
  bool _sweepReversed = false;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _angleController = AnimationController.unbounded(
      vsync: this,
    );
    _pressController = AnimationController(
      vsync: this,
      duration: _pressDuration,
      reverseDuration: const Duration(milliseconds: 70),
    );
    _sweepController = AnimationController(
      vsync: this,
      duration: _lightSweepDuration,
    );
    _knobAnimation = Listenable.merge(<Listenable>[
      _angleController,
      _pressController,
      _sweepController,
    ]);
  }

  @override
  void didUpdateWidget(_RotaryKnobSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reverseTurnToken > oldWidget.reverseTurnToken) {
      final int delta = widget.reverseTurnToken - oldWidget.reverseTurnToken;
      _triggerReverseTurn(steps: delta);
    }
  }

  @override
  void dispose() {
    _sweepController.dispose();
    _pressController.dispose();
    _angleController.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (_isPressed == pressed) {
      return;
    }
    _isPressed = pressed;
    if (pressed) {
      unawaited(
        _pressController.animateTo(1.0, curve: Curves.easeOutCubic),
      );
    } else {
      unawaited(
        _pressController.animateBack(0.0, curve: Curves.easeOutCubic),
      );
    }
  }

  void _triggerTurn() {
    final double currentAngle = _angleController.value;
    final double currentVelocity = _angleController.velocity;
    _targetAngleRad += _stepAngleRad;

    final SpringSimulation simulation = SpringSimulation(
      _detentSpring,
      currentAngle,
      _targetAngleRad,
      currentVelocity.clamp(-14.0, 14.0),
    );
    unawaited(_angleController.animateWith(simulation));

    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!disableAnimations) {
      _sweepReversed = false;
      _sweepAnchorAngleRad = currentAngle - math.pi * 0.5;
      unawaited(_sweepController.forward(from: 0.0));
    }

    unawaited(HapticFeedback.lightImpact());
    widget.onDispense();
  }

  void _triggerReverseTurn({int steps = 1}) {
    final double currentAngle = _angleController.value;
    final double currentVelocity = _angleController.velocity;
    _targetAngleRad -= _stepAngleRad * steps;

    final SpringSimulation simulation = SpringSimulation(
      _detentSpring,
      currentAngle,
      _targetAngleRad,
      currentVelocity.clamp(-14.0, 14.0),
    );
    unawaited(_angleController.animateWith(simulation));

    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!disableAnimations) {
      _sweepReversed = true;
      _sweepAnchorAngleRad = currentAngle - math.pi * 0.5;
      unawaited(_sweepController.forward(from: 0.0));
    }
  }

  void _handleLongPress() {
    _setPressed(false);
    widget.onLongPress?.call();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = widget.manifest.isDark;
    final ThemePalette palette = widget.palette;
    final RotaryKnobItem item = widget.item;
    final bool isOverspent = item.resolvedOverspent;
    final Color accentColor = palette.capsuleColorFor(item.category.colorKey);
    final bool compact = widget.compact;

    final String formattedRemaining = item.remaining.format(
      withThousandsSeparator: false,
    );
    final String? formattedQuickStep = item.quickStep != null
        ? '¥${item.quickStep!.format(withThousandsSeparator: false)}/次'
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // 1. Tactile rotary dial with inlaid category color ring, 6-detent
        //    bezel ticks, fixed world-lit dome, and rotating machined grip.
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            const double bezelAllowance = 10.0;
            final double targetSocket = (compact
                    ? widget.manifest.layout.knobDiameter - 3.5
                    : widget.manifest.layout.knobDiameter) +
                bezelAllowance -
                2.0;
            final double maxSocket = constraints.maxWidth.isFinite
                ? math.min(constraints.maxWidth, targetSocket)
                : targetSocket;
            final double socketDiameter =
                maxSocket.clamp(compact ? 36.0 : 38.0, compact ? 46.0 : 50.0);
            final double dialDiameter =
                (socketDiameter - bezelAllowance).clamp(26.0, 40.0);

            return Semantics(
              button: true,
              label: formattedQuickStep != null
                  ? '${item.category.name}旋钮，$formattedQuickStep，余额 $formattedRemaining'
                  : '${item.category.name}旋钮，余额 $formattedRemaining',
              child: GestureDetector(
                key: ValueKey<String>('rotary_knob_${item.category.id}'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => _setPressed(true),
                onTapUp: (_) => _setPressed(false),
                onTapCancel: () => _setPressed(false),
                onTap: _triggerTurn,
                onLongPress:
                    widget.onLongPress != null ? _handleLongPress : null,
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: compact ? 0.0 : 1.0),
                  child: SizedBox(
                    width: socketDiameter,
                    height: socketDiameter,
                    child: AnimatedBuilder(
                      animation: _knobAnimation,
                      builder: (BuildContext context, Widget? _) {
                        final double currentAngle = _angleController.value;
                        final double pressT = _pressController.value;
                        final double sweepProgress = _sweepController.value;
                        final bool pressedVisual = _isPressed || pressT > 0.35;
                        final double scale = 1.0 - 0.065 * pressT;
                        final double sinkY = 1.5 * pressT;

                        return Transform.translate(
                          offset: Offset(0.0, sinkY),
                          child: Transform.scale(
                            scale: scale,
                            child: Stack(
                              alignment: Alignment.center,
                              children: <Widget>[
                                if (palette.isSpecial) ...<Widget>[
                                  CustomPaint(
                                    size: Size.square(socketDiameter),
                                    painter: PrecisionDial(
                                      palette.isCrystal,
                                      currentAngle,
                                      widget.isHighlighted || pressedVisual,
                                      dark: isDark,
                                    ),
                                  ),
                                  CustomPaint(
                                    size: Size.square(socketDiameter),
                                    painter: _SpecialDialSweepOverlayPainter(
                                      isCrystal: palette.isCrystal,
                                      isDark: isDark,
                                      isHighlighted: widget.isHighlighted,
                                      isPressed: pressedVisual,
                                      accentColor: accentColor,
                                      sweepProgress: sweepProgress,
                                      sweepAnchorAngleRad: _sweepAnchorAngleRad,
                                      sweepReversed: _sweepReversed,
                                    ),
                                  ),
                                ] else ...[
                                  CustomPaint(
                                    size: Size(socketDiameter, socketDiameter),
                                    painter: _KnobSocketShadowPainter(
                                      isDark: isDark,
                                      isHighlighted: widget.isHighlighted,
                                      isPressed: pressedVisual,
                                      accentColor: accentColor,
                                      angle: currentAngle,
                                      sweepProgress: sweepProgress,
                                      sweepAnchorAngleRad: _sweepAnchorAngleRad,
                                      sweepReversed: _sweepReversed,
                                    ),
                                  ),
                                  CustomPaint(
                                    size: Size(dialDiameter, dialDiameter),
                                    painter: _KnobDialPainter(
                                      isDark: isDark,
                                      isHighlighted: widget.isHighlighted,
                                      isPressed: pressedVisual,
                                      accentColor: accentColor,
                                      angle: currentAngle,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        SizedBox(height: compact ? 2.5 : 4.0),
        // 2. Category name → 3. Per-tap quick step (¥xx/次) → 4. Remaining box.
        GestureDetector(
          key: ValueKey<String>('rotary_label_${item.category.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onLabelTap ?? _triggerTurn,
          onLongPress: widget.onLongPress,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                item.category.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 10.8 : 11.4,
                  fontWeight: FontWeight.w600,
                  height: 1.08,
                  color: palette.textPrimary,
                ),
              ),
              if (formattedQuickStep != null) ...<Widget>[
                SizedBox(height: compact ? 1.5 : 2.0),
                SizedBox(
                  height: compact ? 10.5 : 11.5,
                  width: double.infinity,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formattedQuickStep,
                      key: ValueKey<String>('rotary_step_${item.category.id}'),
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: compact ? 8.6 : 9.1,
                        fontWeight: FontWeight.w500,
                        height: 1.05,
                        letterSpacing: -0.1,
                        color: palette.textSecondary.withValues(
                          alpha: isDark ? 0.62 : 0.68,
                        ),
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              SizedBox(height: compact ? 2.5 : 3.5),
              _RecessedCounterWell(
                key: ValueKey<String>('rotary_counter_${item.category.id}'),
                text: formattedRemaining,
                isOverspent: isOverspent,
                isDark: isDark,
                palette: palette,
                compact: compact,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Paints the static socket bevel, inlaid anodized category color ring,
/// etched 6-detent directional index tick marks (with accentuated 12 o'clock
/// home tick), and anchored top-left studio cast shadow beneath the knob.
class _KnobSocketShadowPainter extends CustomPainter {
  const _KnobSocketShadowPainter({
    required this.isDark,
    required this.isHighlighted,
    required this.isPressed,
    required this.accentColor,
    required this.angle,
    this.sweepProgress = 0.0,
    this.sweepAnchorAngleRad = -math.pi * 0.5,
    this.sweepReversed = false,
  });

  final bool isDark;
  final bool isHighlighted;
  final bool isPressed;
  final Color accentColor;
  final double angle;
  final double sweepProgress;
  final double sweepAnchorAngleRad;
  final bool sweepReversed;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2.0, size.height / 2.0);
    final double maxR = math.min(size.width, size.height) / 2.0;
    final double socketRadius = maxR - 2.0;
    final double dialRadius = maxR - 4.2;

    // 1. Soft concave milled circular pocket in the warm ceramic / obsidian deck.
    final Paint socketRecess = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? <Color>[
                Colors.black.withValues(alpha: 0.82),
                const Color(0xFF2B262C).withValues(alpha: 0.52),
                const Color(0xFF443C43).withValues(alpha: 0.35),
              ]
            : <Color>[
                const Color(0xFFCBB6A0).withValues(alpha: 0.68),
                const Color(0xFFEADCC9).withValues(alpha: 0.50),
                Colors.white.withValues(alpha: 0.96),
              ],
      ).createShader(Rect.fromCircle(center: center, radius: socketRadius));
    canvas.drawCircle(center, socketRadius, socketRecess);

    // 2. Crisp recessed collar rim (warm ceramic / subtle highlight when active).
    final bool boostAccent = isHighlighted || isPressed;
    final double ringRadius = dialRadius + 1.1;

    if (boostAccent) {
      final Paint glowRing = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..color = accentColor.withValues(alpha: isDark ? 0.42 : 0.32)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0);
      canvas.drawCircle(center, ringRadius, glowRing);
    }

    final Paint collarRing = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = boostAccent ? 1.8 : 1.05
      ..color = boostAccent
          ? accentColor.withValues(alpha: isDark ? 0.85 : 0.72)
          : (isDark
              ? const Color(0xFF473F46).withValues(alpha: 0.65)
              : const Color(0xFFC8B39C).withValues(alpha: 0.62));
    canvas.drawCircle(center, ringRadius, collarRing);

    // 3. Rotating specular light-sweep arc triggered when tapping or undoing
    //    the knob (~340ms easeOutCubic comet gliding around the rim).
    final KnobLightSweepArc sweepArc = computeKnobLightSweepArc(
      sweepProgress,
      anchorAngleRad: sweepAnchorAngleRad,
      reverse: sweepReversed,
    );
    if (sweepArc.isVisible) {
      final Rect ringRect = Rect.fromCircle(center: center, radius: ringRadius);
      final Color hotAccent = Color.lerp(
        accentColor,
        Colors.white,
        isDark ? 0.58 : 0.66,
      )!;

      final Paint sweepGlow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..color = hotAccent.withValues(
          alpha: (isDark ? 0.56 : 0.44) * sweepArc.opacity,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.8);
      canvas.drawArc(
        ringRect,
        sweepArc.startAngleRad,
        sweepArc.sweepAngleRad,
        false,
        sweepGlow,
      );

      final List<double> coreStops = sweepReversed
          ? const <double>[0.0, 0.12, 0.45, 1.0]
          : const <double>[0.0, 0.55, 0.88, 1.0];
      final List<Color> coreColors = sweepReversed
          ? <Color>[
              Colors.white.withValues(alpha: 0.96 * sweepArc.opacity),
              hotAccent.withValues(alpha: 0.90 * sweepArc.opacity),
              accentColor.withValues(alpha: 0.48 * sweepArc.opacity),
              Colors.transparent,
            ]
          : <Color>[
              Colors.transparent,
              accentColor.withValues(alpha: 0.48 * sweepArc.opacity),
              hotAccent.withValues(alpha: 0.90 * sweepArc.opacity),
              Colors.white.withValues(alpha: 0.96 * sweepArc.opacity),
            ];

      final Paint sweepCore = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          endAngle: sweepArc.sweepAngleRad,
          stops: coreStops,
          colors: coreColors,
          transform: GradientRotation(sweepArc.startAngleRad),
        ).createShader(ringRect);
      canvas.drawArc(
        ringRect,
        sweepArc.startAngleRad,
        sweepArc.sweepAngleRad,
        false,
        sweepCore,
      );
    }

    // 4. Inner soft shadow trough directly surrounding the knob skirt.
    final Paint collarTrough = Paint()
      ..color = isDark
          ? Colors.black.withValues(alpha: 0.80)
          : const Color(0xFF9C8166).withValues(alpha: 0.24);
    canvas.drawCircle(center, dialRadius + 0.35, collarTrough);

    // 5. Anchored warm bottom-right studio cast shadow under the protruding knob.
    final Offset shadowShift =
        isPressed ? const Offset(0.8, 1.6) : const Offset(1.8, 3.6);
    final Paint dropShadow = Paint()
      ..color = (isDark ? Colors.black : const Color(0xFF6B4D33))
          .withValues(alpha: isDark ? 0.72 : 0.28)
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        isPressed ? 2.2 : 4.2,
      );
    canvas.drawCircle(center + shadowShift, dialRadius - 0.3, dropShadow);
  }

  @override
  bool shouldRepaint(_KnobSocketShadowPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.isHighlighted != isHighlighted ||
        oldDelegate.isPressed != isPressed ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.sweepReversed != sweepReversed ||
        (oldDelegate.angle - angle).abs() > 0.0005 ||
        (oldDelegate.sweepProgress - sweepProgress).abs() > 0.0005 ||
        (oldDelegate.sweepAnchorAngleRad - sweepAnchorAngleRad).abs() > 0.0005;
  }
}

/// Paints the circular knob dial with world-anchored dome lighting, concave
/// finger-recess mechanical grooves, micro-knurled rotating grip bar, and
/// category-tinted machined indicator dot aligned with the bezel ticks.
class _KnobDialPainter extends CustomPainter {
  const _KnobDialPainter({
    required this.isDark,
    required this.isHighlighted,
    required this.isPressed,
    required this.accentColor,
    required this.angle,
  });

  final bool isDark;
  final bool isHighlighted;
  final bool isPressed;
  final Color accentColor;
  final double angle;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2.0, size.height / 2.0);
    final double radius = math.min(size.width, size.height) / 2.0;
    final Rect circleRect = Rect.fromCircle(center: center, radius: radius);

    // 1. Pure sculpted warm-ivory ceramic (light) / matte obsidian (dark) dome.
    final Paint dialBasePaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.28, -0.32),
        radius: 1.08,
        colors: isDark
            ? const <Color>[
                Color(0xFF3E383F),
                Color(0xFF2A262B),
                Color(0xFF19161B),
              ]
            : const <Color>[
                Color(0xFFFFFEFB),
                Color(0xFFF6ECDE),
                Color(0xFFE0CEB9),
              ],
      ).createShader(circleRect);
    canvas.drawCircle(center, radius, dialBasePaint);

    // 2. Soft chamfered ceramic outer rim catch-light.
    final Paint outerRimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? <Color>[
                const Color(0xFFF3E2D2).withValues(alpha: 0.26),
                Colors.transparent,
                Colors.black.withValues(alpha: 0.50),
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.98),
                Colors.white.withValues(alpha: 0.36),
                const Color(0xFFB59D84).withValues(alpha: 0.58),
              ],
      ).createShader(circleRect);
    canvas.drawCircle(center, radius - 0.55, outerRimPaint);

    // 3. Subtle concave sculpted face dish inside the knob collar.
    final double dishRadius = radius * 0.85;
    final Rect dishRect = Rect.fromCircle(center: center, radius: dishRadius);
    final Paint dishFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const <Color>[
                Color(0xFF1B181D),
                Color(0xFF28242A),
                Color(0xFF342F36),
              ]
            : const <Color>[
                Color(0xFFEBDCC9),
                Color(0xFFF5EBDC),
                Color(0xFFFFFCF7),
              ],
      ).createShader(dishRect);
    canvas.drawCircle(center, dishRadius, dishFill);

    final Paint dishGroove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? <Color>[
                Colors.black.withValues(alpha: 0.58),
                const Color(0xFFF3E2D2).withValues(alpha: 0.14),
              ]
            : <Color>[
                const Color(0xFFC3AE96).withValues(alpha: 0.58),
                Colors.white.withValues(alpha: 0.92),
              ],
      ).createShader(dishRect);
    canvas.drawCircle(center, dishRadius, dishGroove);

    // 4. Signature clean warm-ivory diagonal grip ridge (resting at +45°
    //    matching Image 1's iconic tactile gachapon twist-knob).
    const double restDiagonalAngle = math.pi / 4.0;
    final double effectiveAngle = angle + restDiagonalAngle;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(effectiveAngle);

    final double barLength = radius * 1.62;
    final double barThickness = (radius * 0.44).clamp(6.8, 9.2);
    final RRect gripRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset.zero,
        width: barThickness,
        height: barLength,
      ),
      Radius.circular(barThickness / 2.0),
    );

    // 4A. World-oriented soft studio cast shadow thrown by the raised ridge.
    final double cosNeg = math.cos(-effectiveAngle);
    final double sinNeg = math.sin(-effectiveAngle);
    final Offset localShadowOffset = Offset(
      1.35 * cosNeg - 1.85 * sinNeg,
      1.35 * sinNeg + 1.85 * cosNeg,
    );
    final Paint gripShadow = Paint()
      ..color = (isDark ? Colors.black : const Color(0xFF7B5B3E))
          .withValues(alpha: isDark ? 0.64 : 0.25)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.3);
    canvas.drawRRect(gripRect.shift(localShadowOffset), gripShadow);

    // 4B. Sculpted raised warm-cream / satin-obsidian grip ridge.
    final Paint gripFill = Paint()
      ..shader = LinearGradient(
        colors: isDark
            ? const <Color>[
                Color(0xFF4C454D),
                Color(0xFF332E35),
                Color(0xFF211E23),
              ]
            : const <Color>[
                Color(0xFFFFFFFF),
                Color(0xFFF9F1E6),
                Color(0xFFE4D3BE),
              ],
      ).createShader(gripRect.outerRect);
    canvas.drawRRect(gripRect, gripFill);

    // 4C. Crisp glossy edge chamfer along the raised ridge.
    final Paint gripBorder = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..shader = LinearGradient(
        colors: isDark
            ? <Color>[
                const Color(0xFFF3E2D2).withValues(alpha: 0.28),
                Colors.black.withValues(alpha: 0.40),
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.98),
                const Color(0xFFCBB69E).withValues(alpha: 0.62),
              ],
      ).createShader(gripRect.outerRect);
    canvas.drawRRect(gripRect.deflate(0.35), gripBorder);

    // 4D. Subtle tactile glow dot ONLY when actively pressed/highlighted
    //     (keeps resting knobs 100% pure cream ceramic like Image 1).
    if (isHighlighted || isPressed) {
      final Offset indicatorCenter = Offset(0.0, -barLength * 0.30);
      final double dotRadius = (barThickness * 0.22).clamp(1.4, 1.9);
      final Paint dotFill = Paint()
        ..color = accentColor.withValues(alpha: 0.90);
      canvas.drawCircle(indicatorCenter, dotRadius, dotFill);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_KnobDialPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.isHighlighted != isHighlighted ||
        oldDelegate.isPressed != isPressed ||
        oldDelegate.accentColor != accentColor ||
        (oldDelegate.angle - angle).abs() > 0.0005;
  }
}

/// Per-category luminous color sweep overlay painted around [PrecisionDial]
/// when turning, undoing, or pressing a rotary knob so Silver & Crystal share
/// the exact same tactile visual feedback as the default theme.
class _SpecialDialSweepOverlayPainter extends CustomPainter {
  const _SpecialDialSweepOverlayPainter({
    required this.isCrystal,
    required this.isDark,
    required this.isHighlighted,
    required this.isPressed,
    required this.accentColor,
    required this.sweepProgress,
    required this.sweepAnchorAngleRad,
    required this.sweepReversed,
  });

  final bool isCrystal;
  final bool isDark;
  final bool isHighlighted;
  final bool isPressed;
  final Color accentColor;
  final double sweepProgress;
  final double sweepAnchorAngleRad;
  final bool sweepReversed;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width * 0.5, size.height * 0.5);
    final double dialRadius = size.width * 0.5 * (isCrystal ? 0.88 : 0.78);
    final double ringRadius = dialRadius + 1.0;

    if (isHighlighted || isPressed) {
      final Paint glowRing = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..color = accentColor.withValues(alpha: isDark ? 0.50 : 0.36)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.8);
      canvas.drawCircle(center, ringRadius, glowRing);

      final Paint crispRing = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = accentColor.withValues(alpha: isDark ? 0.88 : 0.75);
      canvas.drawCircle(center, ringRadius, crispRing);
    }

    final KnobLightSweepArc sweepArc = computeKnobLightSweepArc(
      sweepProgress,
      anchorAngleRad: sweepAnchorAngleRad,
      reverse: sweepReversed,
    );
    if (!sweepArc.isVisible) {
      return;
    }

    final Rect ringRect = Rect.fromCircle(center: center, radius: ringRadius);
    final Color hotAccent = Color.lerp(
      accentColor,
      Colors.white,
      isDark ? 0.52 : 0.62,
    )!;

    final Paint sweepGlow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..color = hotAccent.withValues(
        alpha: (isDark ? 0.62 : 0.48) * sweepArc.opacity,
      )
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.8);
    canvas.drawArc(
      ringRect,
      sweepArc.startAngleRad,
      sweepArc.sweepAngleRad,
      false,
      sweepGlow,
    );

    final List<double> coreStops = sweepReversed
        ? const <double>[0.0, 0.12, 0.45, 1.0]
        : const <double>[0.0, 0.55, 0.88, 1.0];
    final List<Color> coreColors = sweepReversed
        ? <Color>[
            Colors.white.withValues(alpha: 0.96 * sweepArc.opacity),
            hotAccent.withValues(alpha: 0.92 * sweepArc.opacity),
            accentColor.withValues(alpha: 0.52 * sweepArc.opacity),
            Colors.transparent,
          ]
        : <Color>[
            Colors.transparent,
            accentColor.withValues(alpha: 0.52 * sweepArc.opacity),
            hotAccent.withValues(alpha: 0.92 * sweepArc.opacity),
            Colors.white.withValues(alpha: 0.96 * sweepArc.opacity),
          ];

    final Paint sweepCore = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        endAngle: sweepArc.sweepAngleRad,
        stops: coreStops,
        colors: coreColors,
        transform: GradientRotation(sweepArc.startAngleRad),
      ).createShader(ringRect);
    canvas.drawArc(
      ringRect,
      sweepArc.startAngleRad,
      sweepArc.sweepAngleRad,
      false,
      sweepCore,
    );
  }

  @override
  bool shouldRepaint(_SpecialDialSweepOverlayPainter oldDelegate) {
    return oldDelegate.isCrystal != isCrystal ||
        oldDelegate.isDark != isDark ||
        oldDelegate.isHighlighted != isHighlighted ||
        oldDelegate.isPressed != isPressed ||
        oldDelegate.accentColor != accentColor ||
        (oldDelegate.sweepProgress - sweepProgress).abs() > 0.0005 ||
        (oldDelegate.sweepAnchorAngleRad - sweepAnchorAngleRad).abs() >
            0.0005 ||
        oldDelegate.sweepReversed != sweepReversed;
  }
}

/// Recessed tabular numeric readout box beneath each category label.
class _RecessedCounterWell extends StatelessWidget {
  const _RecessedCounterWell({
    required this.text,
    required this.isOverspent,
    required this.isDark,
    required this.palette,
    required this.compact,
    super.key,
  });

  final String text;
  final bool isOverspent;
  final bool isDark;
  final ThemePalette palette;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color bgColor;
    if (isOverspent) {
      bgColor = isDark ? const Color(0xFF3E1C1D) : const Color(0xFFFADBD6);
    } else {
      bgColor = isDark ? const Color(0xFF131115) : const Color(0xFFEBDFCE);
    }

    final Color topShadowColor = isOverspent
        ? palette.overspendRed.withValues(alpha: isDark ? 0.34 : 0.22)
        : (isDark ? Colors.black : const Color(0xFF7B573A))
            .withValues(alpha: isDark ? 0.65 : 0.16);

    final Color borderColor = isOverspent
        ? palette.overspendRed.withValues(alpha: isDark ? 0.44 : 0.28)
        : (isDark
            ? Colors.black.withValues(alpha: 0.72)
            : const Color(0xFFD2BEAA).withValues(alpha: 0.78));

    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Stack(
        children: <Widget>[
          Container(
            width: double.infinity,
            height: compact ? 19 : 21,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: palette.isSpecial
                  ? (isOverspent
                      ? palette.overspendBg
                      : (isDark
                          ? palette.housingPrimary
                          : palette.surfaceElevated))
                  : bgColor,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: palette.isSpecial
                    ? (isOverspent
                        ? palette.overspendRed.withValues(alpha: 0.55)
                        : (isDark
                            ? palette.housingMetallic.withValues(alpha: 0.72)
                            : Colors.white))
                    : borderColor,
                width: 0.8,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                text,
                maxLines: 1,
                style: TextStyle(
                  fontSize: compact ? 11.0 : 11.5,
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                  letterSpacing: -0.2,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                  color:
                      isOverspent ? palette.overspendRed : palette.textPrimary,
                ),
              ),
            ),
          ),
          // Recessed inner top bevel shadow.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 4.5,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      palette.isSpecial
                          ? (isDark
                              ? Colors.black.withValues(alpha: 0.55)
                              : const Color(0x77323655))
                          : topShadowColor,
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
