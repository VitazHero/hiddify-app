import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:hiddify/features/chain/data/multi_hop_profile_service.dart';
import 'package:hiddify/features/chain/model/multi_hop_plan.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Experimental local-profile constructor. Never starts a connection itself.
class MultiHopPage extends ConsumerStatefulWidget {
  const MultiHopPage({super.key, required this.profiles});
  final List<ProfileEntity> profiles;

  @override
  ConsumerState<MultiHopPage> createState() => _MultiHopPageState();
}

class _Hop {
  String? profileId;
  String? tag;
  List<String> tags = [];
}

class _MultiHopPageState extends ConsumerState<MultiHopPage> {
  final _hops = <_Hop>[_Hop(), _Hop()];
  final _name = TextEditingController(text: 'Chain VPN');
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _tr(String en, String ru) =>
      Localizations.localeOf(context).languageCode == 'ru' ? ru : en;

  Future<void> _select(_Hop hop, String? profileId) async {
    if (profileId == null || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
      hop.profileId = profileId;
      hop.tag = null;
      hop.tags = [];
    });
    try {
      final repo = ref.read(profileRepositoryProvider).requireValue;
      final result = await repo.generateConfig(profileId).run();
      final decoded = jsonDecode(result.match(
        (_) => throw const FormatException('Profile unavailable'),
        (value) => value,
      ));
      if (decoded is! Map || decoded['outbounds'] is! List) {
        throw const FormatException('Invalid profile');
      }
      final tags = <String>{};
      for (final node in (decoded['outbounds'] as List).whereType<Map>()) {
        final tag = node['tag'];
        if (tag is String && tag.isNotEmpty && !tag.contains('§hide§') &&
            MultiHopPlan.supportedTypes.contains(node['type'])) {
          tags.add(tag);
        }
      }
      if (!mounted) return;
      setState(() {
        hop.tags = tags.toList();
        if (hop.tags.length == 1) hop.tag = hop.tags.single;
        if (hop.tags.isEmpty) {
          _message = _tr('No supported proxies in this profile.', 'В профиле нет поддерживаемых серверов.');
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _message = _tr('Cannot read this profile.', 'Не удалось прочитать профиль.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy || _hops.any((hop) => hop.profileId == null || hop.tag == null)) return;
    if (ref.read(connectionNotifierProvider).asData?.value is! Disconnected) {
      setState(() => _message = _tr('Disconnect VPN first.', 'Сначала отключите VPN.'));
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final repo = ref.read(profileRepositoryProvider).requireValue;
      final plan = await MultiHopProfileService(repo).build([
        for (final hop in _hops)
          MultiHopSelection(profileId: hop.profileId!, outboundTag: hop.tag!),
      ]);
      if (!mounted) return;
      if (ref.read(connectionNotifierProvider).asData?.value is! Disconnected) {
        throw const FormatException('VPN must be disconnected');
      }
      final name = _name.text.trim();
      final result = await repo.addLocal(
        plan.toLocalProfileJson(),
        userOverride: UserOverride(name: name.isEmpty ? 'Chain VPN' : name),
      ).run();
      result.match((_) => throw const FormatException('Core rejected profile'), (_) {});
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _message = _tr(
          'Cannot create this chain. Check the selected proxies and their compatibility.',
          'Не удалось создать цепочку. Проверьте выбранные серверы и их совместимость.',
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_busy && _hops.every((hop) => hop.profileId != null && hop.tag != null);
    return Scaffold(
      appBar: AppBar(title: Text(_tr('VPN chain (experimental)', 'Цепочка VPN (эксперимент)'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(_tr(
              'Device → first proxy → next proxies → Internet. Creates a local snapshot, not an automatically updated subscription. Existing routing and DNS settings apply. Leak protection has not been verified.',
              'Устройство → первый сервер → следующие серверы → интернет. Создаётся локальная копия, без автообновления подписок. Действуют настройки маршрутизации и DNS Hiddify. Защита от утечек не проверена.',
            )),
            const SizedBox(height: 16),
            TextField(controller: _name, enabled: !_busy, decoration: InputDecoration(labelText: _tr('Profile name', 'Название профиля'))),
            for (var i = 0; i < _hops.length; i++)
              Card(
                key: ObjectKey(_hops[i]),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Expanded(child: Text('${i + 1}. ${i == 0 ? _tr('Entry', 'Вход') : i == _hops.length - 1 ? _tr('Exit', 'Выход') : _tr('Relay', 'Промежуточный')}')),
                        IconButton(onPressed: _busy || i == 0 ? null : () => setState(() { final hop = _hops.removeAt(i); _hops.insert(i - 1, hop); }), icon: const Icon(Icons.arrow_upward)),
                        IconButton(onPressed: _busy || i == _hops.length - 1 ? null : () => setState(() { final hop = _hops.removeAt(i); _hops.insert(i + 1, hop); }), icon: const Icon(Icons.arrow_downward)),
                        IconButton(onPressed: _busy || _hops.length <= 2 ? null : () => setState(() => _hops.removeAt(i)), icon: const Icon(Icons.delete_outline)),
                      ]),
                      DropdownButton<String>(
                        isExpanded: true,
                        value: _hops[i].profileId,
                        hint: Text(_tr('Choose profile', 'Выберите профиль')),
                        items: [for (final profile in widget.profiles) DropdownMenuItem(value: profile.id, child: Text(profile.name, overflow: TextOverflow.ellipsis))],
                        onChanged: _busy ? null : (value) => _select(_hops[i], value),
                      ),
                      DropdownButton<String>(
                        isExpanded: true,
                        value: _hops[i].tag,
                        hint: Text(_tr('Choose server', 'Выберите сервер')),
                        items: [for (final tag in _hops[i].tags) DropdownMenuItem(value: tag, child: Text(tag, overflow: TextOverflow.ellipsis))],
                        onChanged: _busy ? null : (value) => setState(() => _hops[i].tag = value),
                      ),
                    ],
                  ),
                ),
              ),
            OutlinedButton.icon(
              onPressed: _busy || _hops.length >= 8 ? null : () => setState(() => _hops.add(_Hop())),
              icon: const Icon(Icons.add),
              label: Text(_tr('Add hop', 'Добавить звено')),
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_message != null) Text(_message!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: ready ? _save : null,
              child: Text(_tr('Create local profile', 'Создать локальный профиль')),
            ),
          ],
        ),
      ),
    );
  }
}
