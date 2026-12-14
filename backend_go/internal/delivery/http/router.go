package http

import (
	"net/http"

	"bisindo-backend/internal/delivery/http/handler"
	"bisindo-backend/internal/delivery/http/middleware"

	"github.com/gin-gonic/gin"
)

func NewRouter(
	authHandler *handler.AuthHandler,
	translateHandler *handler.TranslateHandler,
	wsHandler *handler.WSHandler,
	rateLimiter gin.HandlerFunc,
	jwtSecret string,
	env string,
) *gin.Engine {
	if env == "production" {
		gin.SetMode(gin.ReleaseMode)
	}

	r := gin.New()
	r.Use(gin.Logger(), gin.Recovery(), middleware.SecurityHeaders(), rateLimiter)

	r.GET("/health", func(c *gin.Context) {
		c.JSON(http.StatusOK, gin.H{"status": "healthy", "service": "bisindo-translator-api"})
	})

	v1 := r.Group("/api/v1")
	{
		auth := v1.Group("/auth")
		{
			auth.POST("/register", authHandler.Register)
			auth.POST("/login", authHandler.Login)
		}

		translate := v1.Group("/translate", middleware.JWTAuth(jwtSecret, true))
		{
			translate.POST("/gloss-to-text", translateHandler.GlossToText)
			translate.POST("/text-to-gloss", translateHandler.TextToGloss)
		}

		v1.GET("/ws/translate", middleware.JWTAuth(jwtSecret, true), wsHandler.StreamTranslate)
	}

	return r
}
