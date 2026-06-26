# Atsign Platform — SDK Reference

## Overview

The Atsign Platform provides end-to-end encrypted, decentralised communication.
Each person/service owns an **Atsign** (e.g. `@alice`) which is a human-readable
address for a cryptographically-isolated data store (secondary server).
All data is encrypted client-side; the secondary server never sees plaintext.

---

## Core Concepts

### AtKey

An `AtKey` is the address of a piece of data. Its canonical form is:

```
<key>.<namespace>@<sharedBy>
```

When shared *with* another atsign the full wire form becomes:

```
<sharedWith>:<key>.<namespace>@<sharedBy>
```

Build an AtKey in Dart:

```dart
final key = AtKey()
  ..key = 'my_data'
  ..namespace = 'myapp'
  ..sharedBy = '@alice'       // who owns / writes the key
  ..sharedWith = '@bob';      // who can read it (omit for self-key)
```

### Namespaces

Every key must carry a namespace to avoid collisions between apps.
Agree on a single namespace per application (e.g. `intel` for this project)
and stamp every key with it.

---

## at_client Package

```yaml
at_client: ^3.11.0
```

### AtClientManager

Singleton that owns the authenticated `AtClient` instance.

```dart
// After auth:
final atClient = AtClientManager.getInstance().atClient;
```

### Put (write a key)

```dart
await atClient.put(key, value,
    putRequestOptions: PutRequestOptions()..useRemoteAtServer = true);
```

`useRemoteAtServer: true` forces a sync to the secondary before returning —
required when another party needs to read the value immediately.

### Get (read a key)

```dart
final value = await atClient.get(key,
    getRequestOptions: GetRequestOptions()..useRemoteAtServer = true);
```

### Delete a key

```dart
await atClient.delete(key);
```

### List keys

```dart
final keys = await atClient.getAtKeys(regex: r'mykey.*\.intel@alice');
```

Returns a `List<AtKey>`.

### Notifications (subscribe)

```dart
atClient.notificationService
    .subscribe(regex: r'my_event\.intel@')
    .listen((notification) {
  final from   = notification.from;  // non-nullable String in at_client 3.12+
  final value  = notification.value; // String? — the payload
});
```

`subscribe` returns a `Stream<AtNotification>`.

### Notifications (send)

```dart
await atClient.notificationService.notify(
  NotificationParams.forUpdate(
    AtKey()
      ..key = 'my_event'
      ..namespace = 'intel'
      ..sharedWith = '@bob'
      ..sharedBy   = atClient.getCurrentAtSign()!,
  ),
  value: jsonEncode(payload),
);
```

---

## AtRpc — Request / Response over Notifications

`AtRpc` builds a structured RPC layer on top of at_client notifications.

### Server side (agent that handles requests)

```dart
AtRpc.server(
  atClient: atClient,
  baseNameSpace: 'intel',
  domainNameSpace: 'my_task',       // unique per RPC endpoint
  requestHandler: _handleRequest,   // RpcRequestHandler typedef
  allowList: {callerAtsign.toAtsign()},
  allowAll: false,
  enableRequestMutex: false,
).start();

Future<AtRpcResp> _handleRequest(AtRpcReq request, String fromAtsign) async {
  final payload = request.payload; // Map<String, dynamic>
  // ... process ...
  return AtRpcResp(
    reqId: request.reqId,
    respType: AtRpcRespType.success,
    payload: {'result': 'value'},
  );
}
```

`AtRpcRespType` values: `ack`, `nack`, `success`, `error`.

### Client side (caller)

```dart
final rpcClient = AtRpcClient(
  atClient: atClient,
  baseNameSpace: 'intel',
  domainNameSpace: 'my_task',
  serverAtsign: serverAtsign,
);

final Map<String, dynamic> result = await rpcClient.call(
  {'param': 'value'},
);
```

### Atsign extension type

`AtRpc.server()` `allowList` expects `Set<Atsign>`.
`Atsign` is an extension type over `String` — convert with `.toAtsign()`:

```dart
allowList: {someAtsignString.toAtsign()}
```

---

## at_cli_commons — CLI Agent Bootstrap

```yaml
at_cli_commons: ^2.2.0
```

Handles argument parsing, PKAM authentication, and AtClient setup in one call:

```dart
import 'package:at_cli_commons/at_cli_commons.dart';

void main(List<String> args) async {
  final atClient = (await CLIBase.fromCommandLineArgs(
    args,
    namespace: 'myapp',
    hide: CLIBase.hideableArgs,
  )).atClient;
}
```

Standard CLI args injected: `--atsign`, `--key-file`, `--root-domain`, etc.

**Unique hive storage per agent** (avoids lock conflicts when running multiple agents):

```dart
import 'package:uuid/uuid.dart';
import 'dart:io';

final tmpDir = Directory.systemTemp
    .createTempSync('agent_${Uuid().v4()}_').path;
// Pass via CLIBase before calling fromCommandLineArgs if needed,
// or accept the default temp path auto-created by CLIBase.
```

---

## at_client_flutter — Flutter Auth

```yaml
at_client_flutter: ^1.0.1   # (resolves to 1.1.x)
at_auth: ^3.1.0              # needed for AtAuthRequest / AtKeys types
```

### Web-compatible .atKeys authentication

`at_client_flutter`'s `AtKeysFileDialog` uses `dart:io` internally and is not
web-safe. Use `FilePicker.pickFiles(withData: true)` directly and implement a
memory-backed `AtKeysIo`:

```dart
import 'package:at_auth/at_auth.dart';
import 'package:file_picker/file_picker.dart';

class BytesAtKeysIo extends WrittenAtKeysIo {
  final Uint8List _bytes;
  BytesAtKeysIo(this._bytes);

  @override
  Future<AtKeys> read(String atSign) async {
    Map<String, dynamic> data = jsonDecode(utf8.decode(_bytes));
    data = await decodeAtKeys(data);
    return decryptAtKeysWithSelfEncKey(data, PkamAuthMode.keysFile);
  }

  @override
  Future write(String atSign, AtKeys atKeys) async {}
}

// Usage:
final result = await FilePicker.pickFiles(
  type: FileType.custom, allowedExtensions: ['atKeys'], withData: true);
final atKeysIo = BytesAtKeysIo(result!.files.single.bytes!);

// Parse atsign from filename "alice_key.atKeys" -> "@alice"
final base = filename.replaceFirst(RegExp(r'\.[aA][tT][kK]eys$'), '');
final atSign = '@${base.replaceFirst(RegExp(r'_key$'), '')}';

final authRequest = AtAuthRequest(atSign,
    atKeysIo: atKeysIo, rootDomain: AtRootDomain.atsignDomain);

final response = await PkamDialog.show(context, request: authRequest);
```

### Finish wiring up AtClient

```dart
final acp = AtClientPreference()
  ..rootDomain = authRequest.rootDomain.rootDomain
  ..rootPort   = authRequest.rootDomain.rootPort
  ..namespace  = 'myapp'
  ..commitLogPath  = 'myapp_storage'  // on web: IndexedDB prefix
  ..hiveStoragePath = 'myapp_storage';

await AtClientManager.getInstance().setCurrentAtSign(
  response.atSign,
  'myapp',
  acp,
  enrollmentId: response.enrollmentId,
  atChops:  response.atChops,
  atLookUp: response.atLookUp,
);
```

---

## Data Sync Notes

- `useRemoteAtServer: true` on Put/Get forces immediate round-trip to the secondary.
  Use it whenever another party must read the value before the local sync cycle runs.
- Notifications are delivered in near real-time without needing to poll.
- The local Hive cache is eventually consistent with the remote secondary server.

---

## Keep-Alive Pattern (CLI agents)

CLI agents must not exit after startup. Hang indefinitely with:

```dart
await Future.delayed(const Duration(days: 365));
```

---

## Security Model

- All keys are encrypted with the owner's keys before leaving the device.
- `sharedWith` keys are double-encrypted: once with the owner's self-enc key,
  once with the recipient's public encryption key.
- The Orchestrator validates every inbound notification's `from` field against a
  live authorization registry before processing, providing runtime access control.
