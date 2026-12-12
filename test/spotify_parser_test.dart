import 'package:flipside/core/api/spotify_matcher.dart';
import 'package:flipside/core/api/spotify_parser.dart';
import 'package:flipside/core/auth/spotify_session.dart';
import 'package:flipside/core/models/music_models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _track({
  String id = '4iV5W9uYEdYUVa79Axb7Rh',
  String name = 'Bohemian Rhapsody - Remastered 2011',
  int ms = 354320,
  String? isrc = 'GBUM71029604',
}) =>
    {
      'type': 'track',
      'id': id,
      'name': name,
      'duration_ms': ms,
      'explicit': false,
      'is_local': false,
      'artists': [
        {'id': '1dfeR4HaWDbWqFHLkxsg1d', 'name': 'Queen'},
      ],
      'album': {
        'id': '6i6folBtxKV28WX3msQ4FE',
        'name': 'A Night At The Opera (2011 Remaster)',
        'images': [
          {'url': 'https://i.scdn.co/image/small', 'width': 64, 'height': 64},
          {'url': 'https://i.scdn.co/image/large', 'width': 640, 'height': 640},
        ],
      },
      if (isrc != null) 'external_ids': {'isrc': isrc},
    };

FlipTrack _yt(String title, String artist, int seconds, {String type = 'MUSIC_VIDEO_TYPE_ATV'}) =>
    FlipTrack(
      id: 'yt-$title',
      title: title,
      artistName: artist,
      artists: [FlipArtistRef(name: artist, id: 'UC$artist')],
      duration: Duration(seconds: seconds),
      videoType: type,
    );

void main() {
  group('SpotifyParser', () {
    test('parses a full track', () {
      final t = SpotifyParser.track(_track())!;
      expect(t.id, '4iV5W9uYEdYUVa79Axb7Rh');
      expect(t.source, FlipSource.spotify);
      expect(t.artistName, 'Queen');
      expect(t.artists.single.id, '1dfeR4HaWDbWqFHLkxsg1d');
      expect(t.albumName, 'A Night At The Opera (2011 Remaster)');
      expect(t.thumbnailUrl, 'https://i.scdn.co/image/large');
      expect(t.duration, const Duration(milliseconds: 354320));
      expect(t.isrc, 'GBUM71029604');
    });

    test('skips local files, episodes and removed tracks', () {
      expect(SpotifyParser.track({..._track(), 'is_local': true}), isNull);
      expect(SpotifyParser.track({..._track(), 'type': 'episode'}), isNull);
      expect(SpotifyParser.track({..._track(), 'id': null}), isNull);
    });

    test('reads playlist entries in the 2026 (item) and older (track) shapes', () {
      expect(SpotifyParser.playlistEntry({'item': _track()})?.title,
          'Bohemian Rhapsody - Remastered 2011');
      expect(SpotifyParser.playlistEntry({'track': _track()})?.id, '4iV5W9uYEdYUVa79Axb7Rh');
      expect(SpotifyParser.playlistEntry({'added_at': '2024-01-01'}), isNull);
    });

    test('parses playlist metadata with items.total or tracks.total', () {
      final p2026 = SpotifyParser.playlist({
        'id': 'p1',
        'name': 'Road trip',
        'description': 'Songs &amp; <a href="x">more</a>',
        'owner': {'id': 'u1', 'display_name': 'Sam'},
        'images': [
          {'url': 'https://img/p1', 'width': 300},
        ],
        'items': {'total': 42},
      })!;
      expect(p2026.title, 'Road trip');
      expect(p2026.author, 'Sam');
      expect(p2026.trackCount, 42);
      expect(p2026.description, 'Songs & more');
      expect(p2026.source, FlipSource.spotify);

      final pOld = SpotifyParser.playlist({
        'id': 'p2',
        'name': 'Old',
        'owner': {'id': 'u2'},
        'tracks': {'total': 7},
      })!;
      expect(pOld.trackCount, 7);
      expect(pOld.author, 'u2');
    });

    test('album tracks inherit the album artwork', () {
      final a = SpotifyParser.album({
        'id': 'a1',
        'name': 'Views',
        'album_type': 'album',
        'release_date': '2016-04-29',
        'total_tracks': 2,
        'artists': [
          {'id': 'ar1', 'name': 'Drake'},
        ],
        'images': [
          {'url': 'https://img/views', 'width': 640},
        ],
        'tracks': {
          'items': [
            {'id': 't1', 'name': 'Keep the Family Close', 'duration_ms': 328000, 'artists': [
              {'id': 'ar1', 'name': 'Drake'},
            ]},
            {'id': 't2', 'name': '9', 'duration_ms': 255000, 'artists': [
              {'id': 'ar1', 'name': 'Drake'},
            ]},
          ],
        },
      })!;
      expect(a.year, '2016');
      expect(a.type, 'Album');
      expect(a.tracks, hasLength(2));
      expect(a.tracks.first.thumbnailUrl, 'https://img/views');
      expect(a.tracks.first.albumName, 'Views');
      expect(a.trackCountText, '2 songs');
      expect(a.durationText, '9 min');
    });

    test('parses search results', () {
      final r = SpotifyParser.searchResults({
        'tracks': {
          'items': [_track()],
        },
        'artists': {
          'items': [
            {'id': 'ar', 'name': 'Queen', 'genres': ['rock', 'glam rock', 'classic rock']},
          ],
        },
        'playlists': {
          'items': [null, {'id': 'p', 'name': 'Queen essentials', 'owner': {'id': 'spotify'}}],
        },
      });
      expect(r.tracks, hasLength(1));
      expect(r.artists.single.subscribers, 'rock, glam rock');
      expect(r.playlists.single.title, 'Queen essentials');
      expect(r.topResult, isA<FlipTrack>());
    });

    test('encodes and decodes a web-player session and rejects legacy PKCE sessions', () {
      final expiresAt = DateTime.now().millisecondsSinceEpoch + 3600000;
      final s = SpotifySession(
        spDc: 'AQB_dc',
        spKey: 'key_1',
        accessToken: 'tok_1',
        expiresAtMs: expiresAt,
        accountName: 'Sam',
      );
      expect(s.isExpired, isFalse);
      final round = SpotifySession.decode(s.encode())!;
      expect(round.spDc, 'AQB_dc');
      expect(round.spKey, 'key_1');
      expect(round.accessToken, 'tok_1');
      expect(round.accountName, 'Sam');

      // Legacy PKCE v1 session without spDc is discarded cleanly.
      expect(
        SpotifySession.decode('{"accessToken":"a","refreshToken":"r","expiresInSeconds":3600}'),
        isNull,
      );
    });

    test('parses Pathfinder GraphQL track, playlist, home and search shapes', () {
      final gqlTrack = SpotifyParser.gqlTrack({
        '__typename': 'Track',
        'uri': 'spotify:track:abc123',
        'name': 'Midnight City',
        'duration': {'totalMilliseconds': 243000},
        'contentRating': {'label': 'NONE'},
        'artists': {
          'items': [
            {
              'uri': 'spotify:artist:ar1',
              'profile': {'name': 'M83'},
            },
          ],
        },
        'albumOfTrack': {
          'uri': 'spotify:album:al1',
          'name': "Hurry Up, We're Dreaming",
          'coverArt': {
            'sources': [
              {'url': 'https://i.scdn.co/small', 'width': 64},
              {'url': 'https://i.scdn.co/big', 'width': 640},
            ],
          },
        },
      })!;
      expect(gqlTrack.id, 'abc123');
      expect(gqlTrack.artistName, 'M83');
      expect(gqlTrack.albumId, 'al1');
      expect(gqlTrack.thumbnailUrl, 'https://i.scdn.co/big');
      expect(gqlTrack.duration, const Duration(milliseconds: 243000));
      expect(gqlTrack.source, FlipSource.spotify);

      final gqlPl = SpotifyParser.gqlLibraryPlaylist({
        '_uri': 'spotify:playlist:pl1',
        'data': {
          '__typename': 'Playlist',
          'name': 'Night Drive',
          'description': 'Synth &amp; chill',
          'images': {
            'items': [
              {
                'sources': [
                  {'url': 'https://i.scdn.co/pl', 'width': 300},
                ],
              },
            ],
          },
          'ownerV2': {
            'data': {'uri': 'spotify:user:u1', 'name': 'Alex'},
          },
          'content': {'totalCount': 18},
        },
      })!;
      expect(gqlPl.id, 'pl1');
      expect(gqlPl.title, 'Night Drive');
      expect(gqlPl.author, 'Alex');
      expect(gqlPl.trackCount, 18);
      expect(gqlPl.description, 'Synth & chill');

      final shelves = SpotifyParser.gqlHomeShelves({
        'sectionContainer': {
          'sections': {
            'items': [
              {
                'data': {
                  'title': {'transformedLabel': 'Made For You'},
                },
                'sectionItems': {
                  'items': [
                    {
                      'content': {
                        '__typename': 'PlaylistResponseWrapper',
                        'data': {
                          '__typename': 'Playlist',
                          'uri': 'spotify:playlist:mix1',
                          'name': 'Daily Mix 1',
                          'ownerV2': {
                            'data': {'name': 'Spotify'},
                          },
                          'images': {
                            'items': [
                              {
                                'sources': [
                                  {'url': 'https://i.scdn.co/mix1', 'width': 300},
                                ],
                              },
                            ],
                          },
                        },
                      },
                    },
                  ],
                },
              },
            ],
          },
        },
      });
      expect(shelves, hasLength(1));
      expect(shelves.single.title, 'Made For You');
      expect(shelves.single.items.single, isA<FlipPlaylist>());
    });
  });

  group('Spotify sp_dc Auth Helpers', () {
    test('parseCookieInput extracts sp_dc and sp_key from raw or Cookie header inputs', () {
      final raw = SpotifyParser.parseCookieInput('AQB_raw_token');
      expect(raw.spDc, 'AQB_raw_token');
      expect(raw.spKey, isEmpty);

      final header = SpotifyParser.parseCookieInput(
        'Cookie: sp_t=xyz; sp_dc="AQB_hdr"; sp_key=k_123; other=1',
      );
      expect(header.spDc, 'AQB_hdr');
      expect(header.spKey, 'k_123');

      final override = SpotifyParser.parseCookieInput(
        'sp_dc=AQB_hdr; sp_key=k_old',
        manualKey: 'k_manual',
      );
      expect(override.spDc, 'AQB_hdr');
      expect(override.spKey, 'k_manual');
    });

    test('generateTotp produces RFC 6238 6-digit HMAC-SHA1 code', () {
      // Expected value computed independently with Python hmac/hashlib.
      const secret =
          'GM3TMMJTGYZTQNZVGM4DINJZHA4TGOBYGMZTCMRTGEYDSMJRHE4TEOBUG4YTCMRUGQ4DQOJUGQYTAMRRGA2TCMJSHE3TCMBY';
      expect(SpotifyParser.generateTotp(secret, 1700000000), '371599');
    });
  });

  group('SpotifyMatcher.score', () {
    final sp = SpotifyParser.track(_track())!;

    test('accepts the same recording', () {
      expect(SpotifyMatcher.score(sp, _yt('Bohemian Rhapsody', 'Queen', 355)), greaterThan(0));
    });

    test('rejects a live version, another artist, or a different length', () {
      expect(SpotifyMatcher.score(sp, _yt('Bohemian Rhapsody (Live Aid)', 'Queen', 356)), 0);
      expect(SpotifyMatcher.score(sp, _yt('Bohemian Rhapsody', 'Panic! At The Disco', 355)), 0);
      expect(SpotifyMatcher.score(sp, _yt('Bohemian Rhapsody', 'Queen', 420)), 0);
    });

    test('prefers the song to the music video', () {
      final song = SpotifyMatcher.score(sp, _yt('Bohemian Rhapsody', 'Queen', 355));
      final video = SpotifyMatcher.score(
          sp, _yt('Bohemian Rhapsody', 'Queen', 359, type: 'MUSIC_VIDEO_TYPE_OMV'));
      expect(song, greaterThan(video));
    });

    test('an official video may run longer than the song, a little shorter at most', () {
      final intro = _yt('Bohemian Rhapsody', 'Queen', 355 + 90, type: 'MUSIC_VIDEO_TYPE_OMV');
      expect(SpotifyMatcher.score(sp, intro), 0);
      expect(SpotifyMatcher.score(sp, intro, video: true), greaterThan(0));
      expect(
        SpotifyMatcher.score(sp, _yt('Bohemian Rhapsody', 'Queen', 355 + 150, type: 'MUSIC_VIDEO_TYPE_OMV'),
            video: true),
        0,
      );
      expect(
        SpotifyMatcher.score(sp, _yt('Bohemian Rhapsody', 'Queen', 355 - 30, type: 'MUSIC_VIDEO_TYPE_OMV'),
            video: true),
        0,
      );
    });

    test('an ISRC hit may differ in title, not in length', () {
      final retitled = _yt('Bohemian Rhapsody (2011 Mix)', 'Queen', 354);
      expect(SpotifyMatcher.score(sp, retitled, fromIsrc: true), greaterThan(0));
      final wrong = _yt('Something Else', 'Nobody', 120);
      expect(SpotifyMatcher.score(sp, wrong, fromIsrc: true), 0);
    });

    test('baseTitle drops remaster and featuring notes', () {
      expect(SpotifyMatcher.baseTitle('Bohemian Rhapsody - Remastered 2011'), 'bohemian rhapsody');
      expect(SpotifyMatcher.baseTitle('Stay (with Justin Bieber)'), 'stay');
      expect(SpotifyMatcher.baseTitle('Sicko Mode feat. Drake'), 'sicko mode');
    });
  });
}
