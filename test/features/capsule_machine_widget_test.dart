import 'package:capsule_ledger/app/app.dart';
import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pumpFrames(
  WidgetTester tester, {
  int steps = 80,
  Duration step = const Duration(milliseconds: 25),
}) async {
  for (int i = 0; i < steps; i++) {
    await tester.pump(step);
  }
}

void main() {
  final DateTime fixedToday = DateTime(2026, 12, 12, 12, 30);

  Future<ProviderContainer> pumpApp(
    WidgetTester tester, {
    Size surfaceSize = const Size(390, 844),
  }) async {
    tester.view.physicalSize = surfaceSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        ledgerStorageProvider.overrideWithValue(MemoryLedgerStorage()),
        ledgerClockProvider.overrideWithValue(() => fixedToday),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const CapsuleLedgerApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    return container;
  }

  group('CAPSULE Ledger end-to-end flows', () {
    testWidgets('renders clean ¥1,500 6-category baseline, direct remaining-days readout, and fits 375x667 small screen',
        (WidgetTester tester) async {
      await pumpApp(tester, surfaceSize: const Size(375, 667));
      await _pumpFrames(tester, steps: 60);

      expect(find.text('CAPSULE 账本'), findsOneWidget);
      expect(find.text('还能花'), findsOneWidget);
      expect(find.text('1,500'), findsOneWidget);
      expect(find.textContaining('20'), findsWidgets);
      expect(find.textContaining('75'), findsWidgets);

      // Six default categories & per-tap quick-step hints per user specification.
      expect(find.text('吃饭'), findsOneWidget);
      expect(find.text('水果'), findsOneWidget);
      expect(find.text('衣物'), findsOneWidget);
      expect(find.text('日用'), findsOneWidget);
      expect(find.text('零食'), findsOneWidget);
      expect(find.text('其他'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('rotary_step_food')), findsOneWidget);
      expect(find.text('¥20/次'), findsWidgets);
      expect(find.text('¥10/次'), findsWidgets);

      // Four bottom navigation tabs (including Settings) and no top-right Settings button.
      expect(find.byKey(const ValueKey<String>('nav_tab_machine')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('nav_tab_ledger')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('nav_tab_stats')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('nav_tab_settings')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('top_settings_button')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('quick dispense syncs top header live, edits pending list, commits & supports post-commit undo',
        (WidgetTester tester) async {
      await pumpApp(tester);
      await _pumpFrames(tester, steps: 40);

      final Finder foodKnob = find.byKey(const ValueKey<String>('rotary_knob_food'));
      expect(foodKnob, findsOneWidget);

      // Tap 吃饭 knob twice (2 x ¥20 = ¥40).
      await tester.tap(foodKnob);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(foodKnob);
      await tester.pump(const Duration(milliseconds: 80));

      // Top header syncs immediately: 1,500 -> 1,460, with explicit pending badge!
      expect(find.text('1,460'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('header_pending_badge')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pending_summary_button')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('commit_pill_button')), findsOneWidget);

      // Tap pending summary to inspect Pending Tray Editor Sheet, then commit all.
      await tester.tap(find.byKey(const ValueKey<String>('pending_summary_button')));
      await _pumpFrames(tester, steps: 20);
      expect(find.text('待记清单'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('pending_commit_all_button')));
      await _pumpFrames(tester, steps: 40);

      // Global 5-second post-commit Undo banner appears!
      expect(find.byKey(const ValueKey<String>('global_undo_banner')), findsOneWidget);
      expect(find.text('1,460'), findsOneWidget);

      // Tap Undo -> immediately rolls back to 1,500!
      await tester.tap(find.byKey(const ValueKey<String>('global_undo_button')));
      await _pumpFrames(tester, steps: 40);
      expect(find.text('1,500'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('global_undo_banner')), findsNothing);
    });

    testWidgets('long-press knob opens mechanical calculator and confirms exact amount directly',
        (WidgetTester tester) async {
      await pumpApp(tester);
      await _pumpFrames(tester, steps: 40);

      await tester.longPress(find.byKey(const ValueKey<String>('rotary_knob_food')));
      await _pumpFrames(tester, steps: 20);

      expect(find.byKey(const ValueKey<String>('calc_display')), findsOneWidget);

      // Enter 23.68 on mechanical keypad.
      for (final String k in <String>[
        'calc_key_2',
        'calc_key_3',
        'calc_key_dot',
        'calc_key_6',
        'calc_key_8',
      ]) {
        await tester.tap(find.byKey(ValueKey<String>(k)));
        await tester.pump(const Duration(milliseconds: 30));
      }

      await tester.tap(find.byKey(const ValueKey<String>('calc_key_confirm')));
      await _pumpFrames(tester, steps: 60);

      // Direct commit updates balance (1,500 - 23.68 = 1,476.32) & shows Undo banner.
      expect(find.text('1,476.32'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('global_undo_banner')), findsOneWidget);

      // Dismiss undo timer cleanly before teardown.
      await tester.tap(find.byKey(const ValueKey<String>('global_undo_button')));
      await _pumpFrames(tester, steps: 30);
      expect(find.text('1,500'), findsOneWidget);
    });

    testWidgets('escrow block tap opens lightweight Fixed-Bill sheet with 已支付; tube tap opens Category Sheet; label tap opens Details tab',
        (WidgetTester tester) async {
      final ProviderContainer container = await pumpApp(tester);
      final Stage1MachineController controller =
          container.read(stage1MachineControllerProvider.notifier);
      controller.addFixedBill(
        categoryId: 'daily',
        title: '话费宽带',
        amount: const Money.fromMajor(59),
        dueDay: 15,
      );
      controller.addExactTransaction(
        categoryId: 'food',
        amount: Money.fromDecimalString('23.68'),
        occurredAt: DateTime(2026, 12, 12, 12, 20),
        note: '外卖黄焖鸡米饭',
      );
      controller.dismissUndoAction();
      await _pumpFrames(tester, steps: 40);

      // 1. Tap frosted escrow block on 日用 -> opens lightweight Fixed-Bill detail card.
      final Finder escrowBlock =
          find.byKey(const ValueKey<String>('escrow_block_daily'));
      expect(escrowBlock, findsOneWidget);
      await tester.tap(escrowBlock);
      await _pumpFrames(tester, steps: 20);
      expect(
        find.byKey(const ValueKey<String>('escrow_pay_button_daily')),
        findsOneWidget,
      );
      expect(find.text('已支付'), findsOneWidget);
      expect(find.textContaining('话费宽带'), findsOneWidget);

      // Secondary action transitions cleanly to full Category Sheet (Budget tab).
      await tester.tap(
        find.byKey(const ValueKey<String>('escrow_open_category_daily')),
      );
      await _pumpFrames(tester, steps: 20);
      expect(find.byKey(const ValueKey<String>('cat_sheet_tab_budget')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('unseal_escrow_button_daily')), findsOneWidget);

      // Close category sheet, re-open lightweight escrow card, and confirm 已支付.
      Navigator.of(tester.element(find.byKey(const ValueKey<String>('cat_sheet_tab_budget')))).pop();
      await _pumpFrames(tester, steps: 20);
      await tester.tap(escrowBlock);
      await _pumpFrames(tester, steps: 20);

      // Confirm 已支付 -> unseals ¥59 without double-deducting!
      await tester.tap(
        find.byKey(const ValueKey<String>('escrow_pay_button_daily')),
      );
      await _pumpFrames(tester);
      expect(find.text('1,417.32'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('global_undo_banner')), findsOneWidget);
      expect(find.textContaining('账单已支付'), findsOneWidget);

      // 2. Tap regular tube (吃饭) -> opens Category Sheet directly on Budget tab.
      await tester.tap(find.byKey(const ValueKey<String>('capsule_tube_food')));
      await _pumpFrames(tester, steps: 20);
      expect(find.byKey(const ValueKey<String>('cat_sheet_tab_budget')), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const ValueKey<String>('cat_sheet_tab_budget')))).pop();
      await _pumpFrames(tester, steps: 20);

      // 3. Tap 吃饭 label -> opens unified sheet on 分类明细 tab.
      await tester.tap(find.byKey(const ValueKey<String>('rotary_label_food')));
      await _pumpFrames(tester, steps: 20);
      expect(find.byKey(const ValueKey<String>('cat_sheet_tab_details')), findsOneWidget);
      expect(find.text('外卖黄焖鸡米饭'), findsOneWidget);

      // Close sheet and clear undo timer.
      Navigator.of(tester.element(find.text('外卖黄焖鸡米饭'))).pop();
      await _pumpFrames(tester, steps: 20);
      await tester.tap(find.byKey(const ValueKey<String>('global_undo_button')));
      await _pumpFrames(tester, steps: 20);
    });

    testWidgets('navigates Ledger (search/grouping/edit), Statistics (6 cards), and Settings (theme switch)',
        (WidgetTester tester) async {
      final ProviderContainer container = await pumpApp(tester);
      final Stage1MachineController controller =
          container.read(stage1MachineControllerProvider.notifier);
      controller.addExactTransaction(
        categoryId: 'food',
        amount: Money.fromDecimalString('8.50'),
        occurredAt: DateTime(2026, 12, 11, 8, 15),
        note: '早餐豆浆包子',
      );
      controller.addExactTransaction(
        categoryId: 'snack',
        amount: const Money.fromMajor(16),
        occurredAt: DateTime(2026, 12, 12, 15, 30),
        note: '芋泥波波奶茶',
      );
      controller.dismissUndoAction();
      await _pumpFrames(tester, steps: 40);

      // 1. Switch to ② 流水.
      await tester.tap(find.byKey(const ValueKey<String>('nav_tab_ledger')));
      await _pumpFrames(tester, steps: 15);
      expect(find.text('今天'), findsOneWidget);
      expect(find.text('昨天'), findsOneWidget);
      expect(find.text('芋泥波波奶茶'), findsOneWidget);

      // Search filters transactions live.
      await tester.tap(find.byKey(const ValueKey<String>('ledger_search_toggle')));
      await _pumpFrames(tester, steps: 10);
      await tester.enterText(
        find.byKey(const ValueKey<String>('ledger_search_input')),
        '奶茶',
      );
      await _pumpFrames(tester, steps: 10);
      expect(find.text('芋泥波波奶茶'), findsOneWidget);
      expect(find.text('早餐豆浆包子'), findsNothing);

      // 2. Switch to ③ 统计 and verify all core & secondary analytics modules render cleanly.
      await tester.tap(find.byKey(const ValueKey<String>('nav_tab_stats')));
      await _pumpFrames(tester, steps: 15);
      expect(find.byKey(const ValueKey<String>('stats_tier1_hero')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('stats_card_pace')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('stats_card_category_share')), findsOneWidget);

      final Finder statsScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('stats_card_daily')),
        260,
        scrollable: statsScrollable,
      );
      expect(
        find.byKey(const ValueKey<String>('stats_card_daily')),
        findsOneWidget,
      );

      // Expand collapsible secondary analytics section and verify all 4 cards.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('stats_more_analytics_toggle')),
        260,
        scrollable: statsScrollable,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('stats_more_analytics_toggle')),
      );
      await _pumpFrames(tester, steps: 12);

      for (final String cardKey in <String>[
        'stats_card_mom',
        'stats_card_budget',
        'stats_card_monthly_trend',
        'stats_card_fixed_ratio',
      ]) {
        await tester.scrollUntilVisible(
          find.byKey(ValueKey<String>(cardKey)),
          260,
          scrollable: statsScrollable,
        );
        expect(find.byKey(ValueKey<String>(cardKey)), findsOneWidget);
      }

      // 3. Switch to ④ 设置 bottom tab and switch to dark theme via top-right toggle.
      await tester.tap(find.byKey(const ValueKey<String>('nav_tab_settings')));
      await _pumpFrames(tester, steps: 20);
      expect(
        find.byKey(const ValueKey<String>('settings_theme_toggle_button')),
        findsOneWidget,
      );
      expect(find.text('日间模式'), findsNothing);
      expect(find.text('暗黑模式'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('settings_theme_toggle_button')),
      );
      await _pumpFrames(tester, steps: 95);
      final Scaffold settingsScaffold =
          tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(
        settingsScaffold.backgroundColor,
        BuiltInThemeManifests.capsuleDark.palette.background,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders centered 390x844 phone frame cleanly on wide desktop viewport',
        (WidgetTester tester) async {
      await pumpApp(tester, surfaceSize: const Size(1280, 900));
      await _pumpFrames(tester, steps: 60);

      expect(find.text('CAPSULE 账本'), findsOneWidget);
      expect(find.text('1,500'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('defaults top bar to 上月/本月/下月 and lets user pick any arbitrary year/month',
        (WidgetTester tester) async {
      await pumpApp(tester);
      await _pumpFrames(tester, steps: 40);

      // Compact stepper window: ‹ · 12月 ⌄ · ›
      expect(find.byKey(const ValueKey<String>('month_tab_0')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('month_tab_1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('month_tab_2')), findsOneWidget);
      expect(find.text('12月'), findsOneWidget);

      // Tap prev arrow -> jumps to 11月; tap next arrow -> returns to 12月.
      await tester.tap(find.byKey(const ValueKey<String>('month_tab_0')));
      await _pumpFrames(tester, steps: 20);
      expect(find.text('11月'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('month_tab_2')));
      await _pumpFrames(tester, steps: 20);
      expect(find.text('12月'), findsOneWidget);

      // Tap active center pill (12月) -> opens Month Picker Sheet.
      await tester.tap(find.byKey(const ValueKey<String>('month_tab_1')));
      await _pumpFrames(tester, steps: 20);
      expect(
        find.byKey(const ValueKey<String>('month_picker_sheet')),
        findsOneWidget,
      );
      expect(find.text('2026 年'), findsOneWidget);

      // Navigate to 2025年8月.
      await tester.tap(
        find.byKey(const ValueKey<String>('month_picker_prev_year')),
      );
      await _pumpFrames(tester, steps: 10);
      expect(find.text('2025 年'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('month_picker_cell_2025_8')),
      );
      await _pumpFrames(tester, steps: 40);

      // Top compact stepper displays 25/8月 and steps cleanly to 25/7月 / 25/8月.
      expect(find.text('25/8月'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('month_tab_0')));
      await _pumpFrames(tester, steps: 20);
      expect(find.text('25/7月'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('month_tab_2')));
      await _pumpFrames(tester, steps: 20);
      expect(find.text('25/8月'), findsOneWidget);

      // Tap center pill again and click 回到本月 -> returns to 12月 baseline.
      await tester.tap(find.byKey(const ValueKey<String>('month_tab_1')));
      await _pumpFrames(tester, steps: 20);
      await tester.tap(
        find.byKey(const ValueKey<String>('month_picker_back_to_current')),
      );
      await _pumpFrames(tester, steps: 40);

      expect(find.text('12月'), findsOneWidget);
      expect(find.text('1,500'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Settings omits removed sections and updates monthly total budget',
        (WidgetTester tester) async {
      await pumpApp(tester);
      await _pumpFrames(tester, steps: 40);

      await tester.tap(find.byKey(const ValueKey<String>('nav_tab_settings')));
      await _pumpFrames(tester, steps: 20);

      // Removed sections and inline light/dark switcher must not appear.
      expect(find.text('机台配置'), findsNothing);
      expect(find.text('实验室与演示工具'), findsNothing);
      expect(find.text('日间模式'), findsNothing);
      expect(find.text('暗黑模式'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('settings_theme_toggle_button')),
        findsOneWidget,
      );

      // Monthly total budget card is visible and editable.
      final Finder budgetCard =
          find.byKey(const ValueKey<String>('settings_monthly_budget_card'));
      expect(budgetCard, findsOneWidget);
      expect(find.text('¥1,500'), findsOneWidget);

      await tester.tap(budgetCard);
      await _pumpFrames(tester, steps: 15);

      final Finder input =
          find.byKey(const ValueKey<String>('monthly_budget_input'));
      expect(input, findsOneWidget);
      await tester.enterText(input, '3000');
      await _pumpFrames(tester, steps: 5);

      await tester.tap(
        find.byKey(const ValueKey<String>('monthly_budget_save_button')),
      );
      await _pumpFrames(tester, steps: 20);

      expect(find.text('¥3,000'), findsOneWidget);

      // Return to machine tab and verify remaining budget increased to ¥3,000.
      await tester.tap(find.byKey(const ValueKey<String>('nav_tab_machine')));
      await _pumpFrames(tester, steps: 40);

      expect(find.text('3,000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('top-right Ink Drop theme toggle flips light <-> dark smoothly with overlay',
        (WidgetTester tester) async {
      await pumpApp(tester);
      await _pumpFrames(tester, steps: 40);

      final Finder toggleButton =
          find.byKey(const ValueKey<String>('top_theme_toggle_button'));
      expect(toggleButton, findsOneWidget);

      // Tap once -> ink-drop overlay appears and flips to dark theme.
      await tester.tap(toggleButton);
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const ValueKey<String>('ink_drop_theme_overlay')),
        findsOneWidget,
      );

      // Advance past the 2.06s ink-drop transition.
      await _pumpFrames(tester, steps: 95);
      expect(
        find.byKey(const ValueKey<String>('ink_drop_theme_overlay')),
        findsNothing,
      );
      final Scaffold darkScaffold =
          tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(
        darkScaffold.backgroundColor,
        BuiltInThemeManifests.capsuleDark.palette.background,
      );

      // Tap again -> flips back to light theme cleanly.
      await tester.tap(toggleButton);
      await _pumpFrames(tester, steps: 95);
      final Scaffold lightScaffold =
          tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(
        lightScaffold.backgroundColor,
        BuiltInThemeManifests.capsuleLight.palette.background,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
