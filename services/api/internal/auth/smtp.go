package auth

import (
	"crypto/tls"
	"errors"
	"fmt"
	"net"
	"net/mail"
	"net/smtp"
	"strconv"
	"strings"
	"time"
)

// SMTPConfig configures transactional SMTP OTP delivery (e.g., Gmail smtp.gmail.com:587 STARTTLS).
type SMTPConfig struct {
	Host    string
	Port    int
	User    string
	Pass    string
	From    string
	Timeout time.Duration
}

// SMTPSender delivers 6-digit OTP verification emails over STARTTLS (port 587)
// or implicit TLS (port 465). It never logs or exposes OTP codes or SMTP credentials.
type SMTPSender struct {
	cfg      SMTPConfig
	fromAddr string
}

// NewSMTPSender validates SMTPConfig and returns a ready sender.
func NewSMTPSender(cfg SMTPConfig) (*SMTPSender, error) {
	cfg.Host = strings.TrimSpace(cfg.Host)
	cfg.User = strings.TrimSpace(cfg.User)
	cfg.From = strings.TrimSpace(cfg.From)
	if cfg.Host == "" || cfg.Port < 1 || cfg.Port > 65535 || cfg.User == "" || cfg.Pass == "" || cfg.From == "" {
		return nil, errors.New("incomplete SMTP configuration")
	}
	parsed, err := mail.ParseAddress(cfg.From)
	if err != nil {
		return nil, fmt.Errorf("invalid EMAIL_FROM: %w", err)
	}
	if cfg.Timeout <= 0 {
		cfg.Timeout = 10 * time.Second
	}
	return &SMTPSender{
		cfg:      cfg,
		fromAddr: parsed.Address,
	}, nil
}

// SendOTP sends a localized 6-digit OTP email (10-minute validity).
func (s *SMTPSender) SendOTP(toEmail, code, locale string) error {
	toAddr, err := mail.ParseAddress(strings.TrimSpace(toEmail))
	if err != nil || strings.ContainsAny(toAddr.Address, "\r\n") {
		return errors.New("invalid recipient email")
	}
	if len(code) != 6 || strings.Trim(code, "0123456789") != "" {
		return errors.New("invalid OTP code format")
	}

	subject, body := formatOTPMessage(code, locale)
	msg := buildRFC5322Message(s.cfg.From, toAddr.Address, subject, body)
	addr := net.JoinHostPort(s.cfg.Host, strconv.Itoa(s.cfg.Port))
	tlsCfg := &tls.Config{
		ServerName: s.cfg.Host,
		MinVersion: tls.VersionTLS12,
	}

	dialer := &net.Dialer{Timeout: s.cfg.Timeout}
	var client *smtp.Client
	if s.cfg.Port == 465 {
		conn, err := tls.DialWithDialer(dialer, "tcp", addr, tlsCfg)
		if err != nil {
			return fmt.Errorf("smtp tls dial failed: %w", err)
		}
		_ = conn.SetDeadline(time.Now().Add(s.cfg.Timeout))
		client, err = smtp.NewClient(conn, s.cfg.Host)
		if err != nil {
			_ = conn.Close()
			return fmt.Errorf("smtp client init failed: %w", err)
		}
	} else {
		conn, err := dialer.Dial("tcp", addr)
		if err != nil {
			return fmt.Errorf("smtp dial failed: %w", err)
		}
		_ = conn.SetDeadline(time.Now().Add(s.cfg.Timeout))
		client, err = smtp.NewClient(conn, s.cfg.Host)
		if err != nil {
			_ = conn.Close()
			return fmt.Errorf("smtp client init failed: %w", err)
		}
		if ok, _ := client.Extension("STARTTLS"); !ok {
			_ = client.Close()
			return errors.New("smtp server does not advertise STARTTLS")
		}
		if err := client.StartTLS(tlsCfg); err != nil {
			_ = client.Close()
			return fmt.Errorf("smtp starttls failed: %w", err)
		}
	}
	defer func() { _ = client.Close() }()

	if err := client.Auth(smtp.PlainAuth("", s.cfg.User, s.cfg.Pass, s.cfg.Host)); err != nil {
		return fmt.Errorf("smtp auth failed: %w", err)
	}
	if err := client.Mail(s.fromAddr); err != nil {
		return fmt.Errorf("smtp MAIL FROM failed: %w", err)
	}
	if err := client.Rcpt(toAddr.Address); err != nil {
		return fmt.Errorf("smtp RCPT TO failed: %w", err)
	}
	wc, err := client.Data()
	if err != nil {
		return fmt.Errorf("smtp DATA failed: %w", err)
	}
	if _, err := wc.Write(msg); err != nil {
		_ = wc.Close()
		return fmt.Errorf("smtp write failed: %w", err)
	}
	if err := wc.Close(); err != nil {
		return fmt.Errorf("smtp data close failed: %w", err)
	}
	_ = client.Quit()
	return nil
}

func formatOTPMessage(code, locale string) (subject, body string) {
	switch locale {
	case "ar":
		return "رمز التحقق — مكتبة الكبير",
			fmt.Sprintf("رمز التحقق الخاص بك في مكتبة الكبير هو: %s\n\nهذا الرمز صالح لمدة 10 دقائق فقط. لا تشاركه مع أي شخص.\nإذا لم تطلب هذا الرمز، فيمكنك تجاهل هذه الرسالة.", code)
	case "en":
		return "Verification Code — Maktabatul Kabeer",
			fmt.Sprintf("Your Maktabatul Kabeer verification code is: %s\n\nThis code expires in 10 minutes. Do not share it with anyone.\nIf you did not request this code, you can safely ignore this email.", code)
	default:
		// Default Urdu (ur) first priority.
		return "تصدیقی کوڈ — مکتبۃ الکبیر",
			fmt.Sprintf("مکتبۃ الکبیر میں لاگ ان کے لیے آپ کا تصدیقی کوڈ یہ ہے: %s\n\nیہ کوڈ صرف 10 منٹ کے لیے کارآمد ہے۔ اسے کسی کے ساتھ شیئر نہ کریں۔\nاگر آپ نے یہ درخواست نہیں کی تو اس ای میل کو نظرانداز کر دیں۔", code)
	}
}

func buildRFC5322Message(from, to, subject, body string) []byte {
	clean := func(v string) string {
		v = strings.ReplaceAll(v, "\r", "")
		return strings.ReplaceAll(v, "\n", "")
	}
	var b strings.Builder
	b.WriteString("From: " + clean(from) + "\r\n")
	b.WriteString("To: " + clean(to) + "\r\n")
	b.WriteString("Subject: " + clean(subject) + "\r\n")
	b.WriteString("MIME-Version: 1.0\r\n")
	b.WriteString("Content-Type: text/plain; charset=UTF-8\r\n")
	b.WriteString("Content-Transfer-Encoding: 8bit\r\n")
	b.WriteString("\r\n")
	b.WriteString(strings.ReplaceAll(body, "\n", "\r\n"))
	b.WriteString("\r\n")
	return []byte(b.String())
}
