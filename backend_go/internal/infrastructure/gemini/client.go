package gemini

import (
	"context"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"google.golang.org/genai"
)

type LLMProvider interface {
	GenerateJSON(ctx context.Context, prompt string) (string, error)
}

type Client struct {
	sdk    *genai.Client
	models []string
}

func NewClient(ctx context.Context, apiKey, primaryModel string) (*Client, error) {
	sdk, err := genai.NewClient(ctx, &genai.ClientConfig{
		APIKey:  apiKey,
		Backend: genai.BackendGeminiAPI,
	})
	if err != nil {
		return nil, fmt.Errorf("gagal inisialisasi Gemini SDK: %w", err)
	}

	candidates := []string{
		primaryModel,
		"gemini-3.5-flash",
		"gemini-3.0-flash",
		"gemini-3-flash",
		"gemini-2.5-flash-lite",
		"gemini-2.0-flash",
		"gemini-2.0-flash-lite",
	}

	listCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	if page, err := sdk.Models.List(listCtx, nil); err == nil {
		for _, m := range page.Items {
			name := strings.TrimPrefix(m.Name, "models/")
			if strings.Contains(name, "gemini") && (strings.Contains(name, "flash") || strings.Contains(name, "lite")) {
				candidates = append(candidates, name)
			}
		}
	}

	var uniqueModels []string
	seen := make(map[string]bool)
	for _, m := range candidates {
		if m != "" && !seen[m] {
			seen[m] = true
			uniqueModels = append(uniqueModels, m)
		}
	}

	slog.Info("Daftar kandidat model Gemini aktif", "models", uniqueModels)

	return &Client{
		sdk:    sdk,
		models: uniqueModels,
	}, nil
}

func (c *Client) GenerateJSON(ctx context.Context, prompt string) (string, error) {
	cfg := &genai.GenerateContentConfig{
		ResponseMIMEType: "application/json",
		Temperature:      genai.Ptr[float32](0.2),
	}

	var lastErr error

	for _, model := range c.models {
		reqCtx, cancel := context.WithTimeout(ctx, 7*time.Second)
		resp, err := c.sdk.Models.GenerateContent(reqCtx, model, genai.Text(prompt), cfg)
		cancel()

		if err == nil {
			if resp.Text() == "" {
				return "", fmt.Errorf("gemini mengembalikan respons kosong")
			}
			slog.Info("Berhasil generate via Gemini", "model", model)
			return resp.Text(), nil
		}

		lastErr = err
		errMsg := err.Error()
		if strings.Contains(errMsg, "503") || strings.Contains(errMsg, "429") ||
			strings.Contains(errMsg, "UNAVAILABLE") || strings.Contains(errMsg, "404") ||
			strings.Contains(errMsg, "400") || strings.Contains(errMsg, "DeadlineExceeded") {
			slog.Warn("Model Gemini dilewati, mencoba kandidat berikutnya", "model", model, "reason", errMsg)
			continue
		}

		return "", fmt.Errorf("gemini generate error: %w", lastErr)
	}

	return "", fmt.Errorf("semua model gemini sedang sibuk, silakan coba sesaat lagi: %w", lastErr)
}
