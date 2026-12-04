package notificacao

import (
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"mime"
	"net"
	"net/smtp"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
)

// Mailer envia e-mail em texto simples.
type Mailer interface {
	EnviarEmail(ctx context.Context, para, assunto, corpo string) error
}

// SMTPConfig configura o envio por SMTP generico (Mailpit no dev).
type SMTPConfig struct {
	Host string
	Port int
	User string
	Pass string
	From string
}

// SMTPMailer implementa Mailer com net/smtp. Usa STARTTLS quando o servidor
// oferece; autentica (PLAIN) so se User estiver definido.
type SMTPMailer struct {
	cfg SMTPConfig
}

// NewSMTPMailer devolve nil se SMTP_HOST nao estiver configurado.
func NewSMTPMailer(cfg SMTPConfig) *SMTPMailer {
	if cfg.Host == "" {
		return nil
	}
	if cfg.Port == 0 {
		cfg.Port = 587
	}
	return &SMTPMailer{cfg: cfg}
}

// EnviarEmail monta e envia a mensagem (UTF-8, assunto codificado).
func (m *SMTPMailer) EnviarEmail(ctx context.Context, para, assunto, corpo string) error {
	if strings.ContainsAny(para, "\r\n") || para == "" {
		return errors.New("destinatario invalido")
	}
	addr := net.JoinHostPort(m.cfg.Host, strconv.Itoa(m.cfg.Port))
	d := net.Dialer{Timeout: 10 * time.Second}
	conn, err := d.DialContext(ctx, "tcp", addr)
	if err != nil {
		return err
	}
	if dl, ok := ctx.Deadline(); ok {
		_ = conn.SetDeadline(dl)
	} else {
		_ = conn.SetDeadline(time.Now().Add(30 * time.Second))
	}
	c, err := smtp.NewClient(conn, m.cfg.Host)
	if err != nil {
		_ = conn.Close()
		return err
	}
	defer c.Close()
	if ok, _ := c.Extension("STARTTLS"); ok {
		if err := c.StartTLS(&tls.Config{ServerName: m.cfg.Host, MinVersion: tls.VersionTLS12}); err != nil {
			return fmt.Errorf("smtp starttls: %w", err)
		}
	}
	if m.cfg.User != "" {
		if err := c.Auth(smtp.PlainAuth("", m.cfg.User, m.cfg.Pass, m.cfg.Host)); err != nil {
			return fmt.Errorf("smtp auth: %w", err)
		}
	}
	if err := c.Mail(m.cfg.From); err != nil {
		return err
	}
	if err := c.Rcpt(para); err != nil {
		return err
	}
	w, err := c.Data()
	if err != nil {
		return err
	}
	if _, err := w.Write(montarEmail(m.cfg.From, para, assunto, corpo)); err != nil {
		return err
	}
	if err := w.Close(); err != nil {
		return err
	}
	return c.Quit()
}

// TextoRedefinicaoSenha monta o e-mail de redefinicao de senha.
func TextoRedefinicaoSenha(appURL, token string) (assunto, corpo string) {
	assunto = "[eGranja] Redefinicao de senha"
	var b strings.Builder
	b.WriteString("Recebemos um pedido para redefinir a senha da sua conta no eGranja.\n\n")
	if appURL != "" {
		b.WriteString("Abra o link abaixo (valido por 1 hora):\n")
		// O app web usa a URL com hash (#/rota): o token fica no fragmento e
		// nao vai aos logs do servidor (rota publica /redefinir-senha do app).
		b.WriteString(strings.TrimRight(appURL, "/") + "/#/redefinir-senha?token=" + url.QueryEscape(token) + "\n\n")
	}
	b.WriteString("Ou informe este codigo no app: " + token + "\n\n")
	b.WriteString("Se voce nao pediu a redefinicao, ignore este e-mail: sua senha continua a mesma.\n")
	return assunto, b.String()
}

func montarEmail(from, para, assunto, corpo string) []byte {
	dominio := "egranja.local"
	if i := strings.LastIndex(from, "@"); i >= 0 {
		dominio = strings.Trim(from[i+1:], "> ")
	}
	var b strings.Builder
	b.WriteString("From: eGranja <" + from + ">\r\n")
	b.WriteString("To: <" + para + ">\r\n")
	b.WriteString("Subject: " + mime.QEncoding.Encode("utf-8", assunto) + "\r\n")
	b.WriteString("Date: " + time.Now().Format(time.RFC1123Z) + "\r\n")
	b.WriteString("Message-ID: <" + uuid.NewString() + "@" + dominio + ">\r\n")
	b.WriteString("MIME-Version: 1.0\r\n")
	b.WriteString("Content-Type: text/plain; charset=UTF-8\r\n")
	b.WriteString("Content-Transfer-Encoding: 8bit\r\n\r\n")
	b.WriteString(strings.ReplaceAll(strings.ReplaceAll(corpo, "\r\n", "\n"), "\n", "\r\n"))
	b.WriteString("\r\n")
	return []byte(b.String())
}
