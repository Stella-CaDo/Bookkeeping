import 'dart:async';

import 'package:capsule_ledger/app/app.dart';
import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final pack in [
    BuiltInThemeManifests.capsuleSilver,
    BuiltInThemeManifests.capsuleSilverDark,
    BuiltInThemeManifests.capsuleCrystal,
    BuiltInThemeManifests.capsuleCrystalDark,
  ]) {
    test('Load ${pack.id} from assets without fallback', () async {
      final registry = ThemePackRegistry();
      final loaded = await registry.activatePack(pack.id, allowFallback: false);
      expect(loaded.id, pack.id);
      expect(loaded.brightness, pack.brightness);
      expect(loaded.palette.finish, pack.palette.finish);
      expect(loaded.palette.capsuleColors, pack.palette.capsuleColors);
      expect(loaded.isSpecial, isTrue);
      expect(loaded.layout.visibleTubeCount, 6);
    });
  }

  for (final size in const [Size(390, 844), Size(360, 640)]) {
    testWidgets(
        'Switch all 6 material x brightness themes, preserve pending tray and restore selection $size',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
      });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final storage = MemoryLedgerStorage();
      ProviderContainer createContainer() => ProviderContainer(
            overrides: [ledgerStorageProvider.overrideWithValue(storage)],
          );
      final container = createContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const CapsuleLedgerApp(),
        ),
      );
      Future<void> advance() async {
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 70));
        }
      }

      Future<void> tap(String key, {bool waitForInkFlip = false}) async {
        final finder = find.byKey(ValueKey<String>(key));
        if (finder.hitTestable().evaluate().isEmpty) {
          await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
          await tester.pump();
        }
        await tester.tap(finder);
        await advance();
        if (waitForInkFlip) {
          for (int i = 0; i < 36; i++) {
            await tester.pump(const Duration(milliseconds: 70));
          }
        }
      }

      await advance();
      await tap('rotary_knob_food');
      final pending =
          container.read(stage1MachineControllerProvider).pendingTrayTotal;
      expect(pending.minorUnits, greaterThan(0));

      // Verify all 6 orthogonal combinations using the 3 finish cards +
      // top-right light/dark toggle button:
      // silver light -> silver dark -> crystal dark -> crystal light ->
      // original light -> original dark -> crystal dark (final persisted check)
      final List<(String tapKey, String expectedId, bool visitAllTabs)> steps =
          <(String, String, bool)>[
        ('settings_theme_silver', 'capsule_silver', true),
        ('settings_theme_toggle_button', 'capsule_silver_dark', true),
        ('settings_theme_crystal', 'capsule_crystal_dark', true),
        ('settings_theme_toggle_button', 'capsule_crystal', true),
        ('settings_theme_original', 'capsule_light', false),
        ('settings_theme_toggle_button', 'capsule_dark', false),
        ('settings_theme_crystal', 'capsule_crystal_dark', false),
      ];

      for (final (tapKey, expectedId, visitAllTabs) in steps) {
        await tap('nav_tab_settings');
        await tap(
          tapKey,
          waitForInkFlip: tapKey == 'settings_theme_toggle_button',
        );
        expect(container.read(activeThemeProvider).id, expectedId);
        expect(
          await storage.readString(ActiveThemeController.storageKey),
          expectedId,
        );
        if (visitAllTabs) {
          await tap('nav_tab_ledger');
          await tap('nav_tab_stats');
        }
        await tap('nav_tab_machine');
        expect(
          container.read(stage1MachineControllerProvider).pendingTrayTotal,
          pending,
        );
        expect(tester.takeException(), isNull);
      }

      // Top-right Ink Drop toggle on Crystal Dark flips to Crystal Light
      // without dropping the Crystal finish (do not await real AssetBundle I/O
      // inside FakeAsync; sync state updates immediately).
      unawaited(container.read(activeThemeProvider.notifier).toggleLightDark());
      await advance();
      expect(container.read(activeThemeProvider).id, 'capsule_crystal');
      unawaited(container.read(activeThemeProvider.notifier).toggleLightDark());
      await advance();
      expect(container.read(activeThemeProvider).id, 'capsule_crystal_dark');

      // Persisted restore check on fresh container
      final restored = createContainer();
      addTearDown(restored.dispose);
      restored.read(activeThemeProvider);
      await advance();
      expect(restored.read(activeThemeProvider).id, 'capsule_crystal_dark');
      expect(restored.read(activeThemeProvider).isCrystal, isTrue);
      expect(restored.read(activeThemeProvider).isDark, isTrue);
    });
  }
}
