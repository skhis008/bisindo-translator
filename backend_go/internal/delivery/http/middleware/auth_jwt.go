package middleware

import (
	"net/http"
	"strings"

	"bisindo-backend/internal/dto"

	"github.com/gin-gonic/gin"
	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
)

func JWTAuth(secret string, optional bool) gin.HandlerFunc {
	return func(ctx *gin.Context) {
		tokenStr := tokenFromHeader(ctx.GetHeader("Authorization"))
		if tokenStr == "" {
			if optional {
				ctx.Next()
				return
			}
			ctx.AbortWithStatusJSON(http.StatusUnauthorized, dto.APIResponse{
				Success: false,
				Error:   "Header Authorization tidak ditemukan",
			})
			return
		}
		uid, ok := parseUserID(tokenStr, secret)
		if !ok {
			ctx.AbortWithStatusJSON(http.StatusUnauthorized, dto.APIResponse{
				Success: false,
				Error:   "Token tidak valid atau sudah kedaluwarsa",
			})
			return
		}
		if uid != uuid.Nil {
			ctx.Set("userID", uid)
		}
		ctx.Next()
	}
}

// JWTAuthOptionalQuery allows token via Authorization header OR ?token= query (useful for WebSocket).
func JWTAuthOptionalQuery(secret string) gin.HandlerFunc {
	return func(ctx *gin.Context) {
		tokenStr := tokenFromHeader(ctx.GetHeader("Authorization"))
		if tokenStr == "" {
			tokenStr = strings.TrimSpace(ctx.Query("token"))
		}
		if tokenStr == "" {
			ctx.Next()
			return
		}
		if uid, ok := parseUserID(tokenStr, secret); ok && uid != uuid.Nil {
			ctx.Set("userID", uid)
		}
		// optional: never block WS connection just because token missing/invalid in guest mode
		ctx.Next()
	}
}

func tokenFromHeader(authHeader string) string {
	if authHeader == "" {
		return ""
	}
	parts := strings.SplitN(authHeader, " ", 2)
	if len(parts) != 2 || !strings.EqualFold(parts[0], "Bearer") {
		return ""
	}
	return strings.TrimSpace(parts[1])
}

func parseUserID(tokenStr, secret string) (uuid.UUID, bool) {
	token, err := jwt.Parse(tokenStr, func(t *jwt.Token) (any, error) {
		if _, ok := t.Method.(*jwt.SigningMethodHMAC); !ok {
			return nil, jwt.ErrSignatureInvalid
		}
		return []byte(secret), nil
	})
	if err != nil || !token.Valid {
		return uuid.Nil, false
	}
	claims, ok := token.Claims.(jwt.MapClaims)
	if !ok {
		return uuid.Nil, false
	}
	sub, _ := claims["sub"].(string)
	uid, err := uuid.Parse(sub)
	if err != nil {
		return uuid.Nil, false
	}
	return uid, true
}
