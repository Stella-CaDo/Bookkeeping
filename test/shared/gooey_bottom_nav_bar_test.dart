import 'package:capsule_ledger/shared/widgets/gooey_bottom_nav_bar.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const Rect sampleTrack = Rect.fromLTWH(4.5, 4.5, 353.0, 47.0);
  const List<GooeyNavItem> sampleItems = <GooeyNavItem>[
    GooeyNavItem(
      keyName: 'nav_tab_machine',
      label: '机台',
      icon: Icons.tune_rounded,
      activeIcon: Icons.tune_rounded,
    ),
    GooeyNavItem(
      keyName: 'nav_tab_ledger',
      label: '流水',
      icon: Icons.receipt_long_outlined,
      activeIcon: Icons.receipt_long_rounded,
    ),
    GooeyNavItem(
      keyName: 'nav_tab_stats',
      label: '统计',
      icon: Icons.pie_chart_outline_rounded,
      activeIcon: Icons.pie_chart_rounded,
    ),
    GooeyNavItem(
      keyName: 'nav_tab_settings',
      label: '设置',
      icon: Icons.settings_outlined,
      activeIcon: Icons.settings_rounded,
    ),
  ];

  group('GooeyNavMotionSpec', () {
    test('uses crisp direct vector capsule at rest (t = 0 and t = 1)', () {
      final GooeyNavGeometry startGeo = GooeyNavMotionSpec.computeTransition(
        fromPos: 0.0,
        toPos: 2.0,
        t: 0.0,
        trackRect: sampleTrack,
        tabCount: 3,
      );
      expect(startGeo.useMetaballLayer, isFalse);
      expect(startGeo.metaballSigma, 0.0);
      expect(startGeo.secondaryOvals, isEmpty);
      expect(
        startGeo.visualCenterX,
        closeTo(
          GooeyNavMotionSpec.slotCenterX(
            slotPos: 0.0,
            trackRect: sampleTrack,
            tabCount: 3,
          ),
          1e-6,
        ),
      );

      final GooeyNavGeometry endGeo = GooeyNavMotionSpec.computeTransition(
        fromPos: 0.0,
        toPos: 2.0,
        t: 1.0,
        trackRect: sampleTrack,
        tabCount: 3,
      );
      expect(endGeo.useMetaballLayer, isFalse);
      expect(endGeo.metaballSigma, 0.0);
      expect(endGeo.secondaryOvals, isEmpty);
      expect(
        endGeo.visualCenterX,
        closeTo(
          GooeyNavMotionSpec.slotCenterX(
            slotPos: 2.0,
            trackRect: sampleTrack,
            tabCount: 3,
          ),
          1e-6,
        ),
      );
    });

    test('forms adhesive anchor blob, meniscus bridge, snap-off droplet, and vector handoff across transition', () {
      // 1. Mid adhesive stretch (t = 0.26, cross-bar jump 0 -> 2).
      final GooeyNavGeometry stretch = GooeyNavMotionSpec.computeTransition(
        fromPos: 0.0,
        toPos: 2.0,
        t: 0.26,
        trackRect: sampleTrack,
        tabCount: 3,
      );
      expect(stretch.useMetaballLayer, isTrue);
      expect(stretch.metaballSigma, greaterThan(4.0));
      // 1 clinging origin anchor + densely overlapped meniscus bridge drops.
      expect(stretch.secondaryOvals.length, greaterThanOrEqualTo(6));
      expect(stretch.stretchIntensity, greaterThan(0.5));
      // Anchor lingers near slot 0 while main head surges ahead toward slot 2.
      expect(stretch.secondaryOvals.first.cx, lessThan(stretch.visualCenterX - 60.0));

      // 2. Post-pinch snap-back droplet (t = 0.56).
      final GooeyNavGeometry snapBack = GooeyNavMotionSpec.computeTransition(
        fromPos: 0.0,
        toPos: 2.0,
        t: 0.56,
        trackRect: sampleTrack,
        tabCount: 3,
      );
      expect(snapBack.useMetaballLayer, isTrue);
      expect(snapBack.secondaryOvals.length, inInclusiveRange(1, 2));

      // 3. Final damped settle hands off cleanly to crisp vector rendering (t = 0.85).
      final GooeyNavGeometry settle = GooeyNavMotionSpec.computeTransition(
        fromPos: 0.0,
        toPos: 2.0,
        t: 0.85,
        trackRect: sampleTrack,
        tabCount: 3,
      );
      expect(settle.useMetaballLayer, isFalse);
      expect(settle.metaballSigma, 0.0);
      expect(settle.secondaryOvals, isEmpty);
    });

    test('computes interactive drag adhesion and smooth tab coverage', () {
      final GooeyNavGeometry dragGeo = GooeyNavMotionSpec.computeInteractiveDrag(
        anchorIndex: 0,
        dragSlotPos: 0.45,
        trackRect: sampleTrack,
        tabCount: 3,
      );
      expect(dragGeo.useMetaballLayer, isTrue);
      expect(dragGeo.secondaryOvals, isNotEmpty);

      final GooeyNavGeometry restTab1 = GooeyNavMotionSpec.computeTransition(
        fromPos: 1.0,
        toPos: 1.0,
        t: 1.0,
        trackRect: sampleTrack,
        tabCount: 3,
      );
      expect(
        GooeyNavMotionSpec.tabCoverage(
          tabIndex: 1,
          trackRect: sampleTrack,
          tabCount: 3,
          geometry: restTab1,
        ),
        closeTo(1.0, 1e-6),
      );
      expect(
        GooeyNavMotionSpec.tabCoverage(
          tabIndex: 0,
          trackRect: sampleTrack,
          tabCount: 3,
          geometry: restTab1,
        ),
        closeTo(0.0, 1e-6),
      );
    });
  });

  group('GooeyBottomNavBar widget', () {
    Widget buildHarness({
      required ThemeManifest manifest,
      required int initialIndex,
      required ValueChanged<int> onChanged,
      bool disableAnimations = false,
    }) {
      int activeIndex = initialIndex;
      return MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(390, 844),
            disableAnimations: disableAnimations,
          ),
          child: StatefulBuilder(
            builder: (BuildContext context, StateSetter setLocalState) {
              return Scaffold(
                backgroundColor: manifest.palette.background,
                body: const SizedBox.expand(),
                bottomNavigationBar: GooeyBottomNavBar(
                  manifest: manifest,
                  items: sampleItems,
                  currentIndex: activeIndex,
                  onSelectIndex: (int next) {
                    setLocalState(() {
                      activeIndex = next;
                    });
                    onChanged(next);
                  },
                ),
              );
            },
          ),
        ),
      );
    }

    testWidgets('animates tab taps including mid-flight interruption in light and dark themes', (
      WidgetTester tester,
    ) async {
      final List<int> selectedHistory = <int>[];

      await tester.pumpWidget(
        buildHarness(
          manifest: BuiltInThemeManifests.capsuleLight,
          initialIndex: 0,
          onChanged: selectedHistory.add,
        ),
      );
      expect(find.byKey(const ValueKey<String>('gooey_bottom_nav_dock')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('gooey_bottom_nav_indicator')), findsOneWidget);

      // Jump 0 -> 3 (cross-dock 4-tab jump), then interrupt mid-flight at 180ms to tab 1.
      await tester.tap(find.byKey(const ValueKey<String>('nav_tab_settings')));
      await tester.pump(const Duration(milliseconds: 90));
      await tester.pump(const Duration(milliseconds: 90));

      await tester.tap(find.byKey(const ValueKey<String>('nav_tab_ledger')));
      await tester.pumpAndSettle();

      expect(selectedHistory, <int>[3, 1]);
      expect(tester.takeException(), isNull);

      // Re-render in dark theme and tap already-active tab for tactile squish.
      await tester.pumpWidget(
        buildHarness(
          manifest: BuiltInThemeManifests.capsuleDark,
          initialIndex: 1,
          onChanged: selectedHistory.add,
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('nav_tab_ledger')));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('supports horizontal drag across dock to switch tabs', (
      WidgetTester tester,
    ) async {
      final List<int> selectedHistory = <int>[];
      await tester.pumpWidget(
        buildHarness(
          manifest: BuiltInThemeManifests.capsuleLight,
          initialIndex: 0,
          onChanged: selectedHistory.add,
        ),
      );

      final Offset start =
          tester.getCenter(find.byKey(const ValueKey<String>('nav_tab_machine')));
      final Offset end =
          tester.getCenter(find.byKey(const ValueKey<String>('nav_tab_settings')));
      await tester.timedDragFrom(
        start,
        end - start,
        const Duration(milliseconds: 240),
      );
      await tester.pumpAndSettle();

      expect(selectedHistory, <int>[3]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('respects reduced motion accessibility setting', (
      WidgetTester tester,
    ) async {
      final List<int> selectedHistory = <int>[];
      await tester.pumpWidget(
        buildHarness(
          manifest: BuiltInThemeManifests.capsuleLight,
          initialIndex: 0,
          disableAnimations: true,
          onChanged: selectedHistory.add,
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('nav_tab_stats')));
      await tester.pump();
      expect(selectedHistory, <int>[2]);
      expect(tester.takeException(), isNull);
    });
  });
}
