import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/sync_status.dart';
import 'package:wterm/app/sync_store.dart';

void main() {
  test('sync status keeps conflicts and pending ahead of ready', () {
    const base = SyncProfile(
      configured: true,
      tokenSaved: true,
      initialized: true,
      recoveryConfirmed: true,
    );
    final ready = summarizeSyncStatus(base, 0);
    expect(ready.state, SyncAvailability.ready);
    expect(ready.canAutoSync, isTrue);
    final conflicts = summarizeSyncStatus(base, 2);
    expect(conflicts.state, SyncAvailability.conflicts);
    expect(conflicts.label, contains('2'));
    expect(conflicts.canAutoSync, isFalse);
    final pending = summarizeSyncStatus(
      const SyncProfile(
        configured: true,
        tokenSaved: true,
        initialized: true,
        recoveryConfirmed: true,
        pending: true,
      ),
      0,
    );
    expect(pending.state, SyncAvailability.pending);
    expect(pending.canAutoSync, isFalse);
  });

  test('sync status blocks auto sync until configured and verified', () {
    expect(summarizeSyncStatus(null, 0).state, SyncAvailability.unconfigured);
    expect(
      summarizeSyncStatus(const SyncProfile(configured: true), 0).state,
      SyncAvailability.missingToken,
    );
    expect(
      summarizeSyncStatus(
        const SyncProfile(configured: true, tokenSaved: true),
        0,
      ).state,
      SyncAvailability.needsInitialization,
    );
    expect(
      summarizeSyncStatus(
        const SyncProfile(
          configured: true,
          tokenSaved: true,
          initialized: true,
        ),
        0,
      ).state,
      SyncAvailability.needsRecovery,
    );
  });
}
