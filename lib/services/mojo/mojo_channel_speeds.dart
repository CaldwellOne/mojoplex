import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:http/http.dart' as http;

// MojoPlex: the feed speed (Mbps) the server box measures overnight, shown in green after a channel's name.
// A Dart port of Mojo TV's services/channelSpeeds.ts: the box serves channel-speeds.json on port 8098 of the
// Jellyfin host, keyed by guide channel number; a channel is found by number, else by name. Any failure
// leaves the label out.

/// Mojo TV's speed green (#2ED30E).
const Color mojoSpeedGreen = Color(0xFF2ED30E);
const int mojoSpeedsPort = 8098;
const Duration mojoSpeedsTimeout = Duration(seconds: 4);
const Duration mojoSpeedsTtl = Duration(hours: 1);

/// `http://HOST:8098/channel-speeds.json`, HOST being the server URL's host, or null for an unusable URL.
String? mojoSpeedsUrl(String? server) {
  if (server == null || server.isEmpty) return null;
  final host = Uri.tryParse(server)?.host;
  if (host == null || host.isEmpty) return null;
  return 'http://$host:$mojoSpeedsPort/channel-speeds.json';
}

/// "5.2 Mbps" for a measured rate in kbps, else "".
String mojoSpeedLabelFor(num? kbps) => kbps == null || kbps <= 0 ? '' : '${(kbps / 1000).toStringAsFixed(1)} Mbps';

/// The parsed channel-speeds.json: look up by guide number, falling back to the channel name.
class MojoChannelSpeeds {
  final Map<String, num> _byNumber;
  final Map<String, num> _byName;
  const MojoChannelSpeeds._(this._byNumber, this._byName);
  static const empty = MojoChannelSpeeds._({}, {});

  factory MojoChannelSpeeds.fromJson(Object? json) {
    final channels = json is Map ? json['channels'] : null;
    if (channels is! Map) return empty;
    final byNumber = <String, num>{};
    final byName = <String, num>{};
    channels.forEach((key, value) {
      if (value is! Map) return;
      final kbps = value['kbps'];
      if (kbps is! num) return;
      byNumber[key.toString()] = kbps;
      final name = value['name'];
      if (name is String && name.trim().isNotEmpty) byName[name.trim().toLowerCase()] = kbps;
    });
    return MojoChannelSpeeds._(byNumber, byName);
  }

  /// "5.2 Mbps", or "" when this channel was not measured.
  String label(String? channelNumber, [String? channelName]) {
    final number = channelNumber?.trim();
    final kbps =
        (number == null || number.isEmpty ? null : _byNumber[number]) ??
        (channelName == null ? null : _byName[channelName.trim().toLowerCase()]);
    return mojoSpeedLabelFor(kbps);
  }
}

typedef MojoSpeedsFetcher = Future<Object?> Function(String url);

Future<Object?> _httpFetch(String url) async {
  final response = await http.get(Uri.parse(url), headers: {'Accept': 'application/json'}).timeout(mojoSpeedsTimeout);
  if (response.statusCode != 200) return null;
  return jsonDecode(response.body);
}

/// Loads and caches the speeds per server (about an hour); [revision] ticks when new ones arrive.
class MojoSpeedsStore {
  final MojoSpeedsFetcher fetcher;
  final DateTime Function() now;
  MojoSpeedsStore({MojoSpeedsFetcher? fetcher, DateTime Function()? now})
    : fetcher = fetcher ?? _httpFetch,
      now = now ?? DateTime.now;

  static final MojoSpeedsStore instance = MojoSpeedsStore();

  final ValueNotifier<int> revision = ValueNotifier(0);
  final Map<String, MojoChannelSpeeds> _speeds = {};
  final Map<String, DateTime> _fetchedAt = {};
  final Set<String> _inFlight = {};

  /// Starts a fetch for [server] when its cache is missing or older than an hour. Never throws.
  Future<void> ensureLoaded(String? server) async {
    final url = mojoSpeedsUrl(server);
    if (url == null || _inFlight.contains(url)) return;
    final at = _fetchedAt[url];
    if (at != null && now().difference(at) < mojoSpeedsTtl) return;
    _inFlight.add(url);
    try {
      _speeds[url] = MojoChannelSpeeds.fromJson(await fetcher(url));
    } catch (_) {
      _speeds[url] ??= MojoChannelSpeeds.empty;
    } finally {
      _fetchedAt[url] = now();
      _inFlight.remove(url);
      revision.value++;
    }
  }

  String label(String? server, String? channelNumber, [String? channelName]) {
    final url = mojoSpeedsUrl(server);
    return url == null ? '' : (_speeds[url]?.label(channelNumber, channelName) ?? '');
  }
}
