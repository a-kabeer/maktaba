/// Voice Search graceful fallback reasons (`MKB-41` / `F-127`).
enum VoiceSearchFallbackReason {
  micPermissionDenied,
  speechUnavailable,
  noSpeechDetected,
}

/// Quote Studio is enabled strictly in PDF reading mode (`MKB-41` / `ACT-31`).
bool isQuoteStudioEnabled({required String activeMode}) {
  return activeMode.trim().toLowerCase() == 'pdf';
}

/// Fail-closed AMD-02 footer for generated PDF quote cards.
String formatQuoteCardFooter({
  required String bookTitle,
  required int pdfPageNo,
  required bool isPrintVerified,
  required bool hasAllProvenanceChecks,
}) {
  final badge = (isPrintVerified && hasAllProvenanceChecks)
      ? 'موافق للمطبوع'
      : 'ترقيم رقمي';
  return '$bookTitle — ص $pdfPageNo ($badge)';
}

/// Plain, zero-jargon localized fallback message for Voice Search errors.
String voiceSearchFallbackMessage(
  VoiceSearchFallbackReason reason, {
  String locale = 'ur',
}) {
  return switch (locale) {
    'ar' => switch (reason) {
      VoiceSearchFallbackReason.micPermissionDenied =>
        'تم رفض إذن الميكروفون. يمكنك البحث بالكتابة.',
      VoiceSearchFallbackReason.speechUnavailable =>
        'خدمة البحث الصوتي غير متوفرة حالياً.',
      VoiceSearchFallbackReason.noSpeechDetected =>
        'لم يتم التقاط صوت واضح. حاول مرة أخرى.',
    },
    'en' => switch (reason) {
      VoiceSearchFallbackReason.micPermissionDenied =>
        'Microphone permission was denied. You can type your search instead.',
      VoiceSearchFallbackReason.speechUnavailable =>
        'Voice search is currently unavailable on this device.',
      VoiceSearchFallbackReason.noSpeechDetected =>
        'No speech detected. Please try again.',
    },
    _ => switch (reason) {
      VoiceSearchFallbackReason.micPermissionDenied =>
        'مائیکروفون کی اجازت نہیں ملی۔ براہِ کرم لکھ کر تلاش کریں۔',
      VoiceSearchFallbackReason.speechUnavailable =>
        'اس ڈیوائس پر آواز سے تلاش فی الحال دستیاب نہیں ہے۔',
      VoiceSearchFallbackReason.noSpeechDetected =>
        'واضح آواز سنائی نہیں دی۔ دوبارہ کوشش کریں۔',
    },
  };
}
