import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/chain/model/multi_hop_plan.dart';

Map<String, dynamic> proxy(String tag, {String type = 'vless'}) => {
  'tag': tag, 'type': type, 'server': 'example.invalid', 'server_port': 443,
  'uuid': '00000000-0000-4000-8000-000000000001',
  'tls': {'enabled': true, 'reality': {'enabled': true}},
};

void main() {
  const a = MultiHopSelection(profileId: 'a', outboundTag: 'same');
  const b = MultiHopSelection(profileId: 'b', outboundTag: 'same');
  const c = MultiHopSelection(profileId: 'c', outboundTag: 'third');

  test('links independent profiles in device-to-internet order', () {
    final first = proxy('same');
    final last = proxy('same');
    final plan = MultiHopPlan.build(selections: [a, b, c], parsedProfiles: {
      'a': {'outbounds': [first]},
      'b': {'outbounds': [last]},
      'c': {'outbounds': [proxy('third', type: 'trojan')]},
    });
    expect(plan.outbounds.first.containsKey('detour'), isFalse);
    expect(plan.outbounds[1]['detour'], 'chainvpn-hop-1');
    expect(plan.outbounds[2]['detour'], 'chainvpn-hop-2');
    expect(plan.exitTag, 'chainvpn-hop-3');
    final saved = jsonDecode(plan.toLocalProfileJson()) as Map;
    final nodes = saved['outbounds'] as List;
    expect(nodes[0]['tag'], 'chainvpn-hop-1 §hide§');
    expect(nodes[1]['detour'], nodes[0]['tag']);
    expect(nodes[2]['detour'], nodes[1]['tag']);
    expect(nodes[2]['tag'], plan.exitTag);
    expect(first['tag'], 'same');
    expect(last.containsKey('detour'), isFalse);
    expect(plan.outbounds.first['tls'], first['tls']);
    expect(identical(plan.outbounds.first['tls'], first['tls']), isFalse);
  });

  test('rejects duplicate selections, absent nodes, groups and existing detours', () {
    final profiles = <String, Map<String, dynamic>>{
      'a': {'outbounds': [proxy('same')]},
      'b': {'outbounds': [proxy('same')]},
    };
    void rejects(List<MultiHopSelection> hops) => expect(
      () => MultiHopPlan.build(selections: hops, parsedProfiles: profiles),
      throwsFormatException,
    );
    rejects([a]);
    rejects([a, a]);
    rejects([a, c]);
    profiles['b'] = {'outbounds': [proxy('same', type: 'selector')]};
    rejects([a, b]);
    profiles['b'] = {'outbounds': [proxy('same')..['detour'] = 'other']};
    rejects([a, b]);
    profiles['b'] = {'outbounds': [proxy('same'), proxy('same')]};
    rejects([a, b]);
  });
}
