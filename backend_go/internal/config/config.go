package config

import (
	"fmt"
	"os"

	"github.com/joho/godotenv"
)

type Config struct {
	Port        string
	Environment string
	GeminiKey   string
	GeminiModel string
	PostgresDSN string
	RedisAddr   string
	RedisPass   string
	RedisTLS    bool
	JWTSecret   string
}

func Load() (*Config, error) {
	_ = godotenv.Load()

	apiKey := os.Getenv("GEMINI_API_KEY")
	if apiKey == "" {
		return nil, fmt.Errorf("GEMINI_API_KEY wajib diisi")
	}

	jwtSecret := os.Getenv("JWT_SECRET")
	if len(jwtSecret) < 16 {
		return nil, fmt.Errorf("JWT_SECRET wajib diisi minimal 16 karakter")
	}

	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		dsn = fmt.Sprintf(
			"postgres://%s:%s@%s:%s/%s?sslmode=%s",
			getEnv("DB_USER", "bisindo"),
			getEnv("DB_PASSWORD", "bisindo_secret"),
			getEnv("DB_HOST", "localhost"),
			getEnv("DB_PORT", "5432"),
			getEnv("DB_NAME", "bisindo_db"),
			getEnv("DB_SSLMODE", "disable"),
		)
	}

	redisAddr := fmt.Sprintf("%s:%s", getEnv("REDIS_HOST", "localhost"), getEnv("REDIS_PORT", "6379"))

	return &Config{
		Port:        getEnv("PORT", "8080"),
		Environment: getEnv("APP_ENV", "development"),
		GeminiKey:   apiKey,
		GeminiModel: getEnv("GEMINI_MODEL", "gemini-3.5-flash-lite"),
		PostgresDSN: dsn,
		RedisAddr:   redisAddr,
		RedisPass:   getEnv("REDIS_PASSWORD", ""),
		RedisTLS:    getEnv("REDIS_TLS", "false") == "true",
		JWTSecret:   jwtSecret,
	}, nil
}

func getEnv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
