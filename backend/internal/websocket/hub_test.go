package websocket

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/gorilla/websocket"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func newTestServer(t *testing.T, h *Hub, room, user string) *httptest.Server {
	up := websocket.Upgrader{}
	return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		c, err := up.Upgrade(w, r, nil)
		require.NoError(t, err)
		cl := NewClient(h, c, user, room, nil, logging.Discard())
		h.Register(cl)
		go cl.WritePump()
		go cl.ReadPump()
	}))
}

// IOT-004: rajada de mensagens chega como frames separados, cada um um JSON.
func TestHub_UmJSONPorFrame(t *testing.T) {
	h := NewHub(logging.Discard())
	go h.Run()
	defer h.Stop()
	srv := newTestServer(t, h, LoteRoom("l1"), "u1")
	defer srv.Close()

	conn, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(srv.URL, "http"), nil)
	require.NoError(t, err)
	defer conn.Close()
	require.Eventually(t, func() bool { return h.ClientCount(LoteRoom("l1")) == 1 }, time.Second, 10*time.Millisecond)
	assert.Equal(t, 1, h.UserConnCount("u1"))

	for i := 0; i < 50; i++ {
		h.BroadcastToLote("l1", "message", map[string]int{"n": i}, "")
	}
	h.EnviarParaUsuario("u1", "notificacao", map[string]string{"x": "y"}) // outra sala: nao chega aqui
	_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
	for i := 0; i < 50; i++ {
		_, raw, err := conn.ReadMessage()
		require.NoError(t, err)
		var m struct {
			Type string `json:"type"`
			Data struct {
				N int `json:"n"`
			} `json:"data"`
		}
		require.NoError(t, json.Unmarshal(raw, &m), "frame invalido: %q", raw)
		assert.Equal(t, "message", m.Type)
		assert.Equal(t, i, m.Data.N)
	}
}

// IOT-015: Stop fecha os clientes com close frame (sem goroutines presas).
func TestHub_StopFechaClientes(t *testing.T) {
	h := NewHub(logging.Discard())
	go h.Run()
	srv := newTestServer(t, h, UsuarioRoom("u1"), "u1")
	defer srv.Close()
	conn, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(srv.URL, "http"), nil)
	require.NoError(t, err)
	defer conn.Close()
	require.Eventually(t, func() bool { return h.TotalClients() == 1 }, time.Second, 10*time.Millisecond)
	h.Stop()
	_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
	_, _, err = conn.ReadMessage()
	var ce *websocket.CloseError
	require.ErrorAs(t, err, &ce)
	assert.Equal(t, websocket.CloseGoingAway, ce.Code)
}
