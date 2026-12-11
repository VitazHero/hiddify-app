import 'dart:convert';

import 'package:hiddify/features/chain/model/multi_hop_plan.dart';
import 'package:hiddify/features/profile/data/profile_repository.dart';

/// Read-only bridge to the existing profile store.
class MultiHopProfileLoader {
  const MultiHopProfileLoader(this.repository);
  final ProfileRepository repository;

  Future<MultiHopPlan> prepare(List<MultiHopSelection> selections) async {
    if (selections.length < 2 || selections.length > 8) {
      throw const FormatException('Choose between 2 and 8 hops.');
    }
    final profiles = <String, Map<String, dynamic>>{};
    for (final id in selections.map((s) => s.profileId).toSet()) {
      final raw = await repository.getRawConfig(id).run();
      final content = raw.match(
        (_) => throw const FormatException('A selected profile could not be read.'),
        (value) => value,
      );
      Object? decoded;
      try {
        decoded = jsonDecode(content);
      } on FormatException {
        // Do not expose the original content, which may contain secrets.
        throw const FormatException('A selected profile is not plain JSON.');
      }
      if (decoded is! Map<String, dynamic> || decoded['outbounds'] is! List) {
        throw const FormatException('A selected profile has no readable outbounds.');
      }
      profiles[id] = decoded;
    }
    return MultiHopPlan.build(selections: selections, parsedProfiles: profiles);
  }
}
