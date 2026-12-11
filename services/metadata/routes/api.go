package routes

import (
	gh "github.com/goravel/framework/contracts/http"
	"github.com/goravel/framework/facades"
	"isme.gg/metadata/app/services"
)

func Register(s *services.Service) {
	for _, p := range []string{"/healthz", "/readyz", "/v1/catalog/regions", "/v1/catalog/home", "/v1/movies/{id}", "/v1/tv/{id}", "/v1/tv/{id}/seasons/{season}", "/v1/search", "/v1/genres", "/v1/platforms", "/v1/catalog/platform", "/v1/platform/availability"} {
		facades.Route().Get(p, func(ctx gh.Context) gh.Response {
			code, data, cache := s.Handle(ctx.Request().Origin())
			return ctx.Response().Header("Cache-Control", "no-store").Header("X-Metadata-Cache", cache).Data(code, "application/json", data)
		})
	}
}
