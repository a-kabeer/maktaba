package auth

import (
	"strings"
	"testing"
)

func TestNewSMTPSenderValidation(t *testing.T) {
	if _, err := NewSMTPSender(SMTPConfig{Host: "smtp.gmail.com", Port: 587}); err == nil {
		t.Fatal("expected error for incomplete SMTP config")
	}
	if _, err := NewSMTPSender(SMTPConfig{
		Host: "smtp.gmail.com",
		Port: 587,
		User: "user@gmail.com",
		Pass: "app-password",
		From: "not-an-email",
	}); err == nil {
		t.Fatal("expected error for invalid EMAIL_FROM")
	}

	sender, err := NewSMTPSender(SMTPConfig{
		Host: "smtp.gmail.com",
		Port: 587,
		User: "user@gmail.com",
		Pass: "app-password",
		From: "Maktabatul Kabeer <user@gmail.com>",
	})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if sender.fromAddr != "user@gmail.com" {
		t.Fatalf("fromAddr = %q, want user@gmail.com", sender.fromAddr)
	}
}

func TestFormatOTPMessageLocales(t *testing.T) {
	subjUr, bodyUr := formatOTPMessage("123456", "ur")
	if !strings.Contains(subjUr, "مکتبۃ الکبیر") || !strings.Contains(bodyUr, "123456") {
		t.Fatalf("unexpected Urdu OTP message: %q / %q", subjUr, bodyUr)
	}
	subjAr, bodyAr := formatOTPMessage("654321", "ar")
	if !strings.Contains(subjAr, "مكتبة الكبير") || !strings.Contains(bodyAr, "654321") {
		t.Fatalf("unexpected Arabic OTP message: %q / %q", subjAr, bodyAr)
	}
	subjEn, bodyEn := formatOTPMessage("999999", "en")
	if !strings.Contains(subjEn, "Maktabatul Kabeer") || !strings.Contains(bodyEn, "999999") {
		t.Fatalf("unexpected English OTP message: %q / %q", subjEn, bodyEn)
	}
}

func TestBuildRFC5322MessageStripsHeaderInjection(t *testing.T) {
	raw := string(buildRFC5322Message(
		"Maktabatul Kabeer <a@gmail.com>",
		"victim@example.com\r\nBcc: evil@example.com",
		"Test\r\nInjected: yes",
		"Code: 123456",
	))
	if strings.Contains(raw, "\r\nBcc:") || strings.Contains(raw, "\r\nInjected:") {
		t.Fatalf("header injection was not stripped: %q", raw)
	}
}
