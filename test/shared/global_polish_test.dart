import 'dart:async';

import 'package:capsule_ledger/app/app.dart';
import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/shared/widgets/depth_modal_host.dart';
import 'package:capsule_ledger/shared/widgets/month_switcher.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pumpFrames(
  WidgetTester tester, {
  int steps = 40,
  Duration step = const Duration(milliseconds: 25),
}) async {
  for (int i = 0; i < steps; i++) {
    await tester.pump(step);
  }
}

Future<void> _pumpApp(
  WidgetTester tester, {
  Size surfaceSize = const Size(390, 844),
  bool disableAnimations = false,
}) async {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  Widget app = ProviderScope(
    overrides: <Override>[
      ledgerStorageProvider.overrideWithValue(MemoryLedgerStorage()),
    ],
    child: const CapsuleLedgerApp(),
  );
  if (disableAnimations) {
    app = MediaQuery(
      data: const MediaQueryData(
        size: Size(390, 844),
        disableAnimations: true,
      ),
      child: app,
    );
  }

  await tester.pumpWidget(app);
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  group('Item 2: DepthModalHost & showCapsuleModalBottomSheet', () {
    test('DepthModalController tracks nested modal count safely', () {
      final DepthModalController controller = DepthModalController();
      int notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.activeModalCount, 0);
      expect(controller.hasActiveModal, isFalse);

      controller.pushModal();
      expect(controller.activeModalCount, 1);
      expect(controller.hasActiveModal, isTrue);

      controller.pushModal();
      expect(controller.activeModalCount, 2);
      expect(controller.hasActiveModal, isTrue);

      controller.popModal();
      expect(controller.activeModalCount, 1);
      expect(controller.hasActiveModal, isTrue);

      controller.popModal();
      expect(controller.activeModalCount, 0);
      expect(controller.hasActiveModal, isFalse);

      // Extra pop clamps cleanly at 0 without notifying.
      final int beforeExtraPop = notifications;
      controller.popModal();
      expect(controller.activeModalCount, 0);
      expect(notifications, beforeExtraPop);

      // Safe no-op after dispose.
      controller.dispose();
      controller.pushModal();
      controller.popModal();
    });

    testWidgets(
      'scales background to 0.966 with 22px radius + frosted blur, supports nested sheets & restores on dismiss',
      (WidgetTester tester) async {
        final DepthModalController controller = DepthModalController();
        addTearDown(controller.dispose);
        String? sheetResult;

        await tester.pumpWidget(
          MaterialApp(
            home: DepthModalHost(
              controller: controller,
              child: Scaffold(
                body: Builder(
                  builder: (BuildContext context) {
                    return Center(
                      child: ElevatedButton(
                        key: const ValueKey<String>('open_sheet_btn'),
                        onPressed: () async {
                          sheetResult = await showCapsuleModalBottomSheet<String>(
                            context: context,
                            builder: (BuildContext sheetContext) {
                              return Container(
                                height: 240,
                                color: Colors.white,
                                child: Column(
                                  children: <Widget>[
                                    ElevatedButton(
                                      key: const ValueKey<String>(
                                        'open_nested_btn',
                                      ),
                                      onPressed: () {
                                        unawaited(
                                          showCapsuleModalBottomSheet<void>(
                                            context: sheetContext,
                                            builder: (BuildContext innerCtx) {
                                              return SizedBox(
                                                height: 160,
                                                child: ElevatedButton(
                                                  key: const ValueKey<String>(
                                                    'close_nested_btn',
                                                  ),
                                                  onPressed: () =>
                                                      Navigator.of(innerCtx)
                                                          .pop(),
                                                  child: const Text('Close 2'),
                                                ),
                                              );
                                            },
                                          ),
                                        );
                                      },
                                      child: const Text('Open Nested'),
                                    ),
                                    ElevatedButton(
                                      key: const ValueKey<String>(
                                        'close_sheet_btn',
                                      ),
                                      onPressed: () => Navigator.of(
                                        sheetContext,
                                      ).pop('ok'),
                                      child: const Text('Done'),
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        },
                        child: const Text('Open'),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );

        // Idle state: scale 1.0, radius 0, no BackdropFilter.
        Transform scaleWidget = tester.widget<Transform>(
          find.byKey(const ValueKey<String>('depth_modal_scale')),
        );
        expect(scaleWidget.transform.storage[0], closeTo(1.0, 1e-4));
        expect(scaleWidget.transform.storage[5], closeTo(1.0, 1e-4));
        expect(
          find.byKey(const ValueKey<String>('depth_modal_frosted_backdrop')),
          findsNothing,
        );

        // Open first modal sheet.
        await tester.tap(find.byKey(const ValueKey<String>('open_sheet_btn')));
        await tester.pumpAndSettle();

        expect(controller.activeModalCount, 1);
        scaleWidget = tester.widget<Transform>(
          find.byKey(const ValueKey<String>('depth_modal_scale')),
        );
        expect(scaleWidget.transform.storage[0], closeTo(0.966, 1e-3));
        expect(scaleWidget.transform.storage[5], closeTo(0.966, 1e-3));

        final ClipRRect clipWidget = tester.widget<ClipRRect>(
          find.byKey(const ValueKey<String>('depth_modal_clip')),
        );
        expect(clipWidget.borderRadius, BorderRadius.circular(22.0));
        expect(
          find.byKey(const ValueKey<String>('depth_modal_frosted_backdrop')),
          findsOneWidget,
        );

        // Open nested modal sheet from sheetContext -> count reaches 2.
        await tester.tap(find.byKey(const ValueKey<String>('open_nested_btn')));
        await tester.pumpAndSettle();
        expect(controller.activeModalCount, 2);

        // Close nested modal -> count returns to 1, background stays scaled & frosted.
        await tester.tap(
          find.byKey(const ValueKey<String>('close_nested_btn')),
        );
        await tester.pumpAndSettle();
        expect(controller.activeModalCount, 1);
        scaleWidget = tester.widget<Transform>(
          find.byKey(const ValueKey<String>('depth_modal_scale')),
        );
        expect(scaleWidget.transform.storage[0], closeTo(0.966, 1e-3));

        // Close primary modal with return value -> restores scale 1.0 & removes frost.
        await tester.tap(find.byKey(const ValueKey<String>('close_sheet_btn')));
        await tester.pumpAndSettle();

        expect(sheetResult, 'ok');
        expect(controller.activeModalCount, 0);
        scaleWidget = tester.widget<Transform>(
          find.byKey(const ValueKey<String>('depth_modal_scale')),
        );
        expect(scaleWidget.transform.storage[0], closeTo(1.0, 1e-4));
        expect(
          find.byKey(const ValueKey<String>('depth_modal_frosted_backdrop')),
          findsNothing,
        );
      },
    );

    testWidgets('respects disableAnimations by snapping depth immediately', (
      WidgetTester tester,
    ) async {
      final DepthModalController controller = DepthModalController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: DepthModalHost(
              controller: controller,
              child: const Scaffold(body: SizedBox.shrink()),
            ),
          ),
        ),
      );

      controller.pushModal();
      await tester.pump();

      final Transform scaleWidget = tester.widget<Transform>(
        find.byKey(const ValueKey<String>('depth_modal_scale')),
      );
      expect(scaleWidget.transform.storage[0], closeTo(0.966, 1e-3));
      expect(
        find.byKey(const ValueKey<String>('depth_modal_frosted_backdrop')),
        findsOneWidget,
      );

      controller.popModal();
      await tester.pump();
      final Transform restored = tester.widget<Transform>(
        find.byKey(const ValueKey<String>('depth_modal_scale')),
      );
      expect(restored.transform.storage[0], closeTo(1.0, 1e-4));
    });
  });

  group('Item 3: CompactMonthSwitcher elastic sliding pill', () {
    testWidgets(
      'slides elevated pill from left or right slot into center slot without duplicating labels',
      (WidgetTester tester) async {
        YearMonth active = const YearMonth(2026, 4);
        final List<YearMonth> selected = <YearMonth>[];

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                return DepthModalHost(
                  child: Scaffold(
                    body: Center(
                      child: CompactMonthSwitcher(
                        manifest: BuiltInThemeManifests.capsuleLight,
                        windowMonths: <YearMonth>[
                          active.shift(-1),
                          active,
                          active.shift(1),
                        ],
                        currentCalendarMonth: const YearMonth(2026, 4),
                        monthsWithTransactions: const <String>{'2026-04'},
                        onSelectYearMonth: (int year, int month) {
                          final YearMonth next = YearMonth(year, month);
                          selected.add(next);
                          setState(() {
                            active = next;
                          });
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );

        // Compact ‹ 4月 ⌄ › stepper shows only the active month label cleanly.
        expect(find.text('4月'), findsOneWidget);

        final Finder pillFinder = find.byKey(
          const ValueKey<String>('month_switcher_active_pill'),
        );
        final Finder slot0Finder = find.byKey(
          const ValueKey<String>('month_tab_0'),
        );
        final Finder slot1Finder = find.byKey(
          const ValueKey<String>('month_tab_1'),
        );
        final Finder slot2Finder = find.byKey(
          const ValueKey<String>('month_tab_2'),
        );

        // Initially settled directly behind center slot 1.
        expect(
          tester.getTopLeft(pillFinder).dx,
          closeTo(tester.getTopLeft(slot1Finder).dx, 0.5),
        );

        // Tap right slot (index 2 -> May): pill starts right of center and slides in.
        await tester.tap(slot2Finder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(selected.last, const YearMonth(2026, 5));
        final double midRightDx = tester.getTopLeft(pillFinder).dx;
        final double centerDx = tester.getTopLeft(slot1Finder).dx;
        expect(midRightDx, greaterThan(centerDx));

        // After 260ms settles aligned with center slot 1.
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(pillFinder).dx,
          closeTo(tester.getTopLeft(slot1Finder).dx, 0.5),
        );

        // Tap left slot (index 0 -> April): pill starts left of center and slides in.
        await tester.tap(slot0Finder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(selected.last, const YearMonth(2026, 4));
        final double midLeftDx = tester.getTopLeft(pillFinder).dx;
        expect(midLeftDx, lessThan(tester.getTopLeft(slot1Finder).dx));

        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(pillFinder).dx,
          closeTo(tester.getTopLeft(slot1Finder).dx, 0.5),
        );

        // Tapping center slot opens month picker sheet with DepthModalHost blur.
        await tester.tap(slot1Finder);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('month_picker_sheet')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('depth_modal_frosted_backdrop')),
          findsOneWidget,
        );
      },
    );

    testWidgets('snaps immediately when disableAnimations is true', (
      WidgetTester tester,
    ) async {
      YearMonth active = const YearMonth(2026, 4);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                return Scaffold(
                  body: Center(
                    child: CompactMonthSwitcher(
                      manifest: BuiltInThemeManifests.capsuleDark,
                      windowMonths: <YearMonth>[
                        active.shift(-1),
                        active,
                        active.shift(1),
                      ],
                      currentCalendarMonth: const YearMonth(2026, 4),
                      monthsWithTransactions: const <String>{},
                      onSelectYearMonth: (int year, int month) {
                        setState(() {
                          active = YearMonth(year, month);
                        });
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      final Finder pillFinder = find.byKey(
        const ValueKey<String>('month_switcher_active_pill'),
      );
      final Finder slot1Finder = find.byKey(
        const ValueKey<String>('month_tab_1'),
      );

      await tester.tap(find.byKey(const ValueKey<String>('month_tab_2')));
      await tester.pump();
      expect(
        tester.getTopLeft(pillFinder).dx,
        closeTo(tester.getTopLeft(slot1Finder).dx, 0.5),
      );
    });
  });

  group('Items 1, 2 & 4 in MainNavigationShell', () {
    testWidgets(
      'direction-aware tab transitions slide right/left, preserve IndexedStack, and respect disableAnimations',
      (WidgetTester tester) async {
        await _pumpApp(tester);
        await _pumpFrames(tester, steps: 25);

        final Finder transformFinder = find.byKey(
          const ValueKey<String>('tab_transition_transform'),
        );
        final Finder opacityFinder = find.byKey(
          const ValueKey<String>('tab_transition_opacity'),
        );

        // Initial rest state: zero offset, full opacity.
        Transform initialTransform = tester.widget<Transform>(transformFinder);
        expect(initialTransform.transform.getTranslation().x, closeTo(0.0, 1e-4));
        expect(tester.widget<Opacity>(opacityFinder).opacity, closeTo(1.0, 1e-4));

        // Switch right: 0 (机台) -> 1 (流水).
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_ledger')));
        await tester.pump(const Duration(milliseconds: 24));

        final Transform rightTransform =
            tester.widget<Transform>(transformFinder);
        final Opacity rightOpacity = tester.widget<Opacity>(opacityFinder);
        expect(rightTransform.transform.getTranslation().x, greaterThan(0.0));
        expect(rightTransform.transform.getTranslation().x, lessThanOrEqualTo(14.0));
        expect(rightOpacity.opacity, greaterThanOrEqualTo(0.84));
        expect(rightOpacity.opacity, lessThan(1.0));

        // Settle after 160ms.
        await _pumpFrames(tester, steps: 10);
        initialTransform = tester.widget<Transform>(transformFinder);
        expect(initialTransform.transform.getTranslation().x, closeTo(0.0, 1e-4));
        expect(tester.widget<Opacity>(opacityFinder).opacity, closeTo(1.0, 1e-4));

        // Switch left: 1 (流水) -> 0 (机台).
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_machine')));
        await tester.pump(const Duration(milliseconds: 24));

        final Transform leftTransform =
            tester.widget<Transform>(transformFinder);
        expect(leftTransform.transform.getTranslation().x, lessThan(0.0));
        expect(leftTransform.transform.getTranslation().x, greaterThanOrEqualTo(-14.0));

        await _pumpFrames(tester, steps: 10);
        expect(
          tester.widget<Transform>(transformFinder).transform.getTranslation().x,
          closeTo(0.0, 1e-4),
        );
        // IndexedStack kept alive (4 tabs always present).
        final IndexedStack stack =
            tester.widget<IndexedStack>(find.byType(IndexedStack));
        expect(stack.children.length, 4);
      },
    );

    testWidgets(
      'global 5-second Undo banner renders countdown bar, counts down smoothly, and restarts on new action',
      (WidgetTester tester) async {
        await _pumpApp(tester);
        await _pumpFrames(tester, steps: 30);

        // Dispense once and commit to trigger Undo banner #1.
        await tester.tap(find.byKey(const ValueKey<String>('rotary_knob_food')));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tap(
          find.byKey(const ValueKey<String>('commit_pill_button')),
        );
        await tester.pump(const Duration(milliseconds: 50));

        final Finder barFinder = find.byKey(
          const ValueKey<String>('global_undo_countdown_bar'),
        );
        expect(barFinder, findsOneWidget);

        final double initialFactor =
            tester.widget<FractionallySizedBox>(barFinder).widthFactor!;
        expect(initialFactor, greaterThan(0.85));

        // Advance ~2.5s: progress bar should be near halfway (~0.5).
        await tester.pump(const Duration(milliseconds: 2500));
        final double midFactor =
            tester.widget<FractionallySizedBox>(barFinder).widthFactor!;
        expect(midFactor, lessThan(initialFactor));
        expect(midFactor, closeTo(0.5, 0.12));

        // Trigger a second commit while banner is still visible -> countdown restarts!
        await tester.tap(find.byKey(const ValueKey<String>('rotary_knob_food')));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tap(
          find.byKey(const ValueKey<String>('commit_pill_button')),
        );
        await tester.pump(const Duration(milliseconds: 50));

        final double restartedFactor =
            tester.widget<FractionallySizedBox>(barFinder).widthFactor!;
        expect(restartedFactor, greaterThan(0.85));

        // Dismiss cleanly before teardown so 5s timer is cancelled.
        await tester.tap(
          find.byKey(const ValueKey<String>('global_undo_button')),
        );
        await _pumpFrames(tester, steps: 20);
        expect(
          find.byKey(const ValueKey<String>('global_undo_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'sheet openers inside app trigger DepthModalHost frost & scale cleanly',
      (WidgetTester tester) async {
        await _pumpApp(tester);
        await _pumpFrames(tester, steps: 30);

        // Open Category Detail Sheet by tapping a capsule tube.
        await tester.tap(
          find.byKey(const ValueKey<String>('capsule_tube_food')),
        );
        await _pumpFrames(tester, steps: 15);

        expect(
          find.byKey(const ValueKey<String>('depth_modal_frosted_backdrop')),
          findsOneWidget,
        );
        final Transform scaled = tester.widget<Transform>(
          find.byKey(const ValueKey<String>('depth_modal_scale')),
        );
        expect(scaled.transform.storage[0], closeTo(0.966, 0.01));

        // Dismiss sheet by tapping barrier (top-left above sheet).
        await tester.tapAt(const Offset(20, 40));
        await _pumpFrames(tester, steps: 20);

        expect(
          find.byKey(const ValueKey<String>('depth_modal_frosted_backdrop')),
          findsNothing,
        );
        final Transform restored = tester.widget<Transform>(
          find.byKey(const ValueKey<String>('depth_modal_scale')),
        );
        expect(restored.transform.storage[0], closeTo(1.0, 0.01));
      },
    );

    testWidgets(
      'respects disableAnimations for tab transitions and Undo countdown bar',
      (WidgetTester tester) async {
        await _pumpApp(tester, disableAnimations: true);
        await _pumpFrames(tester, steps: 25);

        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_ledger')));
        await tester.pump(const Duration(milliseconds: 16));

        final Transform tabTransform = tester.widget<Transform>(
          find.byKey(const ValueKey<String>('tab_transition_transform')),
        );
        final Opacity tabOpacity = tester.widget<Opacity>(
          find.byKey(const ValueKey<String>('tab_transition_opacity')),
        );
        expect(tabTransform.transform.getTranslation().x, closeTo(0.0, 1e-4));
        expect(tabOpacity.opacity, closeTo(1.0, 1e-4));

        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_machine')));
        await tester.pump(const Duration(milliseconds: 16));

        // Dispense and commit -> countdown bar stays steady at 1.0 under disableAnimations.
        await tester.tap(find.byKey(const ValueKey<String>('rotary_knob_food')));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(
          find.byKey(const ValueKey<String>('commit_pill_button')),
        );
        await tester.pump(const Duration(milliseconds: 1500));

        final Finder barFinder = find.byKey(
          const ValueKey<String>('global_undo_countdown_bar'),
        );
        expect(barFinder, findsOneWidget);
        expect(
          tester.widget<FractionallySizedBox>(barFinder).widthFactor,
          closeTo(1.0, 1e-4),
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('global_undo_button')),
        );
        await _pumpFrames(tester, steps: 20);
      },
    );
  });
}
