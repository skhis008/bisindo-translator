package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"bisindo-backend/internal/config"
	httpDelivery "bisindo-backend/internal/delivery/http"
	"bisindo-backend/internal/delivery/http/handler"
	"bisindo-backend/internal/delivery/http/middleware"
	"bisindo-backend/internal/infrastructure/cache"
	"bisindo-backend/internal/infrastructure/database"
	"bisindo-backend/internal/infrastructure/gemini"
	"bisindo-backend/internal/repository"
	"bisindo-backend/internal/service"
)

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	slog.SetDefault(logger)

	cfg, err := config.Load()
	if err != nil {
		slog.Error("Gagal memuat konfigurasi", "error", err)
		os.Exit(1)
	}

	ctx := context.Background()
	pgPool, err := database.NewPostgresPool(ctx, cfg.PostgresDSN)
	if err != nil {
		slog.Error("Gagal koneksi PostgreSQL", "error", err)
		os.Exit(1)
	}
	defer pgPool.Close()

	redisClient, err := cache.NewRedisClient(ctx, cfg.RedisAddr, cfg.RedisPass, 0, cfg.RedisTLS)
	if err != nil {
		slog.Error("Gagal koneksi Redis", "error", err)
		os.Exit(1)
	}
	defer redisClient.Client.Close()

	geminiClient, err := gemini.NewClient(ctx, cfg.GeminiKey, cfg.GeminiModel)
	if err != nil {
		slog.Error("Gagal koneksi Gemini SDK", "error", err)
		os.Exit(1)
	}

	repo := repository.NewPostgresRepository(pgPool)
	translateSvc := service.NewTranslateService(geminiClient, redisClient, repo)

	rateLimiter, err := middleware.RateLimiter(redisClient.Client, cfg.RateLimitPerMin)
	if err != nil {
		slog.Error("Gagal inisialisasi rate limiter", "error", err)
		os.Exit(1)
	}

	authHandler := handler.NewAuthHandler(repo, cfg.JWTSecret)
	translateHandler := handler.NewTranslateHandler(translateSvc)
	wsHandler := handler.NewWSHandler(translateSvc, cfg.AllowedOrigins, cfg.Environment)

	router := httpDelivery.NewRouter(
		authHandler,
		translateHandler,
		wsHandler,
		rateLimiter,
		cfg,
	)

	srv := &http.Server{
		Addr:              ":" + cfg.Port,
		Handler:           router,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      45 * time.Second,
		IdleTimeout:       90 * time.Second,
		MaxHeaderBytes:    1 << 20,
	}

	go func() {
		slog.Info("Server BISINDO berjalan", "port", cfg.Port, "env", cfg.Environment)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			slog.Error("Server berhenti tidak normal", "error", err)
			os.Exit(1)
		}
	}()

	quit := make(chan os.Signal, 1)
	signal.Notify(quit, syscall.SIGINT, syscall.SIGTERM)
	<-quit

	slog.Info("Mematikan server secara bertahap...")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	if err := srv.Shutdown(shutdownCtx); err != nil {
		slog.Error("Graceful shutdown gagal", "error", err)
	}
	slog.Info("Server berhenti dengan aman.")
}
