package domain

import (
	"time"

	"github.com/google/uuid"
)

type User struct {
	ID           uuid.UUID `json:"id"`
	FullName     string    `json:"full_name"`
	Email        string    `json:"email"`
	PasswordHash string    `json:"-"`
	Role         string    `json:"role"`
	CreatedAt    time.Time `json:"created_at"`
}

type GlossDictionary struct {
	ID                uuid.UUID `json:"id"`
	GlossToken        string    `json:"gloss_token"`
	Category          string    `json:"category"`
	AnimationAssetKey string    `json:"animation_asset_key"`
	Description       string    `json:"description"`
}

type TranslationLog struct {
	ID               uuid.UUID `json:"id"`
	UserID           *uuid.UUID `json:"user_id,omitempty"`
	Direction        string    `json:"direction"`
	InputPayload     []byte    `json:"input_payload"`
	OutputPayload    []byte    `json:"output_payload"`
	FacialExpression string    `json:"facial_expression,omitempty"`
	LatencyMs        int       `json:"latency_ms"`
}
