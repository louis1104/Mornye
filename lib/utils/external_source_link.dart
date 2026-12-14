import 'package:mornye/models/track.dart';
import 'package:mornye/utils/service_track_link.dart';

/// The page an item came from on its own site, such as a release page.
class ExternalSourceLink {
  const ExternalSourceLink(this.url, this.serviceName);

  final Uri url;

  /// The site's name for menu labels, such as "Bandcamp".
  final String serviceName;
}

/// Second-level names that sit before a country code, as in `bbc.co.uk`.
const _secondLevelNames = {'co', 'com', 'org', 'net', 'ac', 'gov'};

/// The site name a [host] stands for: "Bandcamp" for `artist.bandcamp.com`.
String externalServiceName(String host) {
  final labels = host
      .toLowerCase()
      .split('.')
      .where((label) => label.isNotEmpty)
      .toList();
  if (labels.length < 2) return host;
  var index = labels.length - 2;
  if (index > 0 &&
      labels.last.length == 2 &&
      _secondLevelNames.contains(labels[index])) {
    index -= 1;
  }
  final name = labels[index];
  return name[0].toUpperCase() + name.substring(1);
}

/// The page [track] came from, for items whose source sent a web link and
/// that the app has no streaming-service link for. Those that have one keep
/// their own "Copy link" action.
ExternalSourceLink? externalSourceLinkFor(Track track) {
  if (serviceTrackLinkFor(track) != null) return null;
  final raw = track.externalUrl;
  if (raw == null) return null;
  final url = Uri.tryParse(raw);
  if (url == null || url.host.isEmpty) return null;
  return ExternalSourceLink(url, externalServiceName(url.host));
}
