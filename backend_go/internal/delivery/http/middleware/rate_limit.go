package middleware

import (
	"net/http"

	"bisindo-backend/internal/dto"

	"github.com/gin-gonic/gin"
	"github.com/redis/go-redis/v9"
	"github.com/ulule/limiter/v3"
	mgin "github.com/ulule/limiter/v3/drivers/middleware/gin"
	sredis "github.com/ulule/limiter/v3/drivers/store/redis"
)

func RateLimiter(rdb *redis.Client) (gin.HandlerFunc, error) {
	rate, err := limiter.NewRateFromFormatted("30-M")
	if err != nil {
		return nil, err
	}

	store, err := sredis.NewStoreWithOptions(rdb, limiter.StoreOptions{
		Prefix: "bisindo_rl",
	})
	if err != nil {
		return nil, err
	}

	instance := limiter.New(store, rate)
	return mgin.NewMiddleware(instance, mgin.WithLimitReachedHandler(func(c *gin.Context) {
		c.JSON(http.StatusTooManyRequests, dto.APIResponse{
			Success: false,
			Error:   "Terlalu banyak permintaan. Coba lagi dalam beberapa saat.",
		})
	})), nil
}
