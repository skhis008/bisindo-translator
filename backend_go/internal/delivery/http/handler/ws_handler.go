package handler

import (
	"log/slog"
	"net/http"
	"net/url"
	"strings"

	"bisindo-backend/internal/dto"
	"bisindo-backend/internal/service"

	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"github.com/gorilla/websocket"
)

type WSMessage struct {
	Type       string   `json:"type"`
	Glosses    []string `json:"glosses,omitempty"`
	Expression string   `json:"expression,omitempty"`
	SpokenText string   `json:"spoken_text,omitempty"`
}

type WSHandler struct {
	svc            service.TranslateService
	allowedOrigins map[string]bool
	allowAllDev    bool
}

func NewWSHandler(svc service.TranslateService, allowedOrigins []string, env string) *WSHandler {
	m := make(map[string]bool, len(allowedOrigins))
	allowAllDev := env != "production"
	for _, o := range allowedOrigins {
		o = strings.TrimSpace(o)
		if o == "*" {
			allowAllDev = true
			continue
		}
		if o != "" {
			m[o] = true
		}
	}
	return &WSHandler{
		svc:            svc,
		allowedOrigins: m,
		allowAllDev:    allowAllDev,
	}
}

func (h *WSHandler) upgrader() websocket.Upgrader {
	return websocket.Upgrader{
		ReadBufferSize:  1024,
		WriteBufferSize: 1024,
		CheckOrigin: func(r *http.Request) bool {
			origin := r.Header.Get("Origin")
			if origin == "" {
				// native mobile clients often have no Origin
				return true
			}
			if h.allowedOrigins[origin] {
				return true
			}
			if !h.allowAllDev {
				return false
			}
			u, err := url.Parse(origin)
			if err != nil {
				return false
			}
			host := u.Hostname()
			return host == "localhost" || host == "127.0.0.1"
		},
	}
}

func (h *WSHandler) StreamTranslate(c *gin.Context) {
	up := h.upgrader()
	conn, err := up.Upgrade(c.Writer, c.Request, nil)
	if err != nil {
		slog.Error("Gagal upgrade WebSocket", "error", err)
		return
	}
	defer conn.Close()

	conn.SetReadLimit(16 << 10)

	var userID *uuid.UUID
	if uidVal, exists := c.Get("userID"); exists {
		if uid, ok := uidVal.(uuid.UUID); ok {
			userID = &uid
		}
	}

	for {
		var msg WSMessage
		if err := conn.ReadJSON(&msg); err != nil {
			if websocket.IsUnexpectedCloseError(err, websocket.CloseGoingAway, websocket.CloseAbnormalClosure) {
				slog.Warn("Koneksi WebSocket terputus", "error", err)
			}
			break
		}

		switch msg.Type {
		case "ping":
			_ = conn.WriteJSON(gin.H{"type": "pong"})

		case "gloss_to_text":
			if len(msg.Glosses) == 0 || len(msg.Glosses) > 30 {
				_ = conn.WriteJSON(gin.H{"type": "error", "error": "glosses wajib diisi (max 30)"})
				continue
			}
			res, err := h.svc.GlossToNaturalText(c.Request.Context(), userID, dto.GlossToTextRequest{
				Glosses:    sanitizeGlosses(msg.Glosses),
				Expression: msg.Expression,
			})
			if err != nil {
				_ = conn.WriteJSON(gin.H{"type": "error", "error": err.Error()})
				continue
			}
			_ = conn.WriteJSON(gin.H{"type": "gloss_to_text_result", "data": res})

		case "text_to_gloss":
			text := strings.TrimSpace(msg.SpokenText)
			if len(text) < 2 || len(text) > 500 {
				_ = conn.WriteJSON(gin.H{"type": "error", "error": "spoken_text harus 2-500 karakter"})
				continue
			}
			res, err := h.svc.SpokenTextToGloss(c.Request.Context(), userID, dto.TextToGlossRequest{
				SpokenText: text,
			})
			if err != nil {
				_ = conn.WriteJSON(gin.H{"type": "error", "error": err.Error()})
				continue
			}
			_ = conn.WriteJSON(gin.H{"type": "text_to_gloss_result", "data": res})

		default:
			_ = conn.WriteJSON(gin.H{"type": "error", "error": "Tipe pesan tidak dikenali"})
		}
	}
}

func sanitizeGlosses(in []string) []string {
	out := make([]string, 0, len(in))
	for _, g := range in {
		g = strings.TrimSpace(g)
		if g == "" {
			continue
		}
		// keep tokens compact; avoid huge payloads
		if len(g) > 40 {
			g = g[:40]
		}
		out = append(out, strings.ToUpper(g))
	}
	return out
}
