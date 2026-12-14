package handler

import (
	"net/http"

	"bisindo-backend/internal/dto"
	"bisindo-backend/internal/service"

	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

type TranslateHandler struct {
	svc service.TranslateService
}

func NewTranslateHandler(svc service.TranslateService) *TranslateHandler {
	return &TranslateHandler{svc: svc}
}

func extractUserID(c *gin.Context) *uuid.UUID {
	if val, exists := c.Get("userID"); exists {
		if uid, ok := val.(uuid.UUID); ok {
			return &uid
		}
	}
	return nil
}

func (h *TranslateHandler) GlossToText(c *gin.Context) {
	var req dto.GlossToTextRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, dto.APIResponse{Success: false, Error: "Payload tidak valid: " + err.Error()})
		return
	}

	res, err := h.svc.GlossToNaturalText(c.Request.Context(), extractUserID(c), req)
	if err != nil {
		c.JSON(http.StatusInternalServerError, dto.APIResponse{Success: false, Error: err.Error()})
		return
	}

	c.JSON(http.StatusOK, dto.APIResponse{Success: true, Data: res})
}

func (h *TranslateHandler) TextToGloss(c *gin.Context) {
	var req dto.TextToGlossRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, dto.APIResponse{Success: false, Error: "Payload tidak valid: " + err.Error()})
		return
	}

	res, err := h.svc.SpokenTextToGloss(c.Request.Context(), extractUserID(c), req)
	if err != nil {
		c.JSON(http.StatusInternalServerError, dto.APIResponse{Success: false, Error: err.Error()})
		return
	}

	c.JSON(http.StatusOK, dto.APIResponse{Success: true, Data: res})
}
