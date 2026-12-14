package handler

import (
	"log/slog"
	"net/http"

	"bisindo-backend/internal/dto"
	"bisindo-backend/internal/service"

	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"github.com/gorilla/websocket"
)

var upgrader = websocket.Upgrader{
	ReadBufferSize:  1024,
	WriteBufferSize: 1024,
	CheckOrigin: func(r *http.Request) bool {
		return true 
	},
}

type WSMessage struct {
	Type       string   `json:"type"`
	Glosses    []string `json:"glosses,omitempty"`
	Expression string   `json:"expression,omitempty"`
	SpokenText string   `json:"spoken_text,omitempty"`
}

type WSHandler struct {
	svc service.TranslateService
}

func NewWSHandler(svc service.TranslateService) *WSHandler {
	return &WSHandler{svc: svc}
}

func (h *WSHandler) StreamTranslate(c *gin.Context) {
	conn, err := upgrader.Upgrade(c.Writer, c.Request, nil)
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
			res, err := h.svc.GlossToNaturalText(c.Request.Context(), userID, dto.GlossToTextRequest{
				Glosses:    msg.Glosses,
				Expression: msg.Expression,
			})
			if err != nil {
				_ = conn.WriteJSON(gin.H{"type": "error", "error": err.Error()})
				continue
			}
			_ = conn.WriteJSON(gin.H{"type": "gloss_to_text_result", "data": res})

		case "text_to_gloss":
			res, err := h.svc.SpokenTextToGloss(c.Request.Context(), userID, dto.TextToGlossRequest{
				SpokenText: msg.SpokenText,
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
