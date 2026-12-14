package handler

import (
	"net/http"
	"time"

	"bisindo-backend/internal/domain"
	"bisindo-backend/internal/dto"
	"bisindo-backend/internal/repository"

	"github.com/gin-gonic/gin"
	"github.com/golang-jwt/jwt/v5"
	"golang.org/x/crypto/bcrypt"
)

type AuthHandler struct {
	repo      repository.BisindoRepository
	jwtSecret string
}

func NewAuthHandler(repo repository.BisindoRepository, jwtSecret string) *AuthHandler {
	return &AuthHandler{repo: repo, jwtSecret: jwtSecret}
}

func (h *AuthHandler) Register(c *gin.Context) {
	var req dto.RegisterRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, dto.APIResponse{Success: false, Error: err.Error()})
		return
	}

	hashed, err := bcrypt.GenerateFromPassword([]byte(req.Password), bcrypt.DefaultCost)
	if err != nil {
		c.JSON(http.StatusInternalServerError, dto.APIResponse{Success: false, Error: "Gagal memproses password"})
		return
	}

	user := &domain.User{
		FullName:     req.FullName,
		Email:        req.Email,
		PasswordHash: string(hashed),
		Role:         req.Role,
	}

	if err := h.repo.CreateUser(c.Request.Context(), user); err != nil {
		c.JSON(http.StatusConflict, dto.APIResponse{Success: false, Error: "Email sudah terdaftar"})
		return
	}

	token, _ := h.generateToken(user)
	c.JSON(http.StatusCreated, dto.APIResponse{
		Success: true,
		Data: dto.AuthResponse{
			AccessToken: token,
			UserID:      user.ID.String(),
			FullName:    user.FullName,
			Role:        user.Role,
		},
	})
}

func (h *AuthHandler) Login(c *gin.Context) {
	var req dto.LoginRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, dto.APIResponse{Success: false, Error: err.Error()})
		return
	}

	user, err := h.repo.GetUserByEmail(c.Request.Context(), req.Email)
	if err != nil {
		c.JSON(http.StatusUnauthorized, dto.APIResponse{Success: false, Error: "Email atau password salah"})
		return
	}

	if err := bcrypt.CompareHashAndPassword([]byte(user.PasswordHash), []byte(req.Password)); err != nil {
		c.JSON(http.StatusUnauthorized, dto.APIResponse{Success: false, Error: "Email atau password salah"})
		return
	}

	token, _ := h.generateToken(user)
	c.JSON(http.StatusOK, dto.APIResponse{
		Success: true,
		Data: dto.AuthResponse{
			AccessToken: token,
			UserID:      user.ID.String(),
			FullName:    user.FullName,
			Role:        user.Role,
		},
	})
}

func (h *AuthHandler) generateToken(u *domain.User) (string, error) {
	claims := jwt.MapClaims{
		"sub":  u.ID.String(),
		"role": u.Role,
		"exp":  time.Now().Add(72 * time.Hour).Unix(),
	}
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, claims)
	return token.SignedString([]byte(h.jwtSecret))
}
