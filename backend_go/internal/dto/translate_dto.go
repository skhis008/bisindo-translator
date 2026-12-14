package dto

type RegisterRequest struct {
	FullName string `json:"full_name" binding:"required,min=2,max=100"`
	Email    string `json:"email" binding:"required,email"`
	Password string `json:"password" binding:"required,min=8"`
	Role     string `json:"role" binding:"required,oneof=deaf_user public_staff"`
}

type LoginRequest struct {
	Email    string `json:"email" binding:"required,email"`
	Password string `json:"password" binding:"required"`
}

type AuthResponse struct {
	AccessToken string `json:"access_token"`
	UserID      string `json:"user_id"`
	FullName    string `json:"full_name"`
	Role        string `json:"role"`
}

type GlossToTextRequest struct {
	Glosses    []string `json:"glosses" binding:"required,min=1,max=30"`
	Expression string   `json:"expression" binding:"max=30"`
}

type GlossToTextResponse struct {
	NaturalText string `json:"natural_text"`
	Tone        string `json:"tone"`
	Cached      bool   `json:"cached"`
}

type TextToGlossRequest struct {
	SpokenText string `json:"spoken_text" binding:"required,min=2,max=500"`
}

type AvatarAction struct {
	Token        string `json:"token"`
	AnimationKey string `json:"animation_key"`
}

type TextToGlossResponse struct {
	SimplifiedText string         `json:"simplified_text"`
	GlossTokens    []string       `json:"gloss_tokens"`
	AvatarSequence []AvatarAction `json:"avatar_sequence"`
	Cached         bool           `json:"cached"`
}

type APIResponse struct {
	Success bool   `json:"success"`
	Data    any    `json:"data,omitempty"`
	Error   string `json:"error,omitempty"`
}
