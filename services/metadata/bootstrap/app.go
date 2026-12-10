package bootstrap

import (
	"crypto/rand"
	"encoding/hex"
	contract "github.com/goravel/framework/contracts/foundation"
	routecontract "github.com/goravel/framework/contracts/route"
	"github.com/goravel/framework/facades"
	"github.com/goravel/framework/foundation"
	frameworkroute "github.com/goravel/framework/route"
	goravelgin "github.com/goravel/gin"
	"isme.gg/metadata/app/services"
	"isme.gg/metadata/routes"
	"os"
)

func Boot(s *services.Service) contract.Application {
	// No sessions or encrypted persisted data: a process-local key is sufficient.
	key := os.Getenv("APP_KEY")
	if key == "" {
		var b [16]byte
		if _, err := rand.Read(b[:]); err != nil {
			panic(err)
		}
		key = hex.EncodeToString(b[:])
		if err := os.Setenv("APP_KEY", key); err != nil {
			panic(err)
		}
	}
	return foundation.Setup().
		WithConfig(func() {
			c := facades.Config()
			c.Add("app", map[string]any{"name": "isme-metadata", "key": key, "env": "production", "debug": false, "host": "0.0.0.0", "port": "8080", "locale": "en", "fallback_locale": "en", "timezone": "UTC"})
			c.Add("http", map[string]any{"default": "gin", "drivers": map[string]any{"gin": map[string]any{"driver": "gin", "route": func() (routecontract.Route, error) { return goravelgin.NewRoute(c, map[string]any{"driver": "gin"}) }}}})
		}).
		WithProviders(func() []contract.ServiceProvider {
			return []contract.ServiceProvider{&frameworkroute.ServiceProvider{}, &goravelgin.ServiceProvider{}}
		}).
		WithRouting(func() { facades.Route().SetGlobalMiddleware(nil); routes.Register(s) }).Create()
}
