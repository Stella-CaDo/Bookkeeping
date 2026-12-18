import 'dart:ui' as ui;

import 'package:capsule_ledger/app/main_navigation_shell.dart';
import 'package:capsule_ledger/app/startup/startup.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class _CapsuleScrollBehavior extends MaterialScrollBehavior {
  const _CapsuleScrollBehavior();

  @override
  Set<ui.PointerDeviceKind> get dragDevices => const <ui.PointerDeviceKind>{
        ui.PointerDeviceKind.touch,
        ui.PointerDeviceKind.mouse,
        ui.PointerDeviceKind.trackpad,
        ui.PointerDeviceKind.stylus,
        ui.PointerDeviceKind.unknown,
      };
}

/// Root Flutter widget wiring Riverpod's active [ThemeManifest] to [MaterialApp].
class CapsuleLedgerApp extends ConsumerWidget {
  /// Creates a [CapsuleLedgerApp].
  const CapsuleLedgerApp({super.key, this.showStartup = false});

  final bool showStartup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeManifest manifest = ref.watch(activeThemeProvider);

    return MaterialApp(
      title: '余粒',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _CapsuleScrollBehavior(),
      theme: _buildMaterialTheme(manifest),
      builder: (BuildContext context, Widget? child) {
        return _ResponsivePhoneViewport(
          manifest: manifest,
          child: showStartup && child != null
              ? StartupReveal(theme: manifest, child: child)
              : child ?? const SizedBox.shrink(),
        );
      },
      home: const MainNavigationShell(),
    );
  }

  ThemeData _buildMaterialTheme(ThemeManifest manifest) {
    final ThemePalette palette = manifest.palette;
    final ColorScheme colorScheme = ColorScheme(
      brightness: manifest.brightness,
      primary: palette.accentBlue,
      onPrimary: Colors.white,
      secondary: palette.housingMetallic,
      onSecondary: palette.textPrimary,
      tertiary: palette.successGreen,
      onTertiary: Colors.white,
      error: palette.overspendRed,
      onError: Colors.white,
      errorContainer: palette.overspendBg,
      onErrorContainer: palette.overspendRed,
      surface: palette.surface,
      onSurface: palette.textPrimary,
      surfaceContainerHighest: palette.surfaceElevated,
      surfaceContainer: palette.housingPrimary,
      onSurfaceVariant: palette.textSecondary,
      outline: palette.housingMetallic,
    );

    return ThemeData(
      brightness: manifest.brightness,
      colorScheme: colorScheme,
      fontFamily: 'HarmonyOSSansSC',
      fontFamilyFallback: const <String>[
        'PingFang SC',
        'Hiragino Sans GB',
        'Microsoft YaHei',
        'sans-serif',
      ],
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
    );
  }
}

/// Presents the app full-bleed on mobile screens and inside an elegant centered
/// `390×844` phone device frame on wide desktop browsers.
class _ResponsivePhoneViewport extends StatelessWidget {
  const _ResponsivePhoneViewport({
    required this.manifest,
    required this.child,
  });

  final ThemeManifest manifest;
  final Widget child;

  static const double _desktopBreakpointWidth = 520;
  static const double _phoneWidth = 390;
  static const double _phoneHeight = 844;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (constraints.maxWidth <= _desktopBreakpointWidth) {
          return child;
        }

        final ThemePalette palette = manifest.palette;
        final bool isDark = manifest.isDark;
        final List<Color> desktopBackdropColors = switch (palette.finish) {
          HousingFinish.silver => isDark
              ? const <Color>[Color(0xFF1F232B), Color(0xFF0A0C10)]
              : const <Color>[Color(0xFFF2F4F8), Color(0xFFC8CCD4)],
          HousingFinish.crystal => isDark
              ? const <Color>[Color(0xFF191F3D), Color(0xFF070914)]
              : const <Color>[Color(0xFFF3F6FF), Color(0xFFC8D3FA)],
          HousingFinish.original => isDark
              ? const <Color>[Color(0xFF1A1D24), Color(0xFF0A0C0F)]
              : const <Color>[Color(0xFFFFFDF9), Color(0xFFE7E4DC)],
        };
        final Color bezelColor = switch (palette.finish) {
          HousingFinish.silver =>
            isDark ? const Color(0xFF282C36) : const Color(0xFFD4D6DC),
          HousingFinish.crystal =>
            isDark ? const Color(0xFF21284B) : const Color(0xFFD5DDFC),
          HousingFinish.original =>
            isDark ? const Color(0xFF232730) : const Color(0xFFE2DFD6),
        };

        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.25),
              radius: 1.15,
              colors: desktopBackdropColors,
            ),
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Container(
                  width: _phoneWidth + 16,
                  height: _phoneHeight + 16,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: bezelColor,
                    borderRadius: BorderRadius.circular(46),
                    border: Border.all(
                      color: palette.housingMetallic.withValues(
                        alpha: isDark ? 0.65 : 0.9,
                      ),
                      width: 1.2,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: (palette.isCrystal
                                ? const Color(0xFF273175)
                                : Colors.black)
                            .withValues(
                          alpha: isDark ? 0.60 : 0.18,
                        ),
                        blurRadius: 42,
                        offset: const Offset(0, 22),
                      ),
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.3 : 0.06,
                        ),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(38),
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        size: const Size(_phoneWidth, _phoneHeight),
                        padding: EdgeInsets.zero,
                        viewPadding: EdgeInsets.zero,
                      ),
                      child: SizedBox(
                        width: _phoneWidth,
                        height: _phoneHeight,
                        child: child,
                      ),
                    ),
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
