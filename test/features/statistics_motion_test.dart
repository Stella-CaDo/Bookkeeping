import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';
import 'package:capsule_ledger/domain/services/ledger_analytics.dart';
import 'package:capsule_ledger/features/statistics/widgets/stats_motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/sample_ledger_fixtures.dart';

void main() {
  group('StatsMotionSpec', () {
    test('rolls Money, percentages, and integer counts from zero to exact target', () {
      const Money decimalTarget = Money(81648); // ¥816.48
      expect(StatsMotionSpec.formatRollingMoney(decimalTarget, 0.0), '¥0.00');
      expect(StatsMotionSpec.formatRollingMoney(decimalTarget, 1.0), '¥816.48');

      final Money mid = StatsMotionSpec.rollMoney(decimalTarget, 0.5);
      expect(mid.minorUnits, greaterThan(0));
      expect(mid.minorUnits, lessThan(decimalTarget.minorUnits));

      const Money wholeTarget = Money(150000); // ¥1,500
      expect(StatsMotionSpec.formatRollingMoney(wholeTarget, 0.0), '¥0');
      expect(StatsMotionSpec.formatRollingMoney(wholeTarget, 1.0), '¥1,500');

      expect(StatsMotionSpec.formatRollingPercent(0.425, 0.0), '0.0%');
      expect(StatsMotionSpec.formatRollingPercent(0.425, 1.0), '42.5%');
      expect(StatsMotionSpec.rollInt(16, 0.0), 0);
      expect(StatsMotionSpec.rollInt(16, 1.0), 16);
    });

    test('staggers bar rise from zero left-to-right and settles cleanly at 1.0', () {
      expect(
        StatsMotionSpec.barRiseEase(0.0, index: 0, totalCount: 10),
        0.0,
      );
      final double firstAtQuarter =
          StatsMotionSpec.barRiseEase(0.25, index: 0, totalCount: 10);
      final double lastAtQuarter =
          StatsMotionSpec.barRiseEase(0.25, index: 9, totalCount: 10);
      expect(firstAtQuarter, greaterThan(lastAtQuarter));
      expect(
        StatsMotionSpec.barRiseEase(1.0, index: 9, totalCount: 10),
        1.0,
      );
    });
  });

  group('ViewportRevealCard', () {
    testWidgets('waits for page visibility and viewport entry before animating', (
      WidgetTester tester,
    ) async {
      final ScrollController scrollController = ScrollController();
      final GlobalKey viewportKey = GlobalKey();
      addTearDown(scrollController.dispose);

      double topCardProgress = -1.0;
      double bottomCardProgress = -1.0;
      bool pageVisible = false;
      late StateSetter updateHost;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              updateHost = setState;
              return Scaffold(
                body: SizedBox(
                  key: viewportKey,
                  width: 390,
                  height: 500,
                  child: ListView(
                    controller: scrollController,
                    children: <Widget>[
                      ViewportRevealCard(
                        viewportKey: viewportKey,
                        scrollListenable: scrollController,
                        isPageVisible: pageVisible,
                        resetToken: '2026-12_0',
                        duration: const Duration(milliseconds: 400),
                        builder: (BuildContext context, double p) {
                          topCardProgress = p;
                          return const SizedBox(
                            key: ValueKey<String>('reveal_top'),
                            height: 200,
                          );
                        },
                      ),
                      const SizedBox(height: 600),
                      ViewportRevealCard(
                        viewportKey: viewportKey,
                        scrollListenable: scrollController,
                        isPageVisible: pageVisible,
                        resetToken: '2026-12_0',
                        duration: const Duration(milliseconds: 400),
                        builder: (BuildContext context, double p) {
                          bottomCardProgress = p;
                          return const SizedBox(
                            key: ValueKey<String>('reveal_bottom'),
                            height: 200,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // While page is hidden (offstage tab), nothing starts animating.
      expect(topCardProgress, 0.0);

      // Reveal page -> top card animates, bottom card stays unrevealed offscreen.
      updateHost(() {
        pageVisible = true;
      });
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(topCardProgress, greaterThan(0.0));
      expect(topCardProgress, lessThan(1.0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(topCardProgress, 1.0);
      expect(bottomCardProgress, lessThanOrEqualTo(0.0));

      // Scroll bottom card into viewport like a real user swipe -> now it starts
      // from 0 and grows to 1!
      await tester.drag(find.byType(ListView), const Offset(0, -480));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(bottomCardProgress, greaterThan(0.0));
      expect(bottomCardProgress, lessThan(1.0));

      await tester.pump(const Duration(milliseconds: 300));
      expect(bottomCardProgress, 1.0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps revealed cards settled on revisit and only replays when resetToken changes', (
      WidgetTester tester,
    ) async {
      final ScrollController scrollController = ScrollController();
      final GlobalKey viewportKey = GlobalKey();
      addTearDown(scrollController.dispose);

      double progress = -1.0;
      bool pageVisible = true;
      String token = '2026-12';
      late StateSetter updateHost;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              updateHost = setState;
              return Scaffold(
                body: SizedBox(
                  key: viewportKey,
                  width: 390,
                  height: 500,
                  child: ListView(
                    controller: scrollController,
                    children: <Widget>[
                      ViewportRevealCard(
                        viewportKey: viewportKey,
                        scrollListenable: scrollController,
                        isPageVisible: pageVisible,
                        resetToken: token,
                        duration: const Duration(milliseconds: 300),
                        builder: (BuildContext context, double p) {
                          progress = p;
                          return const SizedBox(height: 160);
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(progress, 1.0);

      // Leave tab and return for the same month -> stays settled at 1.0 (no full collapse).
      updateHost(() => pageVisible = false);
      await tester.pump();
      updateHost(() => pageVisible = true);
      await tester.pump();
      expect(progress, 1.0);

      // Switch to a different month (resetToken changes) -> replays from 0 -> 1.
      updateHost(() => token = '2026-11');
      await tester.pump();
      await tester.pump();
      expect(progress, lessThan(1.0));
      await tester.pump(const Duration(milliseconds: 350));
      expect(progress, 1.0);
    });
  });

  group('LedgerAnalytics same-period MoM & 3-tier metrics', () {
    test('compares in-progress December against November same-period (1-12日) rather than full November', () {
      const LedgerAnalytics analytics = LedgerAnalytics();
      final List<MonthlyBudgetSnapshot> months = <MonthlyBudgetSnapshot>[
        SampleLedgerFixtures.buildNovemberSnapshot(),
        SampleLedgerFixtures.buildDecemberSnapshot(),
        SampleLedgerFixtures.buildJanuarySnapshot(),
      ];

      final MonthlyAnalyticsReport decReport = analytics.buildFullReport(
        months: months,
        activeMonthIndex: 1,
        referenceDate: SampleLedgerFixtures.referenceDate, // 2026-12-12
      );

      expect(decReport.isCurrentMonth, isTrue);
      expect(decReport.remainingDays, 20);
      expect(decReport.monthTimeProgress, closeTo(12 / 31, 1e-6));
      expect(decReport.largestExpense, isNotNull);
      expect(decReport.largestExpense!.amount, const Money.fromMajor(278));
      expect(decReport.overspentCategories.map((CategorySpendSlice s) => s.category.id), <String>['clothes']);

      // Same-period comparison: Dec 1-12 vs Nov 1-12 (NOT full Nov ¥1,268.50!).
      final MonthOverMonthComparison mom = decReport.monthOverMonth;
      expect(mom.isSamePeriodComparison, isTrue);
      expect(mom.comparisonPeriodDays, 12);
      expect(mom.previousFullMonthSpent, const Money.fromMinor(126850));
      expect(mom.previousSamePeriodSpent.minorUnits, lessThan(mom.previousFullMonthSpent.minorUnits));
      expect(mom.previousSpent, mom.previousSamePeriodSpent);
      expect(mom.deltaAmount, mom.currentSpent - mom.previousSamePeriodSpent);
    });
  });
}
