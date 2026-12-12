/// Where a track's moving artwork can come from. The user switches each one
/// on or off and orders them (Settings, Appearance, Animated artwork).
enum MotionSource {
  appleMusic('Apple Music motion', 'Moving album covers'),
  spotifyCanvas('Spotify Canvas', 'Short looping video made for the track');

  const MotionSource(this.title, this.subtitle);

  final String title;
  final String subtitle;
}

/// The saved priority as a full list: unknown and repeated names are dropped,
/// and sources missing from [names] follow in their default order.
List<MotionSource> parseMotionOrder(List<String>? names) {
  final byName = MotionSource.values.asNameMap();
  return {
    for (final n in names ?? const <String>[]) ?byName[n],
    ...MotionSource.values,
  }.toList();
}

/// [order] without the sources that are switched off.
List<MotionSource> activeMotionSources(
  List<MotionSource> order, {
  required bool appleMusic,
  required bool spotifyCanvas,
}) =>
    [
      for (final s in order)
        if (switch (s) {
          MotionSource.appleMusic => appleMusic,
          MotionSource.spotifyCanvas => spotifyCanvas,
        })
          s,
    ];
