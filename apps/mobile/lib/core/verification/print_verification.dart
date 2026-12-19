import 'package:flutter/material.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';

/// Cryptographic + editorial attestation record required by `AMD-02` (`T-017` / `F-103`).
///
/// Fail-closed 6-condition rule:
/// 1. `catalog.db:books.is_print_verified == 1` (`isPrintVerified`)
/// 2. Independently validated `book_meta.is_print_verified == 1` (`bookMetaPrintVerified`)
/// 3. Valid `edition_label` (`editionLabel`)
/// 4. Valid `publisher_id` (`publisherId`)
/// 5. Valid `source_hash` (`sourceHash`)
/// 6. Verified Ed25519 manifest signature (`manifestSignatureVerified`)
class BookPrintAttestation {
  const BookPrintAttestation({
    required this.isPrintVerified,
    required this.manifestSignatureVerified,
    this.bookMetaPrintVerified = false,
    this.editionLabel,
    this.publisherId,
    this.sourceHash,
  });

  final bool isPrintVerified;
  final bool bookMetaPrintVerified;
  final bool manifestSignatureVerified;
  final String? editionLabel;
  final String? publisherId;
  final String? sourceHash;

  /// Strict fail-closed `AMD-02` guardrail: returns `true` ONLY when all 6
  /// provenance conditions are independently established.
  bool get canDisplayPrintVerifiedBadge {
    return isPrintVerified &&
        bookMetaPrintVerified &&
        manifestSignatureVerified &&
        _hasValue(editionLabel) &&
        _hasValue(publisherId) &&
        _hasValue(sourceHash);
  }

  static bool _hasValue(String? s) => s != null && s.trim().isNotEmpty;
}

/// Renders `موافق للمطبوع` ONLY when `attestation.canDisplayPrintVerifiedBadge` is true.
/// Otherwise renders a neutral digital-pagination badge (never misleads scholars).
class PrintVerificationBadge extends StatelessWidget {
  const PrintVerificationBadge({
    super.key,
    required this.attestation,
    required this.themeMode,
    required this.localeCode,
  });

  final BookPrintAttestation attestation;
  final ReaderThemeMode themeMode;
  final String localeCode;

  @override
  Widget build(BuildContext context) {
    final palette = AppThemeEngine.paletteFor(themeMode);
    final verified = attestation.canDisplayPrintVerifiedBadge;

    final label = verified
        ? switch (localeCode) {
            'en' => 'Print-Verified (موافق للمطبوع)',
            'ur' => 'موافق للمطبوع',
            _ => 'موافق للمطبوع',
          }
        : switch (localeCode) {
            'en' => 'Digital Pagination',
            'ur' => 'ترقيم رقمي',
            _ => 'ترقيم رقمي',
          };

    final bgColor = verified
        ? palette.accent.withValues(alpha: 0.14)
        : palette.footnoteBg;
    final fgColor = verified ? palette.accent : palette.textSecondary;

    final textStyle = switch (localeCode) {
      'en' => AppThemeEngine.englishStyle(
          themeMode,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fgColor,
        ),
      'ur' => AppThemeEngine.urduProseStyle(
          themeMode,
          fontSize: 13,
          height: 1.5,
        ).copyWith(color: fgColor),
      _ => AppThemeEngine.arabicUiStyle(
          themeMode,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fgColor,
        ),
    };

    return Container(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: fgColor.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      constraints: const BoxConstraints(
        minHeight: AppThemeTokens.minTouchTargetPx * 0.65,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            verified ? Icons.verified_outlined : Icons.description_outlined,
            size: 14,
            color: fgColor,
          ),
          const SizedBox(width: 6),
          Text(bidiIsolate(label), style: textStyle),
        ],
      ),
    );
  }
}
