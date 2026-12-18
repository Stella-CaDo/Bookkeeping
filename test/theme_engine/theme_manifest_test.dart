import 'dart:convert';
import 'dart:io';

import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryAssetBundle extends CachingAssetBundle {
  _InMemoryAssetBundle(this._assets);

  final Map<String, String> _assets;

  @override
  Future<ByteData> load(String key) async {
    final String? content = _assets[key];
    if (content == null) {
      throw Exception('Asset not found: $key');
    }
    return ByteData.sublistView(utf8.encode(content));
  }
}

const String _sampleManifestJson = '''
{
  "schemaVersion": "1.0.0",
  "id": "capsule_light",
  "name": "果冻胶囊 · 浅色",
  "brightness": "light",
  "mediumType": "discrete_capsule",
  "referenceCanvas": { "width": 390, "height": 844 },
  "palette": {
    "background": "#F7F7F9",
    "surface": "#FFFFFF",
    "surfaceElevated": "#F2F2F5",
    "housingPrimary": "#F3F3F5",
    "housingMetallic": "#D8DADF",
    "textPrimary": "#1A1B1E",
    "textSecondary": "#6E717A",
    "overspendRed": "#DC4C4C",
    "overspendBg": "#FCECEC",
    "accentBlue": "#2B6EF3",
    "acrylicTint": "#26FFFFFF",
    "acrylicHighlight": "#B3FFFFFF",
    "capsuleColors": {
      "mint": "#9ED5B7",
      "peach": "#F29E88",
      "sky": "#7CBBE8",
      "sage": "#83C59B",
      "rose": "#E698A7",
      "lavender": "#B596DC"
    }
  },
  "layout": {
    "visibleTubeCount": 6,
    "tubeWidth": 54,
    "tubeHeight": 296,
    "tubeGap": 6,
    "knobDiameter": 42,
    "trayHeight": 76,
    "headerHeight": 78,
    "dispenseNozzleOffsetY": 292
  },
  "physics": {
    "gravityY": 18.0,
    "capsuleRadius": 11.5,
    "capsuleRestitution": 0.28,
    "capsuleFriction": 0.35,
    "maxVisualCapsulesPerTube": 16,
    "maxActiveEscrowDropCapsules": 16,
    "sleepVelocityThreshold": 0.08,
    "sleepDelayMs": 500,
    "gyroGravityScale": 6.5
  },
  "layers": {
    "l1MachineBack": "layers/l1_machine_back.png",
    "l1TubeBack": "layers/l1_tube_back.png",
    "l1TrayBack": "layers/l1_tray_back.png",
    "l2EscrowBlock": "layers/l2_escrow_block.png",
    "l2OverspendTag": "layers/l2_overspend_tag.png",
    "l3TubeFrontGlass": "layers/l3_tube_front_glass.png",
    "l3ScaleTicks": "layers/l3_scale_ticks.png",
    "l3TrayFrontGlass": "layers/l3_tray_front_glass.png",
    "knobDial": "layers/knob_dial.png",
    "capsuleSprites": {
      "mint": [
        "sprites/capsule_mint_01.png",
        "sprites/capsule_mint_02.png",
        "sprites/capsule_mint_03.png"
      ],
      "peach": "sprites/capsule_peach_01.png",
      "sky": ["sprites/capsule_sky_01.png"],
      "sage": ["sprites/capsule_sage_01.png"],
      "rose": ["sprites/capsule_rose_01.png"],
      "lavender": ["sprites/capsule_lavender_01.png"]
    }
  },
  "audio": {
    "knobClick": "audio/knob_click.wav",
    "capsuleDrop": "audio/capsule_drop.wav",
    "capsuleCollide": "audio/capsule_collide.wav",
    "capsuleUndo": "audio/capsule_undo.wav",
    "trayCommit": "audio/tray_commit.wav",
    "escrowUnseal": "audio/escrow_unseal.wav",
    "receiptSlide": "audio/receipt_slide.wav"
  }
}
''';

void main() {
  group('parseHexColor', () {
    test('parses 6-digit #RRGGBB and 8-digit #AARRGGBB strings', () {
      expect(parseHexColor('#DC4C4C'), const Color(0xFFDC4C4C));
      expect(parseHexColor('#26FFFFFF'), const Color(0x26FFFFFF));
      expect(parseHexColor('0xFFB596DC'), const Color(0xFFB596DC));
      expect(
        () => parseHexColor('#FFF'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => parseHexColor('#GGGGGG'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('ThemeManifest', () {
    test('parses complete contract JSON including list and single-string sprites', () {
      final ThemeManifest manifest =
          ThemeManifest.fromJsonString(_sampleManifestJson);

      expect(manifest.schemaVersion, '1.0.0');
      expect(manifest.id, 'capsule_light');
      expect(manifest.brightness, Brightness.light);
      expect(manifest.mediumType, ThemeMediumType.discreteCapsule);
      expect(manifest.referenceCanvas.width, 390.0);
      expect(manifest.referenceCanvas.height, 844.0);
      expect(manifest.palette.overspendRed, const Color(0xFFDC4C4C));
      expect(manifest.palette.acrylicTint, const Color(0x26FFFFFF));
      expect(
        manifest.palette.capsuleColorFor(CapsuleColorKey.mint),
        const Color(0xFF9ED5B7),
      );
      expect(manifest.layout.visibleTubeCount, 6);
      expect(manifest.layout.dispenseNozzleOffsetY, 292.0);
      expect(manifest.physics.maxVisualCapsulesPerTube, 16);
      expect(manifest.physics.sleepDelayMs, 500);
      expect(manifest.layers.spritesFor(CapsuleColorKey.mint).length, 3);
      expect(
        manifest.layers.spritesFor(CapsuleColorKey.peach),
        <String>['sprites/capsule_peach_01.png'],
      );
      expect(
        manifest.resolveAssetPath(manifest.layers.l1MachineBack),
        'assets/themes/capsule_light/layers/l1_machine_back.png',
      );
      expect(
        manifest.resolveAssetPath('/audio/knob_click.wav'),
        'assets/themes/capsule_light/audio/knob_click.wav',
      );
      expect(
        manifest.resolveAssetPath('assets/themes/custom/knob.png'),
        'assets/themes/custom/knob.png',
      );
    });

    test('parses real bundled light and dark theme_manifest.json files if present', () {
      final File lightFile =
          File('assets/themes/capsule_light/theme_manifest.json');
      if (lightFile.existsSync()) {
        final ThemeManifest parsed =
            ThemeManifest.fromJsonString(lightFile.readAsStringSync());
        expect(parsed.id, BuiltInThemeManifests.capsuleLight.id);
        expect(parsed.name, BuiltInThemeManifests.capsuleLight.name);
        expect(parsed.brightness, Brightness.light);
        expect(
          parsed.palette.background,
          BuiltInThemeManifests.capsuleLight.palette.background,
        );
        expect(
          parsed.palette.overspendRed,
          BuiltInThemeManifests.capsuleLight.palette.overspendRed,
        );
        expect(parsed.palette.capsuleColors.length, 6);
        expect(parsed.layers.capsuleSprites.length, 6);
      }

      final File darkFile =
          File('assets/themes/capsule_dark/theme_manifest.json');
      if (darkFile.existsSync()) {
        final ThemeManifest parsed =
            ThemeManifest.fromJsonString(darkFile.readAsStringSync());
        expect(parsed.id, BuiltInThemeManifests.capsuleDark.id);
        expect(parsed.name, BuiltInThemeManifests.capsuleDark.name);
        expect(parsed.brightness, Brightness.dark);
        expect(
          parsed.palette.background,
          BuiltInThemeManifests.capsuleDark.palette.background,
        );
        expect(
          parsed.palette.overspendRed,
          BuiltInThemeManifests.capsuleDark.palette.overspendRed,
        );
        expect(parsed.palette.capsuleColors.length, 6);
        expect(parsed.layers.capsuleSprites.length, 6);
      }
      for (final ThemeManifest builtIn in <ThemeManifest>[
        BuiltInThemeManifests.capsuleSilver,
        BuiltInThemeManifests.capsuleSilverDark,
        BuiltInThemeManifests.capsuleCrystal,
        BuiltInThemeManifests.capsuleCrystalDark,
      ]) {
        final File file =
            File('assets/themes/${builtIn.id}/theme_manifest.json');
        expect(file.existsSync(), isTrue);
        final ThemeManifest parsed =
            ThemeManifest.fromJsonString(file.readAsStringSync());
        expect(parsed.id, builtIn.id);
        expect(parsed.brightness, builtIn.brightness);
        expect(parsed.palette.finish, builtIn.palette.finish);
        expect(parsed.palette.background, builtIn.palette.background);
        expect(parsed.palette.accentBlue, builtIn.palette.accentBlue);
        expect(parsed.palette.capsuleColors.length, 6);
      }
    });

    test('throws FormatException for invalid finish values', () {
      final Map<String, Object?> decoded =
          jsonDecode(_sampleManifestJson) as Map<String, Object?>;
      final Map<String, Object?> palette =
          Map<String, Object?>.of(decoded['palette']! as Map<String, Object?>);
      palette['finish'] = 'unknown_material';
      decoded['palette'] = palette;
      expect(
        () => ThemeManifest.fromJson(decoded),
        throwsA(isA<FormatException>()),
      );

      palette['finish'] = 42;
      expect(
        () => ThemeManifest.fromJson(decoded),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('ThemePackRegistry', () {
    test('loads from AssetBundle and toggles light/dark within each finish',
        () async {
      final _InMemoryAssetBundle bundle = _InMemoryAssetBundle(<String, String>{
        'assets/themes/capsule_light/theme_manifest.json': _sampleManifestJson,
      });
      final ThemePackRegistry registry = ThemePackRegistry(
        loader: ThemeLoader(bundle: bundle),
      );

      final ThemeManifest light = await registry.activatePack('capsule_light');
      expect(light.id, 'capsule_light');
      expect(light.isDark, isFalse);

      // Toggles cleanly to dark (falls back to built-in dark pack when dark JSON is absent from test bundle).
      final ThemeManifest dark = await registry.toggleLightDark();
      expect(dark.id, 'capsule_dark');
      expect(dark.isDark, isTrue);

      final ThemeManifest backToLight = await registry.toggleLightDark();
      expect(backToLight.id, 'capsule_light');
      expect(backToLight.isDark, isFalse);

      // Toggling while on Silver stays on Silver (silver <-> silver_dark).
      await registry.activatePack(BuiltInThemeManifests.capsuleSilverId);
      final ThemeManifest silverDark = await registry.toggleLightDark();
      expect(silverDark.id, BuiltInThemeManifests.capsuleSilverDarkId);
      expect(silverDark.isSilver, isTrue);
      expect(silverDark.isDark, isTrue);

      final ThemeManifest silverLight = await registry.toggleLightDark();
      expect(silverLight.id, BuiltInThemeManifests.capsuleSilverId);
      expect(silverLight.isSilver, isTrue);
      expect(silverLight.isDark, isFalse);

      // Toggling while on Crystal stays on Crystal (crystal <-> crystal_dark).
      await registry.activatePack(BuiltInThemeManifests.capsuleCrystalId);
      final ThemeManifest crystalDark = await registry.toggleLightDark();
      expect(crystalDark.id, BuiltInThemeManifests.capsuleCrystalDarkId);
      expect(crystalDark.isCrystal, isTrue);
      expect(crystalDark.isDark, isTrue);
    });

    test('supports registering future V1.5 skin packs', () async {
      final ThemePackRegistry registry = ThemePackRegistry();
      final ThemeManifest faderManifest = ThemeManifest(
        schemaVersion: '1.0.0',
        id: 'studio_fader_dark',
        name: '工业调音台推子',
        brightness: Brightness.dark,
        mediumType: ThemeMediumType.linearFader,
        referenceCanvas: BuiltInThemeManifests.capsuleDark.referenceCanvas,
        palette: BuiltInThemeManifests.capsuleDark.palette,
        layout: BuiltInThemeManifests.capsuleDark.layout,
        physics: BuiltInThemeManifests.capsuleDark.physics,
        layers: BuiltInThemeManifests.capsuleDark.layers,
        audio: BuiltInThemeManifests.capsuleDark.audio,
      );

      registry.registerLoadedManifest(faderManifest);
      final ThemeManifest activated =
          await registry.activatePack('studio_fader_dark');

      expect(activated.id, 'studio_fader_dark');
      expect(activated.mediumType, ThemeMediumType.linearFader);
      expect(registry.registeredPacks.length, 7);
    });
  });
}
