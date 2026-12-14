package repository

import (
	"context"
	"fmt"

	"bisindo-backend/internal/domain"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

type BisindoRepository interface {
	CreateUser(ctx context.Context, u *domain.User) error
	GetUserByEmail(ctx context.Context, email string) (*domain.User, error)
	GetAnimationKeysByTokens(ctx context.Context, tokens []string) (map[string]string, error)
	SaveTranslationLog(ctx context.Context, log *domain.TranslationLog) error
}

type postgresRepo struct {
	db *pgxpool.Pool
}

func NewPostgresRepository(db *pgxpool.Pool) BisindoRepository {
	return &postgresRepo{db: db}
}

func (r *postgresRepo) CreateUser(ctx context.Context, u *domain.User) error {
	query := `
		INSERT INTO users (full_name, email, password_hash, role)
		VALUES ($1, $2, $3, $4)
		RETURNING id, created_at`
	return r.db.QueryRow(ctx, query, u.FullName, u.Email, u.PasswordHash, u.Role).
		Scan(&u.ID, &u.CreatedAt)
}

func (r *postgresRepo) GetUserByEmail(ctx context.Context, email string) (*domain.User, error) {
	query := `SELECT id, full_name, email, password_hash, role, created_at FROM users WHERE email = $1`
	var u domain.User
	err := r.db.QueryRow(ctx, query, email).
		Scan(&u.ID, &u.FullName, &u.Email, &u.PasswordHash, &u.Role, &u.CreatedAt)
	if err != nil {
		return nil, fmt.Errorf("user tidak ditemukan: %w", err)
	}
	return &u, nil
}

func (r *postgresRepo) GetAnimationKeysByTokens(ctx context.Context, tokens []string) (map[string]string, error) {
	result := make(map[string]string)
	if len(tokens) == 0 {
		return result, nil
	}

	query := `SELECT gloss_token, animation_asset_key FROM bisindo_gloss_dictionary WHERE gloss_token = ANY($1)`
	rows, err := r.db.Query(ctx, query, tokens)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	for rows.Next() {
		var token, animKey string
		if err := rows.Scan(&token, &animKey); err == nil {
			result[token] = animKey
		}
	}
	return result, nil
}

func (r *postgresRepo) SaveTranslationLog(ctx context.Context, l *domain.TranslationLog) error {
	if l.ID == uuid.Nil {
		l.ID = uuid.New()
	}
	query := `
		INSERT INTO translation_logs (id, user_id, direction, input_payload, output_payload, facial_expression, latency_ms)
		VALUES ($1, $2, $3, $4, $5, $6, $7)`
	_, err := r.db.Exec(ctx, query,
		l.ID, l.UserID, l.Direction, l.InputPayload, l.OutputPayload, l.FacialExpression, l.LatencyMs,
	)
	return err
}
