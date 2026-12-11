# Multi-hop VPN (experimental)

## Use
Import two or more keys/subscriptions using Hiddify's usual import feature.
Disconnect the VPN. Open Profiles, tap the chain/link icon, select a profile
and concrete server for each hop in device-to-internet order, and create a local
profile. Connect using the standard Hiddify button only for controlled tests.

This is a snapshot, not a live subscription. To refresh, update the source
profiles and recreate the chain. Two to eight hops are supported; supported
concrete proxy types are VLESS (including Reality), VMess, Trojan, Shadowsocks,
SOCKS and HTTP. Runtime protocol compatibility is not established.
Unsupported dependencies are rejected. Intermediate nodes are hidden using
the Hiddify core's §hide§ convention and each subsequent node has its
detour set to the preceding one.

## Release blockers
- Run flutter analyze and flutter test test/features/chain/multi_hop_plan_test.dart.
- Confirm the exact bundled core preserves the detour links and excludes the
  intermediate proxies from selectors and automatic balancing.
- Verify iOS/Windows real connections with controlled test servers: entry sees
  device address, exit sees entry address, destination sees exit address.
- Test unreachable entry, unreachable exit, UDP, DNS, IPv6, app restart,
  connection changes, backgrounding and subscription expiry.
- Check global Hiddify routing, direct/bypass rules, DNS bootstrap, chain modes,
  and iOS Network Extension behavior. This version does not enforce all-traffic
  fail-closed routing. Do not use as a verified privacy or kill-switch feature.
- Build and sign iOS app and packet-tunnel extension using matching Apple
  provisioning profiles and entitlements. Never put signing secrets in Git.
- Implement live profile references, automatic updates, and compatible automatic
  proxy selection before treating the feature as production-ready.

No production release or claim of successful traffic tests is made.
