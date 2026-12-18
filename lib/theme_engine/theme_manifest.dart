import 'dart:convert';
import 'dart:ui';

import 'package:capsule_ledger/domain/models/budget_category.dart';

/// Parses a hex color string in `#RRGGBB` (opaque) or `#AARRGGBB` (Flutter
/// alpha-first convention) format into a [Color].
///
/// Throws a [FormatException] if [rawHex] is not a valid 6-digit or 8-digit hex string.
Color parseHexColor(String rawHex) {
  String cleaned = rawHex.trim();
  if (cleaned.startsWith('#')) {
    cleaned = cleaned.substring(1);
  } else if (cleaned.startsWith('0x') || cleaned.startsWith('0X')) {
    cleaned = cleaned.substring(2);
  }

  final RegExp hexPattern = RegExp(r'^[0-9a-fA-F]+$');
  if (!hexPattern.hasMatch(cleaned)) {
    throw FormatException('Invalid hex color "$rawHex": non-hex characters.');
  }

  if (cleaned.length == 6) {
    return Color(int.parse('FF$cleaned', radix: 16));
  }
  if (cleaned.length == 8) {
    return Color(int.parse(cleaned, radix: 16));
  }

  throw FormatException(
    'Invalid hex color "$rawHex": expected #RRGGBB (6) or #AARRGGBB (8) digits.',
  );
}

/// Physical interaction medium supported by Theme Engine v1.0+.
enum ThemeMediumType {
  /// Discrete rigid-body jelly capsules / gachapon balls in vertical acrylic tubes.
  discreteCapsule('discrete_capsule'),

  /// Linear mechanical faders / sliders (reserved for V1.5+ theme packs).
  linearFader('linear_fader'),

  /// Continuous fluid level vessels (reserved for V1.5+ theme packs).
  continuousLiquid('continuous_liquid');

  /// Creates a [ThemeMediumType] associated with its JSON [key].
  const ThemeMediumType(this.key);

  /// Wire key used in `theme_manifest.json`.
  final String key;

  /// Parses [value] from JSON into a [ThemeMediumType].
  static ThemeMediumType fromKey(String value) {
    for (final ThemeMediumType type in ThemeMediumType.values) {
      if (type.key == value) {
        return type;
      }
    }
    throw FormatException('Unsupported theme mediumType: "$value"');
  }
}

/// Logical reference canvas dimensions used by Blender orthographic export.
class ThemeReferenceCanvas {
  /// Creates a [ThemeReferenceCanvas].
  const ThemeReferenceCanvas({
    required this.width,
    required this.height,
  });

  /// Parses a [ThemeReferenceCanvas] from a JSON map.
  factory ThemeReferenceCanvas.fromJson(Map<String, Object?> json) {
    return ThemeReferenceCanvas(
      width: _requireDouble(json, 'width'),
      height: _requireDouble(json, 'height'),
    );
  }

  /// Logical design width in dp (e.g. `390`).
  final double width;

  /// Logical design height in dp (e.g. `844`).
  final double height;
}

/// Surface treatment independent of light/dark brightness.
enum HousingFinish { original, silver, crystal }

class ThemePalette {
  /// Creates a [ThemePalette].
  ThemePalette({
    this.finish = HousingFinish.original,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.housingPrimary,
    required this.housingMetallic,
    required this.textPrimary,
    required this.textSecondary,
    required this.overspendRed,
    required this.overspendBg,
    required this.accentBlue,
    Color? successGreen,
    required this.acrylicTint,
    required this.acrylicHighlight,
    required Map<CapsuleColorKey, Color> capsuleColors,
  })  : successGreen = successGreen ?? defaultSuccessGreen,
        capsuleColors = Map<CapsuleColorKey, Color>.unmodifiable(capsuleColors);

  /// Parses a [ThemePalette] from a JSON map.
  factory ThemePalette.fromJson(Map<String, Object?> json) {
    final Map<String, Object?> rawCapsules = _requireMap(json, 'capsuleColors');
    final Map<CapsuleColorKey, Color> parsedCapsules =
        <CapsuleColorKey, Color>{};

    for (final CapsuleColorKey key in CapsuleColorKey.values) {
      parsedCapsules[key] = _requireColor(rawCapsules, key.name);
    }

    return ThemePalette(
      finish: _parseHousingFinish(json['finish']),
      background: _requireColor(json, 'background'),
      surface: _requireColor(json, 'surface'),
      surfaceElevated: _requireColor(json, 'surfaceElevated'),
      housingPrimary: _requireColor(json, 'housingPrimary'),
      housingMetallic: _requireColor(json, 'housingMetallic'),
      textPrimary: _requireColor(json, 'textPrimary'),
      textSecondary: _requireColor(json, 'textSecondary'),
      overspendRed: _requireColor(json, 'overspendRed'),
      overspendBg: _requireColor(json, 'overspendBg'),
      accentBlue: _requireColor(json, 'accentBlue'),
      successGreen: _optionalColor(
        json,
        'successGreen',
        const Color(0xFF238465),
      ),
      acrylicTint: _requireColor(json, 'acrylicTint'),
      acrylicHighlight: _requireColor(json, 'acrylicHighlight'),
      capsuleColors: parsedCapsules,
    );
  }

  final HousingFinish finish;
  bool get isSilver => finish == HousingFinish.silver;
  bool get isCrystal => finish == HousingFinish.crystal;
  bool get isSpecial => finish != HousingFinish.original;
  bool get isDarkSurface => background.computeLuminance() < 0.35;

  /// Default calm semantic success green (`#238465`).
  static const Color defaultSuccessGreen = Color(0xFF238465);

  /// L0 canvas backdrop color.
  final Color background;

  /// Primary card / sheet surface color.
  final Color surface;

  /// Elevated card / counter plate surface color.
  final Color surfaceElevated;

  /// Machine chassis primary body color.
  final Color housingPrimary;

  /// Anodized metallic end-cap / header trim color.
  final Color housingMetallic;

  /// High-contrast primary foreground text color.
  final Color textPrimary;

  /// Muted secondary label text color.
  final Color textSecondary;

  /// Overspend warning foreground red (e.g. `#DC4C4C`).
  final Color overspendRed;

  /// Soft overspend badge / counter background tint.
  final Color overspendBg;

  /// Primary interactive call-to-action accent blue.
  final Color accentBlue;

  /// Calm semantic success / surplus green accent (e.g. `#238465`).
  final Color successGreen;

  /// Translucent PMMA acrylic body tint (`#AARRGGBB`).
  final Color acrylicTint;

  /// Specular acrylic glass edge highlight (`#AARRGGBB`).
  final Color acrylicHighlight;

  /// Six semantic jelly-capsule base colors keyed by [CapsuleColorKey].
  final Map<CapsuleColorKey, Color> capsuleColors;

  /// Resolves the color for a given [CapsuleColorKey].
  Color capsuleColorFor(CapsuleColorKey key) =>
      capsuleColors[key] ?? accentBlue;
}

/// Spatial geometry parameters aligned with the Blender orthographic stage.
class ThemeLayout {
  /// Creates a [ThemeLayout].
  const ThemeLayout({
    required this.visibleTubeCount,
    required this.tubeWidth,
    required this.tubeHeight,
    required this.tubeGap,
    required this.knobDiameter,
    required this.trayHeight,
    required this.headerHeight,
    required this.dispenseNozzleOffsetY,
  });

  /// Parses a [ThemeLayout] from a JSON map.
  factory ThemeLayout.fromJson(Map<String, Object?> json) {
    return ThemeLayout(
      visibleTubeCount: _requireInt(json, 'visibleTubeCount'),
      tubeWidth: _requireDouble(json, 'tubeWidth'),
      tubeHeight: _requireDouble(json, 'tubeHeight'),
      tubeGap: _requireDouble(json, 'tubeGap'),
      knobDiameter: _requireDouble(json, 'knobDiameter'),
      trayHeight: _requireDouble(json, 'trayHeight'),
      headerHeight: _requireDouble(json, 'headerHeight'),
      dispenseNozzleOffsetY: _requireDouble(json, 'dispenseNozzleOffsetY'),
    );
  }

  /// Number of simultaneously visible acrylic tubes before horizontal paging.
  final int visibleTubeCount;

  /// Logical width of one acrylic tube in reference canvas units.
  final double tubeWidth;

  /// Logical height of one acrylic tube in reference canvas units.
  final double tubeHeight;

  /// Horizontal gap between adjacent acrylic tubes.
  final double tubeGap;

  /// Diameter of each rotary dispenser knob below its tube.
  final double knobDiameter;

  /// Height of the bottom transparent acrylic catch tray.
  final double trayHeight;

  /// Height of the floating metallic split-flap header module.
  final double headerHeight;

  /// Local Y offset relative to the top of an acrylic tube (`tubeHeight`)
  /// indicating the bottom nozzle outlet where dispensed capsules spawn.
  final double dispenseNozzleOffsetY;
}

/// Rigid-body physics and performance budget parameters for the 2D stage.
class ThemePhysics {
  /// Creates a [ThemePhysics].
  const ThemePhysics({
    required this.gravityY,
    required this.capsuleRadius,
    required this.capsuleRestitution,
    required this.capsuleFriction,
    required this.maxVisualCapsulesPerTube,
    required this.maxActiveEscrowDropCapsules,
    required this.sleepVelocityThreshold,
    required this.sleepDelayMs,
    required this.gyroGravityScale,
  });

  /// Parses a [ThemePhysics] from a JSON map.
  factory ThemePhysics.fromJson(Map<String, Object?> json) {
    return ThemePhysics(
      gravityY: _requireDouble(json, 'gravityY'),
      capsuleRadius: _requireDouble(json, 'capsuleRadius'),
      capsuleRestitution: _requireDouble(json, 'capsuleRestitution'),
      capsuleFriction: _requireDouble(json, 'capsuleFriction'),
      maxVisualCapsulesPerTube: _requireInt(json, 'maxVisualCapsulesPerTube'),
      maxActiveEscrowDropCapsules:
          _requireInt(json, 'maxActiveEscrowDropCapsules'),
      sleepVelocityThreshold: _requireDouble(json, 'sleepVelocityThreshold'),
      sleepDelayMs: _requireInt(json, 'sleepDelayMs'),
      gyroGravityScale: _requireDouble(json, 'gyroGravityScale'),
    );
  }

  /// Downward gravity acceleration in Forge2D world units (m/s^2).
  final double gravityY;

  /// Collision radius of one jelly capsule in reference logical units.
  final double capsuleRadius;

  /// Bounciness coefficient (`0.0..1.0`).
  final double capsuleRestitution;

  /// Surface friction coefficient (`0.0..1.0`).
  final double capsuleFriction;

  /// Maximum normalized visual capsules representing a 100% full tube.
  final int maxVisualCapsulesPerTube;

  /// Hard upper bound on simultaneous active rigid bodies during escrow unsealing.
  final int maxActiveEscrowDropCapsules;

  /// Velocity threshold below which a body qualifies for automatic sleep mode.
  final double sleepVelocityThreshold;

  /// Idle duration (ms) before the physics ticker pauses to save battery (e.g. `500`).
  final int sleepDelayMs;

  /// Multiplier converting device tilt accelerometer/gyroscope input into gravity tilt.
  final double gyroGravityScale;
}

/// Relative asset paths (within `assets/themes/<id>/`) for the 2.5D five-layer sandwich.
class ThemeLayers {
  /// Creates a [ThemeLayers].
  ThemeLayers({
    required this.l1MachineBack,
    required this.l1TubeBack,
    required this.l1TrayBack,
    required this.l2EscrowBlock,
    required this.l2OverspendTag,
    required this.l3TubeFrontGlass,
    required this.l3ScaleTicks,
    required this.l3TrayFrontGlass,
    required this.knobDial,
    required Map<CapsuleColorKey, List<String>> capsuleSprites,
  }) : capsuleSprites = Map<CapsuleColorKey, List<String>>.unmodifiable(
          capsuleSprites.map(
            (CapsuleColorKey key, List<String> paths) =>
                MapEntry<CapsuleColorKey, List<String>>(
              key,
              List<String>.unmodifiable(paths),
            ),
          ),
        );

  /// Parses a [ThemeLayers] from a JSON map.
  ///
  /// Each entry under `capsuleSprites.<color>` supports either a `List<String>`
  /// (multi-angle sprites) or a single `String` (automatically wrapped in a
  /// 1-element list).
  factory ThemeLayers.fromJson(Map<String, Object?> json) {
    final Map<String, Object?> rawSprites = _requireMap(json, 'capsuleSprites');
    final Map<CapsuleColorKey, List<String>> parsedSprites =
        <CapsuleColorKey, List<String>>{};

    for (final CapsuleColorKey key in CapsuleColorKey.values) {
      parsedSprites[key] = _requireStringListOrSingle(rawSprites, key.name);
    }

    return ThemeLayers(
      l1MachineBack: _requireString(json, 'l1MachineBack'),
      l1TubeBack: _requireString(json, 'l1TubeBack'),
      l1TrayBack: _requireString(json, 'l1TrayBack'),
      l2EscrowBlock: _requireString(json, 'l2EscrowBlock'),
      l2OverspendTag: _requireString(json, 'l2OverspendTag'),
      l3TubeFrontGlass: _requireString(json, 'l3TubeFrontGlass'),
      l3ScaleTicks: _requireString(json, 'l3ScaleTicks'),
      l3TrayFrontGlass: _requireString(json, 'l3TrayFrontGlass'),
      knobDial: _requireString(json, 'knobDial'),
      capsuleSprites: parsedSprites,
    );
  }

  final String l1MachineBack;
  final String l1TubeBack;
  final String l1TrayBack;
  final String l2EscrowBlock;
  final String l2OverspendTag;
  final String l3TubeFrontGlass;
  final String l3ScaleTicks;
  final String l3TrayFrontGlass;
  final String knobDial;
  final Map<CapsuleColorKey, List<String>> capsuleSprites;

  /// Returns the sprite variant relative paths for [colorKey].
  List<String> spritesFor(CapsuleColorKey colorKey) =>
      capsuleSprites[colorKey] ?? const <String>[];
}

/// Relative sound-effect asset paths (within `assets/themes/<id>/`).
class ThemeAudio {
  /// Creates a [ThemeAudio].
  const ThemeAudio({
    required this.knobClick,
    required this.capsuleDrop,
    required this.capsuleCollide,
    required this.capsuleUndo,
    required this.trayCommit,
    required this.escrowUnseal,
    required this.receiptSlide,
  });

  /// Parses a [ThemeAudio] from a JSON map.
  factory ThemeAudio.fromJson(Map<String, Object?> json) {
    return ThemeAudio(
      knobClick: _requireString(json, 'knobClick'),
      capsuleDrop: _requireString(json, 'capsuleDrop'),
      capsuleCollide: _requireString(json, 'capsuleCollide'),
      capsuleUndo: _requireString(json, 'capsuleUndo'),
      trayCommit: _requireString(json, 'trayCommit'),
      escrowUnseal: _requireString(json, 'escrowUnseal'),
      receiptSlide: _requireString(json, 'receiptSlide'),
    );
  }

  final String knobClick;
  final String capsuleDrop;
  final String capsuleCollide;
  final String capsuleUndo;
  final String trayCommit;
  final String escrowUnseal;
  final String receiptSlide;
}

/// Strongly-typed root model for `assets/themes/<id>/theme_manifest.json`.
class ThemeManifest {
  /// Creates a [ThemeManifest].
  const ThemeManifest({
    required this.schemaVersion,
    required this.id,
    required this.name,
    required this.brightness,
    required this.mediumType,
    required this.referenceCanvas,
    required this.palette,
    required this.layout,
    required this.physics,
    required this.layers,
    required this.audio,
  });

  /// Parses a [ThemeManifest] from a decoded JSON object.
  factory ThemeManifest.fromJson(Map<String, Object?> json) {
    final String brightnessStr = _requireString(json, 'brightness');
    final Brightness brightness;
    if (brightnessStr == 'light') {
      brightness = Brightness.light;
    } else if (brightnessStr == 'dark') {
      brightness = Brightness.dark;
    } else {
      throw FormatException(
        'Invalid brightness "$brightnessStr": expected "light" or "dark".',
      );
    }

    return ThemeManifest(
      schemaVersion: _requireString(json, 'schemaVersion'),
      id: _requireString(json, 'id'),
      name: _requireString(json, 'name'),
      brightness: brightness,
      mediumType: ThemeMediumType.fromKey(_requireString(json, 'mediumType')),
      referenceCanvas: ThemeReferenceCanvas.fromJson(
        _requireMap(json, 'referenceCanvas'),
      ),
      palette: ThemePalette.fromJson(_requireMap(json, 'palette')),
      layout: ThemeLayout.fromJson(_requireMap(json, 'layout')),
      physics: ThemePhysics.fromJson(_requireMap(json, 'physics')),
      layers: ThemeLayers.fromJson(_requireMap(json, 'layers')),
      audio: ThemeAudio.fromJson(_requireMap(json, 'audio')),
    );
  }

  /// Decodes and parses a raw JSON string into a [ThemeManifest].
  factory ThemeManifest.fromJsonString(String rawJson) {
    final Object? decoded = jsonDecode(rawJson);
    if (decoded is! Map<Object?, Object?>) {
      throw const FormatException('Theme manifest root must be a JSON object.');
    }
    return ThemeManifest.fromJson(_toStringKeyedMap(decoded, 'root'));
  }

  /// Protocol schema version (e.g. `'1.0.0'`).
  final String schemaVersion;

  /// Unique pack identifier matching its directory name (`'capsule_light'`, `'capsule_dark'`).
  final String id;

  /// Human-readable theme pack display name.
  final String name;

  /// Material brightness (`Brightness.light` or `Brightness.dark`).
  final Brightness brightness;

  /// Physical visualization medium (`discrete_capsule`, etc.).
  final ThemeMediumType mediumType;

  /// Blender orthographic logical canvas reference size.
  final ThemeReferenceCanvas referenceCanvas;

  /// Semantic UI and jelly-capsule color palette.
  final ThemePalette palette;
  bool get isSilver => palette.isSilver;
  bool get isCrystal => palette.isCrystal;
  bool get isSpecial => palette.isSpecial;

  /// Machine tube, knob, tray, and header layout dimensions.
  final ThemeLayout layout;

  /// 2D physics simulation and sleep-mode tuning parameters.
  final ThemePhysics physics;

  /// Relative image asset paths for the 2.5D five-layer sandwich.
  final ThemeLayers layers;

  /// Relative sound-effect asset paths.
  final ThemeAudio audio;

  /// Convenience flag indicating dark mode.
  bool get isDark => brightness == Brightness.dark;

  /// Base Flutter asset directory for this theme pack.
  String get assetBasePath => 'assets/themes/$id';

  /// Resolves a theme-relative asset path (e.g. `'layers/l1_machine_back.png'`)
  /// into a full Flutter asset key (`'assets/themes/<id>/layers/l1_machine_back.png'`).
  String resolveAssetPath(String relativePath) {
    final String trimmed = relativePath.trim();
    if (trimmed.startsWith('assets/')) {
      return trimmed;
    }
    final String cleaned =
        trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
    return '$assetBasePath/$cleaned';
  }
}

Map<String, Object?> _toStringKeyedMap(
  Map<Object?, Object?> raw,
  String fieldName,
) {
  final Map<String, Object?> result = <String, Object?>{};
  for (final MapEntry<Object?, Object?> entry in raw.entries) {
    final Object? key = entry.key;
    if (key is! String) {
      throw FormatException(
        'Expected string keys in "$fieldName", got ${key.runtimeType}.',
      );
    }
    result[key] = entry.value;
  }
  return result;
}

Map<String, Object?> _requireMap(Map<String, Object?> json, String key) {
  final Object? value = json[key];
  if (value is Map<Object?, Object?>) {
    return _toStringKeyedMap(value, key);
  }
  throw FormatException(
    'Missing or invalid object field "$key" (got ${value.runtimeType}).',
  );
}

String _requireString(Map<String, Object?> json, String key) {
  final Object? value = json[key];
  if (value is String && value.isNotEmpty) {
    return value;
  }
  throw FormatException(
    'Missing or invalid string field "$key" (got ${value.runtimeType}).',
  );
}

int _requireInt(Map<String, Object?> json, String key) {
  final Object? value = json[key];
  if (value is int) {
    return value;
  }
  throw FormatException(
    'Missing or invalid int field "$key" (got ${value.runtimeType}).',
  );
}

double _requireDouble(Map<String, Object?> json, String key) {
  final Object? value = json[key];
  if (value is num) {
    return value.toDouble();
  }
  throw FormatException(
    'Missing or invalid number field "$key" (got ${value.runtimeType}).',
  );
}

Color _requireColor(Map<String, Object?> json, String key) {
  final String hex = _requireString(json, key);
  return parseHexColor(hex);
}

HousingFinish _parseHousingFinish(Object? raw) {
  if (raw == null) {
    return HousingFinish.original;
  }
  if (raw is! String || raw.isEmpty) {
    throw FormatException(
      'Invalid finish field (expected String, got ${raw.runtimeType}).',
    );
  }
  for (final HousingFinish value in HousingFinish.values) {
    if (value.name == raw) {
      return value;
    }
  }
  throw FormatException('Unsupported theme finish "$raw".');
}

Color _optionalColor(
  Map<String, Object?> json,
  String key,
  Color fallback,
) {
  final Object? value = json[key];
  if (value == null) {
    return fallback;
  }
  if (value is String && value.isNotEmpty) {
    return parseHexColor(value);
  }
  throw FormatException(
    'Invalid color string field "$key" (got ${value.runtimeType}).',
  );
}

List<String> _requireStringListOrSingle(
  Map<String, Object?> json,
  String key,
) {
  final Object? value = json[key];
  if (value is String && value.isNotEmpty) {
    return <String>[value];
  }
  if (value is List<Object?> && value.isNotEmpty) {
    final List<String> paths = <String>[];
    for (final Object? element in value) {
      if (element is! String || element.isEmpty) {
        throw FormatException(
          'Invalid sprite path entry inside "$key": expected non-empty String.',
        );
      }
      paths.add(element);
    }
    return paths;
  }
  throw FormatException(
    'Missing or invalid sprite field "$key": expected String or non-empty List<String>.',
  );
}
