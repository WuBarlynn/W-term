import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:wterm/src/rust/api/client.dart' as client;
import 'package:wterm/src/rust/frb_generated.dart';

void main() {
  test('T16 FRB reads structured fixture command results', () async {
    const library = String.fromEnvironment('WTERM_NATIVE_LIB');
    const port = int.fromEnvironment('WTERM_TEST_PORT');
    expect(library, isNotEmpty, reason: 'Run scripts/test-core.sh');
    expect(port, greaterThan(0));
    await RustLib.init(externalLibrary: ExternalLibrary.open(library));
    String? id;
    try {
      final identity = await client.probeServer(host: '127.0.0.1', port: port);
      id = identity.connectionId;
      await client.authenticate(
        connectionId: id,
        approvedFingerprint: identity.fingerprint,
        username: 'wterm',
        password: 'wterm-test-only',
        privateKey: '',
        passphrase: '',
        environment: const [],
      );

      final ok = await client.runCommandResult(
        connectionId: id,
        command: 'wterm-fixture-ok',
      );
      expect(ok.stdout, 'FIXTURE_STDOUT');
      expect(ok.stderr, isEmpty);
      expect(ok.exitCode, 0);
      expect(ok.timedOut, isFalse);
      expect(ok.truncated, isFalse);
      expect(await ok.succeeded(), isTrue);

      final failed = await client.runCommandResult(
        connectionId: id,
        command: 'wterm-fixture-fail',
      );
      expect(failed.stderr, 'FIXTURE_STDERR');
      expect(failed.exitCode, 7);
      expect(await failed.succeeded(), isFalse);

      final mixed = await client.runCommandResult(
        connectionId: id,
        command: 'wterm-fixture-stderr-then-out',
      );
      expect(mixed.stderr, 'ERR_FIRST');
      expect(mixed.stdout, 'OUT_SECOND');
      expect(mixed.exitCode, 0);

      final delayed = await client.runCommandResult(
        connectionId: id,
        command: 'wterm-fixture-exit-then-delay',
      );
      expect(delayed.stdout, 'DELAYED_CLOSE');
      expect(delayed.exitCode, 0);
      expect(await delayed.succeeded(), isTrue);

      final unknown = await client.runCommandResult(
        connectionId: id,
        command: 'wterm-fixture-unknown',
      );
      expect(unknown.stdout, 'NO_EXIT_STATUS');
      expect(unknown.exitCode, isNull);
      expect(await unknown.succeeded(), isFalse);

      final big = await client.runCommandResult(
        connectionId: id,
        command: 'wterm-fixture-big',
      );
      expect(big.truncated, isTrue);
      expect(
        big.stdout.length + big.stderr.length,
        lessThanOrEqualTo(1024 * 1024),
      );

      final slow = await client.runCommandResult(
        connectionId: id,
        command: 'wterm-fixture-slow',
      );
      expect(slow.timedOut, isTrue);
      expect(await slow.succeeded(), isFalse);

      final legacy = await client.runCommand(
        connectionId: id,
        command: 'wterm-fixture-ok',
      );
      expect(legacy, contains('FIXTURE_STDOUT'));

      await client.disconnect(connectionId: id);
      id = null;
    } finally {
      if (id != null) await client.disconnect(connectionId: id);
      RustLib.dispose();
    }
  }, timeout: const Timeout(Duration(seconds: 60)));
}
