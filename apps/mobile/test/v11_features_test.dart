import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/features/reader/quote_studio_and_voice.dart';
import 'package:maktabatul_kabeer/features/shelf/bulk_restore_state.dart';

void main() {
  test('MKB-39 classifies all 4 Smart Bulk Restore states deterministically', () {
    final now = DateTime.utc(2026, 12, 29, 12);

    expect(
      classifyCloudShelfRestoreState(
        isInstalledLocally: false,
        installIntegrityConfirmed: false,
        manifestFreshnessKnown: false,
        lastVerifiedAtUtc: null,
        nowUtc: now,
      ),
      CloudShelfRestoreState.previouslyDownloaded,
    );

    expect(
      classifyCloudShelfRestoreState(
        isInstalledLocally: true,
        installIntegrityConfirmed: true,
        manifestFreshnessKnown: true,
        lastVerifiedAtUtc: now.subtract(const Duration(days: 2)),
        nowUtc: now,
      ),
      CloudShelfRestoreState.installedRecent,
    );

    expect(
      classifyCloudShelfRestoreState(
        isInstalledLocally: true,
        installIntegrityConfirmed: false,
        manifestFreshnessKnown: true,
        lastVerifiedAtUtc: now.subtract(const Duration(days: 1)),
        nowUtc: now,
      ),
      CloudShelfRestoreState.installedUnconfirmed,
    );

    expect(
      classifyCloudShelfRestoreState(
        isInstalledLocally: true,
        installIntegrityConfirmed: true,
        manifestFreshnessKnown: true,
        lastVerifiedAtUtc: now.subtract(const Duration(days: 30)),
        nowUtc: now,
      ),
      CloudShelfRestoreState.staleUnknown,
    );
  });

  test('MKB-41 gates Quote Studio to PDF mode and enforces fail-closed AMD-02 footer', () {
    expect(isQuoteStudioEnabled(activeMode: 'pdf'), isTrue);
    expect(isQuoteStudioEnabled(activeMode: 'unicode'), isFalse);

    expect(
      formatQuoteCardFooter(
        bookTitle: 'اردو کتاب',
        pdfPageNo: 5,
        isPrintVerified: true,
        hasAllProvenanceChecks: false,
      ),
      contains('ترقيم رقمي'),
    );
    expect(
      formatQuoteCardFooter(
        bookTitle: 'اردو کتاب',
        pdfPageNo: 5,
        isPrintVerified: true,
        hasAllProvenanceChecks: true,
      ),
      contains('موافق للمطبوع'),
    );

    expect(
      voiceSearchFallbackMessage(VoiceSearchFallbackReason.micPermissionDenied),
      contains('مائیکروفون'),
    );
  });
}
