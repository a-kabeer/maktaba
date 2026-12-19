import 'package:flutter/material.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';

/// Cryptographic + editorial attestation record required by `AMD-02` (`T-017`).
class BookPrintAttestation {
  const BookPrintAttestation({
    required this.isPrintVerified,
    required this.manifestSignatureVerified,
    this.editionLabel,
    this.publisherId,
    this.sourceHash,
  });

  final bool isPrintVerified;
  final bool manifestSignatureVerified;
  final String? editionLabel;
  final String? publisherId;
  final String? sourceHash;

  /// Strict `AMD-02` guardrail: returns `true` ONLY when DB flag, Ed25519 manifest
  /// verification, and editorial provenance (`editionLabel`, `publisherId`, `sourceHash`)
  /// are all present and non-empty.
  bool get canDisplayPrintVerifiedBadge {
    return isPrintVerified &&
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
            'ur' => 'رقمی صفحہ بندی',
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
