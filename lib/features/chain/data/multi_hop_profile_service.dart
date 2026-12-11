import 'dart:convert';

import 'package:hiddify/features/chain/model/multi_hop_plan.dart';
import 'package:hiddify/features/profile/data/profile_repository.dart';

/// Resolves saved profiles using Hiddify's existing parser. This is a planning
/// API only: it never activates a profile or starts the tunnel.
class MultiHopProfileService {
  const MultiHopProfileService(this._profiles);
  final ProfileRepository _profiles;

  Future<MultiHopPlan> build(List<MultiHopSelection> selections) async {
    if (selections.length < 2 || selections.length > 8) {
      throw const FormatException('Choose between 2 and 8 hops.');
    }
    final configs = <String, Map<String, dynamic>>{};
    for (final selection in selections) {
      if (configs.containsKey(selection.profileId)) continue;
      final result = await _profiles.generateConfig(selection.profileId).run();
      final content = result.match(
        (_) => throw const FormatException('Unable to parse a selected profile.'),
        (value) => value,
      );
      // Do not include the underlying parser error or profile contents in
      // exceptions: subscription configurations can contain private keys.
      try {
        final decoded = jsonDecode(content);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Expected a JSON object.');
        }
        configs[selection.profileId] = decoded;
      } on FormatException {
        throw const FormatException('Invalid parsed profile configuration.');
      }
    }
    return MultiHopPlan.build(selections: selections, parsedProfiles: configs);
  }
}
