import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/config/env_file.dart';

/// A bundle holding exactly the given assets.
class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this.assets);
  final Map<String, String> assets;

  @override
  Future<ByteData> load(String key) async {
    final text = assets[key];
    if (text == null) throw FlutterError('Unable to load asset: $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(text)));
  }
}

void main() {
  group('parseEnvFile', () {
    test(
      'reads KEY=VALUE lines and ignores comments, blank lines and bad lines',
      () {
        final values = parseEnvFile('''
# a comment
APP_ENV=dev

API_BASE_URL=https://api.example.test
  SUPABASE_URL = https://x.supabase.co
not a pair
=novalue
9BAD=x
''');
        expect(values, {
          'APP_ENV': 'dev',
          'API_BASE_URL': 'https://api.example.test',
          'SUPABASE_URL': 'https://x.supabase.co',
        });
      },
    );

    test(
      'keeps "=" inside values (keys and URLs), strips one pair of quotes and a leading export',
      () {
        final values = parseEnvFile(
          'SUPABASE_ANON_KEY=abc.def==\nCOMPANY_NAME="New Looks"\nWEBSITE_URL=\'https://a.test/?q=1\'\nexport SUPPORT_EMAIL=a@b.test\n',
        );
        expect(values['SUPABASE_ANON_KEY'], 'abc.def==');
        expect(values['COMPANY_NAME'], 'New Looks');
        expect(values['WEBSITE_URL'], 'https://a.test/?q=1');
        expect(values['SUPPORT_EMAIL'], 'a@b.test');
      },
    );

    test('empty values stay empty and Windows line endings work', () {
      final values = parseEnvFile(
        'TERMS_URL=\r\nPRIVACY_URL=\r\nAPI_BASE_URL=https://a.test\r\n',
      );
      expect(values, {
        'TERMS_URL': '',
        'PRIVACY_URL': '',
        'API_BASE_URL': 'https://a.test',
      });
    });
  });

  group('loadDevEnvFile', () {
    test('reads the linked .env in a debug run', () async {
      final bundle = _FakeBundle({
        devEnvAsset: 'API_BASE_URL=https://a.test\n',
      });
      expect(await loadDevEnvFile(bundle: bundle, isRelease: false), {
        'API_BASE_URL': 'https://a.test',
      });
    });

    test('release builds never read it, even if the file is bundled', () async {
      final bundle = _FakeBundle({
        devEnvAsset: 'API_BASE_URL=https://a.test\n',
      });
      expect(await loadDevEnvFile(bundle: bundle, isRelease: true), isEmpty);
    });

    test(
      'a missing file (fresh clone, CI) is normal: nothing is loaded and nothing throws',
      () async {
        expect(
          await loadDevEnvFile(bundle: _FakeBundle({}), isRelease: false),
          isEmpty,
        );
      },
    );
  });

  group('AppConfig.fromEnvironment fallback', () {
    // Tests run without --dart-define, so every define is empty here: the fallback supplies the values.
    test(
      'fills the required settings from the fallback, so a plain run is configured',
      () {
        final config = AppConfig.fromEnvironment(
          fallback: {
            'API_BASE_URL': 'https://api.example.test',
            'SUPABASE_URL': 'https://x.supabase.co',
            'SUPABASE_ANON_KEY': 'anon-key',
            'APP_ENV': 'staging',
            'COMPANY_NAME': 'New Looks',
            'ADS_INTERSTITIAL_EVERY_PHOTOS': '5',
            'ADS_INTERSTITIAL_MIN_MINUTES': 'not-a-number',
          },
        );
        expect(config.isConfigured, isTrue);
        expect(config.missingRequiredKeys, isEmpty);
        expect(config.apiBaseUrl, 'https://api.example.test');
        expect(config.environment, AppEnvironment.staging);
        expect(config.companyName, 'New Looks');
        expect(config.interstitialEveryPhotos, 5);
        expect(
          config.interstitialMinMinutes,
          3,
          reason: 'an unreadable number falls back to the default',
        );
      },
    );

    test(
      'without any fallback it is still "not configured" and lists what is missing',
      () {
        final config = AppConfig.fromEnvironment();
        expect(config.isConfigured, isFalse);
        expect(config.missingRequiredKeys, [
          'API_BASE_URL',
          'SUPABASE_URL',
          'SUPABASE_ANON_KEY',
        ]);
        expect(config.environment, AppEnvironment.dev);
        expect(config.companyName, 'UC App Studio');
        expect(config.interstitialEveryPhotos, 3);
      },
    );

    test('a partly filled fallback reports only the missing keys', () {
      final config = AppConfig.fromEnvironment(
        fallback: {'API_BASE_URL': 'https://api.example.test'},
      );
      expect(config.missingRequiredKeys, ['SUPABASE_URL', 'SUPABASE_ANON_KEY']);
    });
  });
}
