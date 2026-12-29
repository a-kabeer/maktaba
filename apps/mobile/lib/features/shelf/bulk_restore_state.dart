/// Canonical 4-state Smart Bulk Restore classification (`MKB-39` / `F-122`).
enum CloudShelfRestoreState {
  installedRecent,
  installedUnconfirmed,
  staleUnknown,
  previouslyDownloaded,
}

/// Classifies a synced Cloud Shelf book against local install and freshness metadata.
CloudShelfRestoreState classifyCloudShelfRestoreState({
  required bool isInstalledLocally,
  required bool installIntegrityConfirmed,
  required bool manifestFreshnessKnown,
  required DateTime? lastVerifiedAtUtc,
  DateTime? nowUtc,
  Duration recentThreshold = const Duration(days: 7),
}) {
  if (!isInstalledLocally) {
    return CloudShelfRestoreState.previouslyDownloaded;
  }
  if (!manifestFreshnessKnown || lastVerifiedAtUtc == null) {
    return CloudShelfRestoreState.staleUnknown;
  }
  if (!installIntegrityConfirmed) {
    return CloudShelfRestoreState.installedUnconfirmed;
  }
  final effectiveNow = (nowUtc ?? DateTime.now()).toUtc();
  final age = effectiveNow.difference(lastVerifiedAtUtc.toUtc());
  if (age <= recentThreshold) {
    return CloudShelfRestoreState.installedRecent;
  }
  return CloudShelfRestoreState.staleUnknown;
}
