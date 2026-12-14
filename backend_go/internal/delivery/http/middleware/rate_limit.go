package middleware

import (
	"fmt"
	"net/http"

	"bisindo-backend/internal/dto"

	"github.com/gin-gonic/gin"
	"github.com/redis/go-redis/v9"
	"github.com/ulule/limiter/v3"
	mgin "github.com/ulule/limiter/v3/drivers/middleware/gin"
	sredis "github.com/ulule/limiter/v3/drivers/store/redis"
)

func RateLimiter(rdb *redis.Client, perMinute string) (gin.HandlerFunc, error) {
	formatted := fmt.Sprintf("%s-M", perMinute)
	rate, err := limiter.NewRateFromFormatted(formatted)
	if err != nil {
		// fallback to safe default
		rate = limiter.Rate{Period: 60, Limit: 60}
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
			Error:   "Terlalu banyak permintaan. Coba lagi sebentar ya.",
		})
	})), nil
}
