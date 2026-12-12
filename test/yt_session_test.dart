import 'package:flutter_test/flutter_test.dart';

import 'package:flipside/core/auth/yt_session.dart';
import 'package:flipside/core/api/ytmusic_http_client.dart';

void main() {
  group('YTSession cookie parsing', () {
    test('reads SAPISID', () {
      expect(
        YTSession.sapisidFromCookie('HSID=a; SAPISID=xyz/123; SID=b'),
        'xyz/123',
      );
    });

    test('falls back to __Secure-3PAPISID', () {
      expect(
        YTSession.sapisidFromCookie('HSID=a; __Secure-3PAPISID=abc; SID=b'),
        'abc',
      );
    });

    test('no auth cookie', () {
      expect(YTSession.sapisidFromCookie('HSID=a; SID=b'), isNull);
      expect(YTSession.sapisidFromCookie(''), isNull);
      expect(YTSession.sapisidFromCookie(null), isNull);
    });
  });

  group('YTSession sanitizers', () {
    test('dataSyncId takes part before ||', () {
      expect(YTSession.sanitizeDataSyncId('brand123||primary456'), 'brand123');
      expect(YTSession.sanitizeDataSyncId('primary456||'), 'primary456');
      expect(YTSession.sanitizeDataSyncId('||primary456'), 'primary456');
      expect(YTSession.sanitizeDataSyncId('null'), isNull);
      expect(YTSession.sanitizeDataSyncId(''), isNull);
    });

    test('visitorData strips whitespace and rejects undefined', () {
      expect(YTSession.sanitizeVisitorData(' Cgt abc%3D%3D \n'), 'Cgtabc%3D%3D');
      expect(YTSession.sanitizeVisitorData('undefined'), isNull);
    });

    test('authUser keeps digits only', () {
      expect(YTSession.sanitizeAuthUser('2'), '2');
      expect(YTSession.sanitizeAuthUser(null), '0');
      expect(YTSession.sanitizeAuthUser('abc'), '0');
    });
  });

  group('YTSession storage', () {
    test('round-trips through encode/decode', () {
      const s = YTSession(
        cookie: 'SAPISID=x; SID=y',
        visitorData: 'vd',
        dataSyncId: 'ds',
        authUser: '1',
        accountName: 'Name',
        accountEmail: 'a@b.c',
        accountPhotoUrl: 'https://img',
      );
      final d = YTSession.decode(s.encode())!;
      expect(d.cookie, s.cookie);
      expect(d.visitorData, 'vd');
      expect(d.dataSyncId, 'ds');
      expect(d.authUser, '1');
      expect(d.accountName, 'Name');
      expect(d.accountEmail, 'a@b.c');
      expect(d.accountPhotoUrl, 'https://img');
    });

    test('decodes the legacy {"cookie": ...} format', () {
      final d = YTSession.decode('{"cookie":"SAPISID=x; SID=y"}')!;
      expect(d.cookie, 'SAPISID=x; SID=y');
      expect(d.hasAuthCookie, isTrue);
      expect(d.authUser, '0');
      expect(d.visitorData, isNull);
    });

    test('decodes a bare cookie string', () {
      expect(YTSession.decode('SAPISID=x')!.sapisid, 'x');
    });

    test('rejects empty or broken input', () {
      expect(YTSession.decode(null), isNull);
      expect(YTSession.decode('  '), isNull);
      expect(YTSession.decode('{not json'), isNull);
      expect(YTSession.decode('{"other":1}'), isNull);
    });
  });

  group('account_menu parsing', () {
    test('reads the active account header', () {
      final data = {
        'actions': [
          {
            'openPopupAction': {
              'popup': {
                'multiPageMenuRenderer': {
                  'header': {
                    'activeAccountHeaderRenderer': {
                      'accountName': {
                        'runs': [
                          {'text': 'Jane Doe'},
                        ],
                      },
                      'email': {'simpleText': 'jane@example.com'},
                      'channelHandle': {
                        'runs': [
                          {'text': '@jane'},
                        ],
                      },
                      'accountPhoto': {
                        'thumbnails': [
                          {'url': 'https://small'},
                          {'url': 'https://large'},
                        ],
                      },
                    },
                  },
                },
              },
            },
          },
        ],
      };
      final info = YTMHttpClient.parseAccountInfo(data)!;
      expect(info.name, 'Jane Doe');
      expect(info.email, 'jane@example.com');
      expect(info.handle, '@jane');
      expect(info.photoUrl, 'https://large');
    });

    test('returns null when signed out', () {
      expect(YTMHttpClient.parseAccountInfo({'actions': []}), isNull);
    });
  });

  group('logged_in tracking param', () {
    Map<String, dynamic> withLoggedIn(String v) => {
          'responseContext': {
            'serviceTrackingParams': [
              {
                'params': [
                  {'key': 'logged_in', 'value': v},
                ],
              },
            ],
          },
        };

    test('1 is signed in, 0 is not', () {
      expect(YTMHttpClient.isLoggedInResponse(withLoggedIn('1')), isTrue);
      expect(YTMHttpClient.isLoggedInResponse(withLoggedIn('0')), isFalse);
      expect(YTMHttpClient.isLoggedInResponse({}), isFalse);
    });
  });
}
