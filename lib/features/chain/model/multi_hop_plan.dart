import 'dart:convert';

/// A selected concrete proxy from a parsed profile, in device-to-internet order.
class MultiHopSelection {
  const MultiHopSelection({required this.profileId, required this.outboundTag});
  final String profileId;
  final String outboundTag;
}

/// Pure configuration builder; does not start the VPN or alter existing profiles.
/// The caller must route traffic exclusively to [exitTag] and validate the
/// complete configuration with the actual core before attempting a connection.
class MultiHopPlan {
  MultiHopPlan._(this.outbounds, this.exitTag);
  final List<Map<String, dynamic>> outbounds;
  final String exitTag;

  /// Hiddify's builder excludes tags containing §hide§ from its selector.
  /// Keep intermediate hops addressable only as detours, not as exit choices.
  String toLocalProfileJson() {
    final tags = <String, String>{
      for (final node in outbounds)
        node['tag'] as String: node['tag'] == exitTag
            ? exitTag
            : "${node['tag']} §hide§",
    };
    return jsonEncode({
      'outbounds': [
        for (final node in outbounds)
          {
            ...node,
            'tag': tags[node['tag']],
            if (node.containsKey('detour')) 'detour': tags[node['detour']],
          },
      ],
    });
  }

  static const supportedTypes = {'vless', 'vmess', 'trojan', 'shadowsocks', 'socks', 'http'};

  static MultiHopPlan build({
    required List<MultiHopSelection> selections,
    required Map<String, Map<String, dynamic>> parsedProfiles,
  }) {
    if (selections.length < 2 || selections.length > 8) {
      throw const FormatException('Choose between 2 and 8 hops.');
    }

    final seen = <(String, String)>{};
    final result = <Map<String, dynamic>>[];
    for (var i = 0; i < selections.length; i++) {
      final selection = selections[i];
      if (!seen.add((selection.profileId, selection.outboundTag))) {
        throw FormatException('Repeated hop at position ${i + 1}.');
      }
      final config = parsedProfiles[selection.profileId];
      final source = config?['outbounds'];
      if (source is! List) {
        throw FormatException('Missing parsed profile for hop ${i + 1}.');
      }
      final matches = source.whereType<Map>().where((node) => node['tag'] == selection.outboundTag).toList();
      if (matches.length != 1) {
        throw FormatException('Missing or ambiguous proxy at hop ${i + 1}.');
      }

      // Copy nested transport/TLS/credential fields without modifying the source.
      final node = (jsonDecode(jsonEncode(matches.single)) as Map).cast<String, dynamic>();
      if (!supportedTypes.contains(node['type'])) {
        throw FormatException('Unsupported concrete proxy at hop ${i + 1}.');
      }
      if (node['server'] is! String || (node['server'] as String).trim().isEmpty ||
          node['server_port'] is! int || (node['server_port'] as int) < 1 ||
          (node['server_port'] as int) > 65535) {
        throw FormatException('Invalid server address or port at hop ${i + 1}.');
      }

      // A pre-existing dependency or local routing option cannot safely be
      // transplanted between profiles. Reject it instead of silently bypassing it.
      for (final field in ['detour', 'domain_resolver', 'bind_interface', 'inet4_bind_address',
        'inet6_bind_address', 'routing_mark', 'network_strategy', 'network_type',
        'fallback_network_type', 'fallback_delay', 'netns']) {
        final value = node.remove(field);
        if (value != null && value != '' && value != false && value != 0) {
          throw FormatException('Unsupported routing dependency at hop ${i + 1}: $field.');
        }
      }
      node['tag'] = 'chainvpn-hop-${i + 1}';
      if (i > 0) node['detour'] = result.last['tag'];
      result.add(node);
    }

    return MultiHopPlan._(List.unmodifiable(result), result.last['tag'] as String);
  }
}
