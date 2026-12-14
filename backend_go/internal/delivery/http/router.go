package http

import (
	"net/http"

	"bisindo-backend/internal/config"
	"bisindo-backend/internal/delivery/http/handler"
	"bisindo-backend/internal/delivery/http/middleware"

	"github.com/gin-gonic/gin"
)

func NewRouter(
	authHandler *handler.AuthHandler,
	translateHandler *handler.TranslateHandler,
	wsHandler *handler.WSHandler,
	rateLimiter gin.HandlerFunc,
	cfg *config.Config,
) *gin.Engine {
	if cfg.Environment == "production" {
		gin.SetMode(gin.ReleaseMode)
	}

	r := gin.New()
	r.Use(gin.Logger(), gin.Recovery(), middleware.SecurityHeaders(cfg.AllowedOrigins, cfg.Environment), rateLimiter)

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

		translate := v1.Group("/translate")
		translate.Use(middleware.JWTAuth(cfg.JWTSecret, true))
		{
			translate.POST("/gloss-to-text", translateHandler.GlossToText)
			translate.POST("/text-to-gloss", translateHandler.TextToGloss)
		}

		// WS is optional-auth (token can be passed via query ?token= for clients that can't set headers)
		v1.GET("/ws/translate", middleware.JWTAuthOptionalQuery(cfg.JWTSecret), wsHandler.StreamTranslate)
	}

	return r
}
