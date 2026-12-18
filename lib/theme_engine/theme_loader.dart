import 'dart:async';

import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Registration metadata for an available theme pack.
class ThemePackDescriptor {
  /// Creates a [ThemePackDescriptor].
  const ThemePackDescriptor({
    required this.id,
    required this.displayName,
    required this.manifestAssetPath,
    required this.brightness,
    this.mediumType = ThemeMediumType.discreteCapsule,
  });

  /// Unique theme pack identifier (e.g. `'capsule_light'`).
  final String id;

  /// Human-readable pack name shown in the theme picker.
  final String displayName;

  /// Flutter asset path to the pack's `theme_manifest.json`.
  final String manifestAssetPath;

  /// Default brightness of this theme pack.
  final Brightness brightness;

  /// Physical interaction medium of this theme pack.
  final ThemeMediumType mediumType;
}

/// Loads and parses [ThemeManifest] files from Flutter's [AssetBundle].
class ThemeLoader {
  /// Creates a [ThemeLoader] using [bundle] (defaults to [rootBundle]).
  ThemeLoader({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;

  /// Builds the canonical manifest asset path for a given theme [packId].
  static String manifestPathForPack(String packId) =>
      'assets/themes/$packId/theme_manifest.json';

  /// Loads and parses a [ThemeManifest] from [assetPath].
  Future<ThemeManifest> loadFromAsset(String assetPath) async {
    final String rawJson = await _bundle.loadString(assetPath);
    return parseJsonString(rawJson);
  }

  /// Loads and parses a [ThemeManifest] by its registered [packId].
  Future<ThemeManifest> loadByPackId(String packId) {
    return loadFromAsset(manifestPathForPack(packId));
  }

  /// Parses an already-loaded JSON string into a [ThemeManifest].
  ThemeManifest parseJsonString(String rawJson) =>
      ThemeManifest.fromJsonString(rawJson);
}

/// Built-in synchronous fallback manifests mirroring the Stage 0 Light and Dark
/// jelly-capsule packs so initial frames and headless tests render immediately
/// while async asset hydration runs.
abstract final class BuiltInThemeManifests {
  /// Default light pack identifier.
  static const String capsuleLightId = 'capsule_light';

  /// Default dark pack identifier.
  static const String capsuleDarkId = 'capsule_dark';

  /// Built-in fallback matching `assets/themes/capsule_light/theme_manifest.json`.
  static final ThemeManifest capsuleLight = ThemeManifest(
    schemaVersion: '1.0.0',
    id: capsuleLightId,
    name: '果冻胶囊 · 浅色',
    brightness: Brightness.light,
    mediumType: ThemeMediumType.discreteCapsule,
    referenceCanvas: const ThemeReferenceCanvas(width: 390, height: 844),
    palette: ThemePalette(
      background: const Color(0xFFFAF3EA),
      surface: const Color(0xFFFFFBF5),
      surfaceElevated: const Color(0xFFF4E9DC),
      housingPrimary: const Color(0xFFF3E8DA),
      housingMetallic: const Color(0xFFDFCEBC),
      textPrimary: const Color(0xFF3A2B20),
      textSecondary: const Color(0xFF8A7665),
      overspendRed: const Color(0xFFC94A3F),
      overspendBg: const Color(0xFFFBEAE6),
      accentBlue: const Color(0xFFDF7B32),
      successGreen: const Color(0xFF4F9B6E),
      acrylicTint: const Color(0x24FFFBF5),
      acrylicHighlight: const Color(0xD8FFFFFF),
      capsuleColors: const <CapsuleColorKey, Color>{
        CapsuleColorKey.mint: Color(0xFF8ECA86),
        CapsuleColorKey.peach: Color(0xFFF39365),
        CapsuleColorKey.sky: Color(0xFF72B6EA),
        CapsuleColorKey.sage: Color(0xFFF2C656),
        CapsuleColorKey.rose: Color(0xFFEE8D9B),
        CapsuleColorKey.lavender: Color(0xFFC593E8),
      },
    ),
    layout: _sharedCapsuleLayout,
    physics: _sharedCapsulePhysics,
    layers: _sharedCapsuleLayers,
    audio: _sharedCapsuleAudio,
  );

  /// Built-in fallback matching `assets/themes/capsule_dark/theme_manifest.json`.
  static final ThemeManifest capsuleDark = ThemeManifest(
    schemaVersion: '1.0.0',
    id: capsuleDarkId,
    name: '果冻胶囊 · 石墨黑',
    brightness: Brightness.dark,
    mediumType: ThemeMediumType.discreteCapsule,
    referenceCanvas: const ThemeReferenceCanvas(width: 390, height: 844),
    palette: ThemePalette(
      background: const Color(0xFF141214),
      surface: const Color(0xFF1E1B1E),
      surfaceElevated: const Color(0xFF272327),
      housingPrimary: const Color(0xFF1B181B),
      housingMetallic: const Color(0xFF3E373C),
      textPrimary: const Color(0xFFF6EFE7),
      textSecondary: const Color(0xFFA89C92),
      overspendRed: const Color(0xFFE8635A),
      overspendBg: const Color(0xFF3B1E1F),
      accentBlue: const Color(0xFFE88842),
      successGreen: const Color(0xFF5DC28C),
      acrylicTint: const Color(0x1CEADFD5),
      acrylicHighlight: const Color(0x62F5E8DC),
      capsuleColors: const <CapsuleColorKey, Color>{
        CapsuleColorKey.mint: Color(0xFF7ECA76),
        CapsuleColorKey.peach: Color(0xFFF49567),
        CapsuleColorKey.sky: Color(0xFF6CB3EB),
        CapsuleColorKey.sage: Color(0xFFF0C354),
        CapsuleColorKey.rose: Color(0xFFEE8A99),
        CapsuleColorKey.lavender: Color(0xFFC18FE6),
      },
    ),
    layout: _sharedCapsuleLayout,
    physics: _sharedCapsulePhysics,
    layers: _sharedCapsuleLayers,
    audio: _sharedCapsuleAudio,
  );

  static const String capsuleSilverId = 'capsule_silver';
  static final ThemeManifest capsuleSilver = ThemeManifest(
    schemaVersion: '1.0.0',
    id: capsuleSilverId,
    name: '精密银色',
    brightness: Brightness.light,
    mediumType: ThemeMediumType.discreteCapsule,
    referenceCanvas: const ThemeReferenceCanvas(width: 390, height: 844),
    palette: ThemePalette(
      finish: HousingFinish.silver,
      background: const Color(0xFFD0D2D6),
      surface: const Color(0xFFE7E8EA),
      surfaceElevated: const Color(0xFFD6D7DB),
      housingPrimary: const Color(0xFFCACBD0),
      housingMetallic: const Color(0xFF989BA3),
      textPrimary: const Color(0xFF0C0D10),
      textSecondary: const Color(0xFF414349),
      overspendRed: const Color(0xFFC72219),
      overspendBg: const Color(0xFFFCE6E4),
      accentBlue: const Color(0xFFE74208),
      successGreen: const Color(0xFF117655),
      acrylicTint: const Color(0x36E6EAF1),
      acrylicHighlight: const Color(0xEFFFFFFF),
      capsuleColors: const <CapsuleColorKey, Color>{
        CapsuleColorKey.mint: Color(0xFF64CC9D),
        CapsuleColorKey.peach: Color(0xFFF48665),
        CapsuleColorKey.sky: Color(0xFF51A6E7),
        CapsuleColorKey.sage: Color(0xFFF2BB40),
        CapsuleColorKey.rose: Color(0xFFF9719C),
        CapsuleColorKey.lavender: Color(0xFFA976EC),
      },
    ),
    layout: _sharedCapsuleLayout,
    physics: _sharedCapsulePhysics,
    layers: _sharedCapsuleLayers,
    audio: _sharedCapsuleAudio,
  );

  static const String capsuleSilverDarkId = 'capsule_silver_dark';
  static final ThemeManifest capsuleSilverDark = ThemeManifest(
    schemaVersion: '1.0.0',
    id: capsuleSilverDarkId,
    name: '精密银色 · 暗黑',
    brightness: Brightness.dark,
    mediumType: ThemeMediumType.discreteCapsule,
    referenceCanvas: const ThemeReferenceCanvas(width: 390, height: 844),
    palette: ThemePalette(
      finish: HousingFinish.silver,
      background: const Color(0xFF14161A),
      surface: const Color(0xFF1D2026),
      surfaceElevated: const Color(0xFF262A32),
      housingPrimary: const Color(0xFF1A1D23),
      housingMetallic: const Color(0xFF464B56),
      textPrimary: const Color(0xFFF2F4F8),
      textSecondary: const Color(0xFF9DA4B2),
      overspendRed: const Color(0xFFF25449),
      overspendBg: const Color(0xFF3A1B1C),
      accentBlue: const Color(0xFFFF6224),
      successGreen: const Color(0xFF34C78E),
      acrylicTint: const Color(0x24B8C4D8),
      acrylicHighlight: const Color(0x6CE8EEF8),
      capsuleColors: const <CapsuleColorKey, Color>{
        CapsuleColorKey.mint: Color(0xFF5AD4A0),
        CapsuleColorKey.peach: Color(0xFFFA8A66),
        CapsuleColorKey.sky: Color(0xFF55AEF2),
        CapsuleColorKey.sage: Color(0xFFF5C144),
        CapsuleColorKey.rose: Color(0xFFFA759F),
        CapsuleColorKey.lavender: Color(0xFFB17DF4),
      },
    ),
    layout: _sharedCapsuleLayout,
    physics: _sharedCapsulePhysics,
    layers: _sharedCapsuleLayers,
    audio: _sharedCapsuleAudio,
  );

  static const String capsuleCrystalId = 'capsule_crystal';
  static final ThemeManifest capsuleCrystal = ThemeManifest(
    schemaVersion: '1.0.0',
    id: capsuleCrystalId,
    name: '透明水晶',
    brightness: Brightness.light,
    mediumType: ThemeMediumType.discreteCapsule,
    referenceCanvas: const ThemeReferenceCanvas(width: 390, height: 844),
    palette: ThemePalette(
      finish: HousingFinish.crystal,
      background: const Color(0xFFD6DDFC),
      surface: const Color(0xFFF1F5FF),
      surfaceElevated: const Color(0xFFE2E9FF),
      housingPrimary: const Color(0xFFD4DCFF),
      housingMetallic: const Color(0xFF96A4E3),
      textPrimary: const Color(0xFF07144B),
      textSecondary: const Color(0xFF37457A),
      overspendRed: const Color(0xFFC71D43),
      overspendBg: const Color(0xFFFCE5F1),
      accentBlue: const Color(0xFF3946E6),
      successGreen: const Color(0xFF076E74),
      acrylicTint: const Color(0x47E7F6FF),
      acrylicHighlight: const Color(0xF5FFFFFF),
      capsuleColors: const <CapsuleColorKey, Color>{
        CapsuleColorKey.mint: Color(0xFF45E1CA),
        CapsuleColorKey.peach: Color(0xFFFF8667),
        CapsuleColorKey.sky: Color(0xFF23AAFF),
        CapsuleColorKey.sage: Color(0xFFF6B72B),
        CapsuleColorKey.rose: Color(0xFFFF689D),
        CapsuleColorKey.lavender: Color(0xFFAF61FC),
      },
    ),
    layout: _sharedCapsuleLayout,
    physics: _sharedCapsulePhysics,
    layers: _sharedCapsuleLayers,
    audio: _sharedCapsuleAudio,
  );

  static const String capsuleCrystalDarkId = 'capsule_crystal_dark';
  static final ThemeManifest capsuleCrystalDark = ThemeManifest(
    schemaVersion: '1.0.0',
    id: capsuleCrystalDarkId,
    name: '透明水晶 · 暗黑',
    brightness: Brightness.dark,
    mediumType: ThemeMediumType.discreteCapsule,
    referenceCanvas: const ThemeReferenceCanvas(width: 390, height: 844),
    palette: ThemePalette(
      finish: HousingFinish.crystal,
      background: const Color(0xFF0E1122),
      surface: const Color(0xFF171B33),
      surfaceElevated: const Color(0xFF202646),
      housingPrimary: const Color(0xFF14182E),
      housingMetallic: const Color(0xFF49558A),
      textPrimary: const Color(0xFFEEF2FF),
      textSecondary: const Color(0xFF9CA8D6),
      overspendRed: const Color(0xFFFF5780),
      overspendBg: const Color(0xFF3A172A),
      accentBlue: const Color(0xFF6A78FF),
      successGreen: const Color(0xFF2ED3C6),
      acrylicTint: const Color(0x2EB6D6FF),
      acrylicHighlight: const Color(0x76E6F4FF),
      capsuleColors: const <CapsuleColorKey, Color>{
        CapsuleColorKey.mint: Color(0xFF4AE5CE),
        CapsuleColorKey.peach: Color(0xFFFF8D6E),
        CapsuleColorKey.sky: Color(0xFF3DB5FF),
        CapsuleColorKey.sage: Color(0xFFFAC13D),
        CapsuleColorKey.rose: Color(0xFFFF70A4),
        CapsuleColorKey.lavender: Color(0xFFB873FF),
      },
    ),
    layout: _sharedCapsuleLayout,
    physics: _sharedCapsulePhysics,
    layers: _sharedCapsuleLayers,
    audio: _sharedCapsuleAudio,
  );

  /// Maps any `(finish, brightness)` combination to its canonical built-in pack ID.
  static String packIdFor(HousingFinish finish, Brightness brightness) {
    final bool dark = brightness == Brightness.dark;
    return switch (finish) {
      HousingFinish.original => dark ? capsuleDarkId : capsuleLightId,
      HousingFinish.silver => dark ? capsuleSilverDarkId : capsuleSilverId,
      HousingFinish.crystal => dark ? capsuleCrystalDarkId : capsuleCrystalId,
    };
  }

  /// Resolves the built-in [ThemeManifest] for any `(finish, brightness)` pair.
  static ThemeManifest manifestFor(HousingFinish finish, Brightness brightness) {
    final bool dark = brightness == Brightness.dark;
    return switch (finish) {
      HousingFinish.original => dark ? capsuleDark : capsuleLight,
      HousingFinish.silver => dark ? capsuleSilverDark : capsuleSilver,
      HousingFinish.crystal => dark ? capsuleCrystalDark : capsuleCrystal,
    };
  }

  static const ThemeLayout _sharedCapsuleLayout = ThemeLayout(
    visibleTubeCount: 6,
    tubeWidth: 54,
    tubeHeight: 296,
    tubeGap: 6,
    knobDiameter: 42,
    trayHeight: 76,
    headerHeight: 78,
    dispenseNozzleOffsetY: 292,
  );

  static const ThemePhysics _sharedCapsulePhysics = ThemePhysics(
    gravityY: 18.0,
    capsuleRadius: 11.5,
    capsuleRestitution: 0.28,
    capsuleFriction: 0.35,
    maxVisualCapsulesPerTube: 16,
    maxActiveEscrowDropCapsules: 16,
    sleepVelocityThreshold: 0.08,
    sleepDelayMs: 500,
    gyroGravityScale: 6.5,
  );

  static final ThemeLayers _sharedCapsuleLayers = ThemeLayers(
    l1MachineBack: 'layers/l1_machine_back.png',
    l1TubeBack: 'layers/l1_tube_back.png',
    l1TrayBack: 'layers/l1_tray_back.png',
    l2EscrowBlock: 'layers/l2_escrow_block.png',
    l2OverspendTag: 'layers/l2_overspend_tag.png',
    l3TubeFrontGlass: 'layers/l3_tube_front_glass.png',
    l3ScaleTicks: 'layers/l3_scale_ticks.png',
    l3TrayFrontGlass: 'layers/l3_tray_front_glass.png',
    knobDial: 'layers/knob_dial.png',
    capsuleSprites: const <CapsuleColorKey, List<String>>{
      CapsuleColorKey.mint: <String>[
        'sprites/capsule_mint_01.png',
        'sprites/capsule_mint_02.png',
        'sprites/capsule_mint_03.png',
      ],
      CapsuleColorKey.peach: <String>[
        'sprites/capsule_peach_01.png',
        'sprites/capsule_peach_02.png',
        'sprites/capsule_peach_03.png',
      ],
      CapsuleColorKey.sky: <String>[
        'sprites/capsule_sky_01.png',
        'sprites/capsule_sky_02.png',
        'sprites/capsule_sky_03.png',
      ],
      CapsuleColorKey.sage: <String>[
        'sprites/capsule_sage_01.png',
        'sprites/capsule_sage_02.png',
        'sprites/capsule_sage_03.png',
      ],
      CapsuleColorKey.rose: <String>[
        'sprites/capsule_rose_01.png',
        'sprites/capsule_rose_02.png',
        'sprites/capsule_rose_03.png',
      ],
      CapsuleColorKey.lavender: <String>[
        'sprites/capsule_lavender_01.png',
        'sprites/capsule_lavender_02.png',
        'sprites/capsule_lavender_03.png',
      ],
    },
  );

  static const ThemeAudio _sharedCapsuleAudio = ThemeAudio(
    knobClick: 'audio/knob_click.wav',
    capsuleDrop: 'audio/capsule_drop.wav',
    capsuleCollide: 'audio/capsule_collide.wav',
    capsuleUndo: 'audio/capsule_undo.wav',
    trayCommit: 'audio/tray_commit.wav',
    escrowUnseal: 'audio/escrow_unseal.wav',
    receiptSlide: 'audio/receipt_slide.wav',
  );
}

/// Registry managing built-in and future skin packs, manifest caching, and
/// light/dark switching.
class ThemePackRegistry {
  /// Creates a [ThemePackRegistry] pre-populated with the built-in Light and Dark packs.
  ThemePackRegistry({
    ThemeLoader? loader,
    String initialPackId = BuiltInThemeManifests.capsuleLightId,
  })  : _loader = loader ?? ThemeLoader(),
        _activePackId = initialPackId {
    registerPack(
      ThemePackDescriptor(
        id: BuiltInThemeManifests.capsuleLightId,
        displayName: BuiltInThemeManifests.capsuleLight.name,
        manifestAssetPath: ThemeLoader.manifestPathForPack(
          BuiltInThemeManifests.capsuleLightId,
        ),
        brightness: Brightness.light,
      ),
      fallbackManifest: BuiltInThemeManifests.capsuleLight,
    );
    registerPack(
      ThemePackDescriptor(
        id: BuiltInThemeManifests.capsuleDarkId,
        displayName: BuiltInThemeManifests.capsuleDark.name,
        manifestAssetPath: ThemeLoader.manifestPathForPack(
          BuiltInThemeManifests.capsuleDarkId,
        ),
        brightness: Brightness.dark,
      ),
      fallbackManifest: BuiltInThemeManifests.capsuleDark,
    );
    for (final pack in [
      BuiltInThemeManifests.capsuleSilver,
      BuiltInThemeManifests.capsuleSilverDark,
      BuiltInThemeManifests.capsuleCrystal,
      BuiltInThemeManifests.capsuleCrystalDark,
    ]) {
      registerPack(
        ThemePackDescriptor(
          id: pack.id,
          displayName: pack.name,
          manifestAssetPath: ThemeLoader.manifestPathForPack(pack.id),
          brightness: pack.brightness,
        ),
        fallbackManifest: pack,
      );
    }
  }

  final ThemeLoader _loader;
  final Map<String, ThemePackDescriptor> _descriptors =
      <String, ThemePackDescriptor>{};
  final Map<String, ThemeManifest> _loadedManifests = <String, ThemeManifest>{};
  final Map<String, ThemeManifest> _fallbackManifests =
      <String, ThemeManifest>{};
  String _activePackId;

  /// Currently active theme pack ID.
  String get activePackId => _activePackId;

  /// All registered theme packs in insertion order.
  List<ThemePackDescriptor> get registeredPacks =>
      List<ThemePackDescriptor>.unmodifiable(_descriptors.values);

  /// Synchronously returns the best available [ThemeManifest] for [activePackId].
  ThemeManifest get activeManifest =>
      _loadedManifests[_activePackId] ??
      _fallbackManifests[_activePackId] ??
      BuiltInThemeManifests.capsuleLight;

  /// Registers a new theme pack (built-in or V1.5+ skin) for discovery and switching.
  void registerPack(
    ThemePackDescriptor descriptor, {
    ThemeManifest? fallbackManifest,
  }) {
    _descriptors[descriptor.id] = descriptor;
    if (fallbackManifest != null) {
      _fallbackManifests[descriptor.id] = fallbackManifest;
    }
  }

  /// Directly inserts an already-parsed [ThemeManifest] (useful for tests or
  /// downloaded remote theme packs).
  void registerLoadedManifest(ThemeManifest manifest) {
    _descriptors.putIfAbsent(
      manifest.id,
      () => ThemePackDescriptor(
        id: manifest.id,
        displayName: manifest.name,
        manifestAssetPath: ThemeLoader.manifestPathForPack(manifest.id),
        brightness: manifest.brightness,
        mediumType: manifest.mediumType,
      ),
    );
    _loadedManifests[manifest.id] = manifest;
  }

  /// Synchronously switches [activePackId] to [packId] and returns the best
  /// immediately available [ThemeManifest] (cached or built-in fallback).
  ThemeManifest selectPackSync(String packId) {
    final ThemePackDescriptor? descriptor = _descriptors[packId];
    if (descriptor == null) {
      throw ArgumentError.value(packId, 'packId', 'Unregistered theme pack');
    }
    _activePackId = packId;
    return activeManifest;
  }

  /// Activates [packId], loading its JSON manifest from assets if not yet cached.
  ///
  /// When [allowFallback] is `true`, asset-load failures gracefully fall back
  /// to a registered built-in manifest if one exists.
  Future<ThemeManifest> activatePack(
    String packId, {
    bool allowFallback = true,
  }) async {
    final ThemePackDescriptor? descriptor = _descriptors[packId];
    if (descriptor == null) {
      throw ArgumentError.value(packId, 'packId', 'Unregistered theme pack');
    }

    _activePackId = packId;
    final ThemeManifest? cached = _loadedManifests[packId];
    if (cached != null) {
      return cached;
    }

    try {
      final ThemeManifest loaded =
          await _loader.loadFromAsset(descriptor.manifestAssetPath);
      _loadedManifests[packId] = loaded;
      return loaded;
    } catch (_) {
      if (allowFallback && _fallbackManifests.containsKey(packId)) {
        return _fallbackManifests[packId]!;
      }
      rethrow;
    }
  }

  /// Switches between the Light and Dark variant of the currently active
  /// material finish in one call.
  Future<ThemeManifest> toggleLightDark({bool allowFallback = true}) {
    final Brightness nextBrightness =
        activeManifest.isDark ? Brightness.light : Brightness.dark;
    final String nextPackId = BuiltInThemeManifests.packIdFor(
      activeManifest.palette.finish,
      nextBrightness,
    );
    return activatePack(nextPackId, allowFallback: allowFallback);
  }
}

/// Riverpod provider exposing the shared [ThemePackRegistry].
final Provider<ThemePackRegistry> themePackRegistryProvider =
    Provider<ThemePackRegistry>((Ref ref) => ThemePackRegistry());

/// Riverpod controller managing the active [ThemeManifest] with instant
/// light/dark switching, persisted pack selection, and background JSON asset
/// hydration.
class ActiveThemeController extends Notifier<ThemeManifest> {
  /// Persistence key used in [LedgerStorage] for the active theme pack ID.
  static const String storageKey = 'active_theme_pack_id';

  bool _isDisposed = false;
  bool _userSelectedTheme = false;

  @override
  ThemeManifest build() {
    _isDisposed = false;
    _userSelectedTheme = false;
    ref.onDispose(() {
      _isDisposed = true;
    });
    final ThemePackRegistry registry = ref.watch(themePackRegistryProvider);
    final String initialPackId = registry.activePackId;
    unawaited(
      Future<void>.microtask(() => _hydratePersistedAndAsset(initialPackId)),
    );
    return registry.activeManifest;
  }

  /// Switches to a registered theme pack by [packId] immediately using its
  /// cached or built-in manifest, persists the choice, and hydrates from assets.
  Future<void> selectPack(String packId) async {
    _userSelectedTheme = true;
    final ThemePackRegistry registry = ref.read(themePackRegistryProvider);
    state = registry.selectPackSync(packId);
    unawaited(_persistPackId(packId));
    final ThemeManifest manifest = await registry.activatePack(packId);
    if (!_isDisposed &&
        registry.activePackId == packId &&
        !_isEquivalentManifest(state, manifest)) {
      state = manifest;
    }
  }

  /// Toggles between Light and Dark for the currently active material finish
  /// (`original`, `silver`, or `crystal`), preserving the user's chosen finish.
  Future<void> toggleLightDark() async {
    final Brightness nextBrightness =
        state.isDark ? Brightness.light : Brightness.dark;
    final String nextPackId = BuiltInThemeManifests.packIdFor(
      state.palette.finish,
      nextBrightness,
    );
    await selectPack(nextPackId);
  }

  /// Switches the material [finish] (`original`, `silver`, `crystal`) while
  /// keeping the current Light/Dark brightness mode intact.
  Future<void> selectFinish(HousingFinish finish) async {
    final String nextPackId = BuiltInThemeManifests.packIdFor(
      finish,
      state.brightness,
    );
    await selectPack(nextPackId);
  }

  /// Switches Light/Dark [brightness] while keeping the current material finish.
  Future<void> setBrightness(Brightness brightness) async {
    final String nextPackId = BuiltInThemeManifests.packIdFor(
      state.palette.finish,
      brightness,
    );
    await selectPack(nextPackId);
  }

  Future<void> _hydratePersistedAndAsset(String fallbackPackId) async {
    if (_isDisposed) {
      return;
    }

    String targetPackId = fallbackPackId;
    try {
      final LedgerStorage storage = ref.read(ledgerStorageProvider);
      final String? storedPackId = await storage.readString(storageKey);
      if (!_isDisposed &&
          !_userSelectedTheme &&
          storedPackId != null &&
          storedPackId.isNotEmpty) {
        final ThemePackRegistry registry = ref.read(themePackRegistryProvider);
        final bool isRegistered = registry.registeredPacks.any(
          (ThemePackDescriptor pack) => pack.id == storedPackId,
        );
        if (isRegistered) {
          targetPackId = storedPackId;
          state = registry.selectPackSync(storedPackId);
        }
      }
    } catch (_) {
      // Storage errors never block initial rendering or asset hydration.
    }

    if (!_isDisposed && !_userSelectedTheme) {
      await _hydrateFromAsset(targetPackId);
    }
  }

  Future<void> _persistPackId(String packId) async {
    try {
      await ref.read(ledgerStorageProvider).writeString(storageKey, packId);
    } catch (_) {
      // Safe no-op when storage cannot write.
    }
  }

  Future<void> _hydrateFromAsset(String packId) async {
    if (_isDisposed) {
      return;
    }
    final ThemePackRegistry registry = ref.read(themePackRegistryProvider);
    final ThemeManifest manifest = await registry.activatePack(packId);
    if (!_isDisposed &&
        registry.activePackId == packId &&
        !_isEquivalentManifest(state, manifest)) {
      state = manifest;
    }
  }

  static bool _isEquivalentManifest(ThemeManifest a, ThemeManifest b) {
    if (identical(a, b)) {
      return true;
    }
    if (a.id != b.id ||
        a.name != b.name ||
        a.brightness != b.brightness ||
        a.palette.finish != b.palette.finish ||
        a.palette.background != b.palette.background ||
        a.palette.surface != b.palette.surface ||
        a.palette.accentBlue != b.palette.accentBlue ||
        a.palette.overspendRed != b.palette.overspendRed ||
        a.palette.textPrimary != b.palette.textPrimary) {
      return false;
    }
    for (final CapsuleColorKey key in CapsuleColorKey.values) {
      if (a.palette.capsuleColorFor(key) != b.palette.capsuleColorFor(key)) {
        return false;
      }
    }
    return true;
  }
}

/// Riverpod provider exposing the currently active [ThemeManifest].
final NotifierProvider<ActiveThemeController, ThemeManifest>
    activeThemeProvider =
    NotifierProvider<ActiveThemeController, ThemeManifest>(
  ActiveThemeController.new,
);
