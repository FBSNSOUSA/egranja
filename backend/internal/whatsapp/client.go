package whatsapp

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime/multipart"
	"net"
	"net/http"
	"strings"
	"time"
)

// Config da Cloud API.
type Config struct {
	BaseURL       string // https://graph.facebook.com
	Version       string // v23.0 (fixada)
	PhoneNumberID string
	AccessToken   string // token de System User
	Timeout       time.Duration
}

// Client fala com a Graph API (/{version}/{phone_number_id}/messages|media).
type Client struct {
	cfg Config
	hc  *http.Client
}

// NewClient cria o cliente (timeout padrao de 10 s).
func NewClient(cfg Config, hc *http.Client) *Client {
	if cfg.Timeout <= 0 {
		cfg.Timeout = 10 * time.Second
	}
	if hc == nil {
		hc = &http.Client{Timeout: cfg.Timeout}
	}
	return &Client{cfg: cfg, hc: hc}
}

// SendResult e o retorno de um envio aceito.
type SendResult struct {
	WAMID string // id da mensagem (wamid.*)
	WaID  string // wa_id do contato (pode divergir no 9o digito)
}

// GraphError e o erro da Graph API ({"error":{"code","error_subcode","message",...}}).
type GraphError struct {
	HTTPStatus int
	Code       int
	Subcode    int
	Title      string
	Message    string
	Transporte bool // falha de rede/timeout (sem resposta)
}

func (e *GraphError) Error() string {
	if e.Transporte {
		return "whatsapp: falha de rede: " + e.Message
	}
	return fmt.Sprintf("whatsapp: graph %d (HTTP %d): %s", e.Code, e.HTTPStatus, e.Message)
}

func (c *Client) url(path string) string {
	return strings.TrimRight(c.cfg.BaseURL, "/") + "/" + c.cfg.Version + "/" + c.cfg.PhoneNumberID + "/" + path
}

// SendTemplate envia um template aprovado.
func (c *Client) SendTemplate(ctx context.Context, to, nome, idioma string, componentes []map[string]interface{}) (SendResult, error) {
	tpl := map[string]interface{}{"name": nome, "language": map[string]string{"code": idioma}}
	if len(componentes) > 0 {
		tpl["components"] = componentes
	}
	return c.send(ctx, map[string]interface{}{
		"messaging_product": "whatsapp", "recipient_type": "individual", "to": to, "type": "template", "template": tpl,
	})
}

// SendText envia texto livre (so dentro da janela de 24 h).
func (c *Client) SendText(ctx context.Context, to, texto string) (SendResult, error) {
	return c.send(ctx, map[string]interface{}{
		"messaging_product": "whatsapp", "recipient_type": "individual", "to": to, "type": "text",
		"text": map[string]interface{}{"body": texto, "preview_url": false},
	})
}

func (c *Client) send(ctx context.Context, body interface{}) (SendResult, error) {
	raw, _ := json.Marshal(body)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.url("messages"), bytes.NewReader(raw))
	if err != nil {
		return SendResult{}, err
	}
	req.Header.Set("Content-Type", "application/json")
	var out struct {
		Contacts []struct {
			WaID string `json:"wa_id"`
		} `json:"contacts"`
		Messages []struct {
			ID string `json:"id"`
		} `json:"messages"`
	}
	if err := c.do(req, &out); err != nil {
		return SendResult{}, err
	}
	if len(out.Messages) == 0 {
		return SendResult{}, &GraphError{HTTPStatus: 200, Code: 131000, Message: "resposta sem messages[].id"}
	}
	res := SendResult{WAMID: out.Messages[0].ID}
	if len(out.Contacts) > 0 {
		res.WaID = out.Contacts[0].WaID
	}
	return res, nil
}

// UploadMedia sobe um arquivo (ex.: PDF do fechamento) e devolve o media ID.
func (c *Client) UploadMedia(ctx context.Context, mime, filename string, data []byte) (string, error) {
	var buf bytes.Buffer
	w := multipart.NewWriter(&buf)
	_ = w.WriteField("messaging_product", "whatsapp")
	_ = w.WriteField("type", mime)
	fw, err := w.CreateFormFile("file", filename)
	if err != nil {
		return "", err
	}
	_, _ = fw.Write(data)
	_ = w.Close()
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.url("media"), &buf)
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", w.FormDataContentType())
	var out struct {
		ID string `json:"id"`
	}
	if err := c.do(req, &out); err != nil {
		return "", err
	}
	return out.ID, nil
}

func (c *Client) do(req *http.Request, out interface{}) error {
	req.Header.Set("Authorization", "Bearer "+c.cfg.AccessToken)
	resp, err := c.hc.Do(req)
	if err != nil {
		var ne net.Error
		msg := "erro de rede"
		if errors.As(err, &ne) && ne.Timeout() || errors.Is(err, context.DeadlineExceeded) {
			msg = "tempo esgotado"
		}
		return &GraphError{Transporte: true, Message: msg}
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		raw, _ := io.ReadAll(io.LimitReader(resp.Body, 8<<10))
		var e struct {
			Error struct {
				Code      int    `json:"code"`
				Subcode   int    `json:"error_subcode"`
				Message   string `json:"message"`
				ErrorData struct {
					Details string `json:"details"`
				} `json:"error_data"`
				Title string `json:"error_user_title"`
			} `json:"error"`
		}
		_ = json.Unmarshal(raw, &e)
		ge := &GraphError{HTTPStatus: resp.StatusCode, Code: e.Error.Code, Subcode: e.Error.Subcode, Title: e.Error.Title, Message: e.Error.Message}
		if ge.Message == "" {
			ge.Message = strings.TrimSpace(string(raw))
		}
		if e.Error.ErrorData.Details != "" {
			ge.Message += " (" + e.Error.ErrorData.Details + ")"
		}
		return ge
	}
	return json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(out)
}
