import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow/app/app_theme.dart';
import 'package:wealthflow/app/design.dart';

void main() {
  group('DesignChoice', () {
    test('reads stored values', () {
      expect(DesignChoice.parse('light').mode, ThemeMode.light);
      expect(DesignChoice.parse('dark').mode, ThemeMode.dark);
      expect(DesignChoice.parse('system').mode, ThemeMode.system);
    });

    test('values of the removed designs are read as dark', () {
      expect(DesignChoice.parse('bento').mode, ThemeMode.dark);
      expect(DesignChoice.parse('terminal').mode, ThemeMode.dark);
    });

    test('unknown or missing values fall back to system', () {
      for (final value in [null, '', 'neon']) {
        expect(DesignChoice.parse(value).mode, ThemeMode.system);
      }
    });

    test('every choice round-trips through its stored value', () {
      expect(DesignChoice.all.map((c) => c.label), [
        'System',
        'Hell',
        'Dunkel',
      ]);
      for (final choice in DesignChoice.all) {
        expect(DesignChoice.parse(choice.storedValue), choice);
      }
    });
  });

  group('AppTheme', () {
    test('light and dark carry their brightness, colors and style', () {
      final light = AppTheme.light();
      final dark = AppTheme.dark();
      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      expect(light.extension<WealthColors>(), WealthColors.light);
      expect(dark.extension<WealthColors>(), WealthColors.dark);
      expect(light.extension<DesignStyle>(), DesignStyle.standard);
      expect(dark.extension<DesignStyle>(), DesignStyle.standard);
    });
  });
}
