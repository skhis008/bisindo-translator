package gemini

import (
	"context"
	"fmt"

	"google.golang.org/genai"
)

type LLMProvider interface {
	GenerateJSON(ctx context.Context, prompt string) (string, error)
}

type Client struct {
	sdk   *genai.Client
	model string
}

func NewClient(ctx context.Context, apiKey, model string) (*Client, error) {
	sdk, err := genai.NewClient(ctx, &genai.ClientConfig{
		APIKey:  apiKey,
		Backend: genai.BackendGeminiAPI,
	})
	if err != nil {
		return nil, fmt.Errorf("gagal inisialisasi Gemini SDK: %w", err)
	}

	return &Client{
		sdk:   sdk,
		model: model,
	}, nil
}

func (c *Client) GenerateJSON(ctx context.Context, prompt string) (string, error) {
	cfg := &genai.GenerateContentConfig{
		ResponseMIMEType: "application/json",
		Temperature:      genai.Ptr[float32](0.2),
	}

	resp, err := c.sdk.Models.GenerateContent(ctx, c.model, genai.Text(prompt), cfg)
	if err != nil {
		return "", fmt.Errorf("gemini generate error: %w", err)
	}

	if resp.Text() == "" {
		return "", fmt.Errorf("gemini mengembalikan respons kosong")
	}

	return resp.Text(), nil
}
