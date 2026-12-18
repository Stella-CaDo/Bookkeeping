import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Tracks how many modal bottom sheets are currently presented above a
/// [DepthModalHost], allowing nested modals to keep background depth & frost
/// active until every sheet has dismissed.
class DepthModalController extends ChangeNotifier {
  /// Creates a [DepthModalController].
  DepthModalController();

  int _activeModalCount = 0;
  bool _isDisposed = false;

  /// Number of currently open modals tracked by this host.
  int get activeModalCount => _activeModalCount;

  /// Whether at least one modal is currently open.
  bool get hasActiveModal => _activeModalCount > 0;

  /// Increments the active modal depth count.
  void pushModal() {
    if (_isDisposed) {
      return;
    }
    _activeModalCount += 1;
    notifyListeners();
  }

  /// Decrements the active modal depth count without going below zero.
  void popModal() {
    if (_isDisposed || _activeModalCount <= 0) {
      return;
    }
    _activeModalCount -= 1;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}

/// Hosts the root app content and drives a smooth background depth scale
/// (`1.0 -> 0.966`), subtle rounded corners (`0 -> 22px`), dark backdrop, and
/// frosted glass [BackdropFilter] scrim whenever any modal opened via
/// [showCapsuleModalBottomSheet] is active.
class DepthModalHost extends StatefulWidget {
  /// Creates a [DepthModalHost].
  const DepthModalHost({
    required this.child,
    super.key,
    this.controller,
    this.isDark = false,
    this.backdropColor = const Color(0xFF090B10),
    this.minScale = 0.966,
    this.maxCornerRadius = 22.0,
    this.maxBlurSigma = 6.5,
    this.duration = const Duration(milliseconds: 240),
  });

  /// Root child (typically the application [Scaffold]) to scale in depth.
  final Widget child;

  /// Optional external controller; an internal controller is created if omitted.
  final DepthModalController? controller;

  /// Whether the active theme is dark, used to tune frosted scrim density.
  final bool isDark;

  /// Dark backdrop revealed behind the rounded corners of the scaled child.
  final Color backdropColor;

  /// Minimum scale factor reached while a modal is active (`0.966`).
  final double minScale;

  /// Maximum corner radius applied to the scaled child (`22.0`).
  final double maxCornerRadius;

  /// Maximum Gaussian blur sigma applied to the frosted backdrop (`6.5`).
  final double maxBlurSigma;

  /// Forward/reverse transition duration (`240ms`).
  final Duration duration;

  /// Returns the nearest ancestor [DepthModalController] without registering
  /// a build dependency, or `null` if no [DepthModalHost] is in scope.
  static DepthModalController? maybeOf(BuildContext context) {
    return context
        .getInheritedWidgetOfExactType<_DepthModalScope>()
        ?.notifier;
  }

  @override
  State<DepthModalHost> createState() => _DepthModalHostState();
}

class _DepthModalHostState extends State<DepthModalHost>
    with SingleTickerProviderStateMixin {
  late DepthModalController _controller;
  late bool _ownsController;
  late final AnimationController _animController;
  late final CurvedAnimation _curvedProgress;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? DepthModalController();
    _animController = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: _controller.hasActiveModal ? 1.0 : 0.0,
    );
    _curvedProgress = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _controller.addListener(_handleModalCountChanged);
  }

  @override
  void didUpdateWidget(DepthModalHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _animController.duration = widget.duration;
    }
    if (widget.controller != oldWidget.controller) {
      _controller.removeListener(_handleModalCountChanged);
      if (_ownsController) {
        _controller.dispose();
      }
      _ownsController = widget.controller == null;
      _controller = widget.controller ?? DepthModalController();
      _controller.addListener(_handleModalCountChanged);
      _syncAnimation(snapIfDisabled: true);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleModalCountChanged);
    if (_ownsController) {
      _controller.dispose();
    }
    _curvedProgress.dispose();
    _animController.dispose();
    super.dispose();
  }

  void _handleModalCountChanged() {
    _syncAnimation(snapIfDisabled: true);
  }

  void _syncAnimation({required bool snapIfDisabled}) {
    if (!mounted) {
      return;
    }
    final bool active = _controller.hasActiveModal;
    final bool disableAnimations =
        snapIfDisabled && (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (disableAnimations) {
      _animController.value = active ? 1.0 : 0.0;
      return;
    }
    if (active) {
      unawaited(_animController.forward());
    } else {
      unawaited(_animController.reverse());
    }
  }

  @override
  Widget build(BuildContext context) {
    return _DepthModalScope(
      notifier: _controller,
      child: ColoredBox(
        color: widget.backdropColor,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            AnimatedBuilder(
              animation: _curvedProgress,
              child: widget.child,
              builder: (BuildContext context, Widget? child) {
                final double p = _curvedProgress.value;
                final double scale = 1.0 - (1.0 - widget.minScale) * p;
                final double radius = widget.maxCornerRadius * p;
                return Transform.scale(
                  key: const ValueKey<String>('depth_modal_scale'),
                  scale: scale,
                  child: ClipRRect(
                    key: const ValueKey<String>('depth_modal_clip'),
                    borderRadius: BorderRadius.circular(radius),
                    clipBehavior: p > 0.001 ? Clip.antiAlias : Clip.none,
                    child: child,
                  ),
                );
              },
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _curvedProgress,
                  builder: (BuildContext context, Widget? _) {
                    final double p = _curvedProgress.value;
                    if (p <= 0.001) {
                      return const SizedBox.shrink();
                    }
                    final double sigma = widget.maxBlurSigma * p;
                    return BackdropFilter(
                      key: const ValueKey<String>(
                        'depth_modal_frosted_backdrop',
                      ),
                      filter: ui.ImageFilter.blur(
                        sigmaX: sigma,
                        sigmaY: sigma,
                      ),
                      child: ColoredBox(
                        color: Colors.black.withValues(
                          alpha: (widget.isDark ? 0.22 : 0.14) * p,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DepthModalScope extends InheritedNotifier<DepthModalController> {
  const _DepthModalScope({
    required DepthModalController super.notifier,
    required super.child,
  });
}

/// Presents a modal bottom sheet integrated with the nearest [DepthModalHost],
/// driving both background depth scaling (`0.966`, `22px` corners) and frosted
/// glass backdrop blur while preserving standard [showModalBottomSheet] drag,
/// barrier tap dismissal, and route return values.
Future<T?> showCapsuleModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = false,
  Color backgroundColor = Colors.transparent,
  Color? barrierColor,
  BoxConstraints? constraints,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useRootNavigator = false,
}) async {
  final DepthModalController? controller = DepthModalHost.maybeOf(context);
  final bool isDark = Theme.of(context).brightness == Brightness.dark;
  final Color effectiveBarrier = barrierColor ??
      Colors.black.withValues(
        alpha: controller != null
            ? (isDark ? 0.34 : 0.20)
            : (isDark ? 0.56 : 0.38),
      );

  controller?.pushModal();
  try {
    return await showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      backgroundColor: backgroundColor,
      barrierColor: effectiveBarrier,
      constraints: constraints,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      useRootNavigator: useRootNavigator,
      builder: (BuildContext sheetContext) {
        if (controller == null) {
          return builder(sheetContext);
        }
        return _DepthModalScope(
          notifier: controller,
          child: Builder(builder: builder),
        );
      },
    );
  } finally {
    controller?.popModal();
  }
}
