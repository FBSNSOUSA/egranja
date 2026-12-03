import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/constants/api_constants.dart';

void main() {
  group('ApiConstants.resolveBaseUrl [FLT-007]', () {
    test('usa API_BASE_URL quando definida (sem barra final)', () {
      expect(
        ApiConstants.resolveBaseUrl(
          envValue: 'https://api.egranja.com.br/api/v1/',
          isWeb: false,
          platform: TargetPlatform.android,
        ),
        'https://api.egranja.com.br/api/v1',
      );
    });

    test('web sem define usa a mesma origem + /api/v1', () {
      expect(
        ApiConstants.resolveBaseUrl(
          envValue: '',
          isWeb: true,
          platform: TargetPlatform.linux,
          webOrigin: 'http://127.0.0.1:8081',
        ),
        'http://127.0.0.1:8081/api/v1',
      );
    });

    test('android sem define aponta para o host do emulador', () {
      expect(
        ApiConstants.resolveBaseUrl(
          envValue: '',
          isWeb: false,
          platform: TargetPlatform.android,
        ),
        'http://10.0.2.2:8080/api/v1',
      );
    });

    test('iOS sem define aponta para localhost', () {
      expect(
        ApiConstants.resolveBaseUrl(
          envValue: '',
          isWeb: false,
          platform: TargetPlatform.iOS,
        ),
        'http://localhost:8080/api/v1',
      );
    });
  });

  group('ApiConstants.validateConfig', () {
    test('release mobile sem API_BASE_URL falha', () {
      expect(
        () => ApiConstants.validateConfig(
            envValue: '', isWeb: false, isRelease: true),
        throwsStateError,
      );
    });

    test('release mobile com http falha', () {
      expect(
        () => ApiConstants.validateConfig(
            envValue: 'http://x/api/v1', isWeb: false, isRelease: true),
        throwsStateError,
      );
    });

    test('release mobile com https passa; debug e web passam sempre', () {
      ApiConstants.validateConfig(
          envValue: 'https://x/api/v1', isWeb: false, isRelease: true);
      ApiConstants.validateConfig(envValue: '', isWeb: false, isRelease: false);
      ApiConstants.validateConfig(envValue: '', isWeb: true, isRelease: true);
    });
  });

  test('deriveWsUrl troca o esquema e usa /ws', () {
    expect(ApiConstants.deriveWsUrl('https://a.com/api/v1'), 'wss://a.com/ws');
    expect(ApiConstants.deriveWsUrl('http://10.0.2.2:8080/api/v1'),
        'ws://10.0.2.2:8080/ws');
  });
}
