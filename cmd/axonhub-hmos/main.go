// 职责: 为 OpenHarmony HAP 提供 c-shared 入口，从应用沙箱目录配置并启动 AxonHub 服务。
// 关联文件:
//   cmd/axonhub/main.go
//   conf/conf.go
//   internal/server/server.go
// 注意事项:
//   必须使用带 OpenHarmony TLSDESC 支持的 Go fork 并以 GOOS=openharmony 编译，否则 musl 下 dlopen 报 initial-exec TLS 错误。
//   importDB 在启动服务前替换沙箱数据库；导入失败只记录错误并继续启动现有服务。
package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"sync"
	"time"
	"unsafe"

	"go.uber.org/fx"
	"go.uber.org/fx/fxevent"
	sdk "go.opentelemetry.io/otel/sdk/metric"

	_ "time/tzdata"

	"github.com/looplj/axonhub/conf"
	"github.com/looplj/axonhub/internal/build"
	"github.com/looplj/axonhub/internal/ent"
	"github.com/looplj/axonhub/internal/log"
	"github.com/looplj/axonhub/internal/metrics"
	"github.com/looplj/axonhub/internal/server"
	"github.com/looplj/axonhub/internal/server/biz"
	"github.com/looplj/axonhub/llm/transformer/antigravity"
)

var startOnce sync.Once

type hmosLogger struct {
	stderr io.Writer
}

func (l *hmosLogger) LogEvent(event fxevent.Event) {
	log.Debug(context.Background(), "fx event", log.Any("event", event))

	if e, ok := event.(*fxevent.Started); ok && e.Err != nil {
		log.Error(context.Background(), "failed to start server", log.Cause(e.Err))
		fmt.Fprintf(l.stderr, "failed to start server: %v\n", e.Err)
	}
}

func ensureConfig(dir string, port int) (string, error) {
	cfgPath := filepath.Join(dir, "config.yml")

	content := fmt.Sprintf(`server:
  host: "127.0.0.1"
  port: %d
  name: "AxonHub"
db:
  dialect: "sqlite3"
  dsn: "file:%s?cache=shared&_fk=1&_pragma=journal_mode(WAL)"
cache:
  mode: "memory"
log:
  level: "info"
  encoding: "json"
  output: "file"
  file:
    path: "%s"
    max_size: 50
    max_age: 7
    max_backups: 2
    local_time: true
`, port, filepath.Join(dir, "axonhub.db"), filepath.Join(dir, "axonhub.log"))

	if err := os.WriteFile(cfgPath, []byte(content), 0o600); err != nil {
		return "", err
	}
	return cfgPath, nil
}

func startAxonServer() {
	server.Run(
		fx.StartTimeout(60*time.Second),
		fx.StopTimeout(30*time.Second),
		fx.WithLogger(func() fxevent.Logger {
			return &hmosLogger{stderr: os.Stderr}
		}),
		conf.Module,
		fx.Provide(metrics.NewProvider),
		fx.Invoke(func(lc fx.Lifecycle, server *server.Server, provider *sdk.MeterProvider, ent *ent.Client, requestSvc *biz.RequestService) {
			lc.Append(fx.Hook{
				OnStart: func(ctx context.Context) error {
					if provider != nil {
						return metrics.SetupMetrics(provider, server.Config.Name)
					}
					return nil
				},
				OnStop: func(ctx context.Context) error {
					if provider != nil {
						return provider.Shutdown(ctx)
					}
					return nil
				},
			})
			lc.Append(fx.Hook{
				OnStart: func(ctx context.Context) error {
					go func() {
						cleanupCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
						defer cancel()

						if err := requestSvc.ClearStaleProcessingOnStartup(cleanupCtx); err != nil {
							log.Warn(context.Background(), "failed to cancel stale processing records on startup", log.Cause(err))
						}
					}()

					go func() {
						err := server.Run()
						if err != nil {
							log.Error(context.Background(), "server run error:", log.Cause(err))
						}
					}()
					go antigravity.InitVersion(context.Background())

					return nil
				},
				OnStop: func(ctx context.Context) error {
					err := server.Shutdown(ctx)
					if err != nil {
						log.Error(context.Background(), "server shutdown error:", log.Cause(err))
					}

					err = ent.Close()
					if err != nil {
						log.Error(context.Background(), "ent close error:", log.Cause(err))
					}

					return nil
				},
			})
		}),
	)
}

//export AxonHubStart
func AxonHubStart(dataDir *C.char, port C.int, importURL *C.char) *C.char {
	dir := C.GoString(dataDir)
	listenPort := int(port)
	url := C.GoString(importURL)
	var startErr error
	startOnce.Do(func() {
		if err := os.MkdirAll(dir, 0o700); err != nil {
			startErr = err
			return
		}
		if url != "" {
			if err := importDB(url, dir); err != nil {
				fmt.Fprintf(os.Stderr, "import config db failed: %v\n", err)
			}
		}
		if err := os.Chdir(dir); err != nil {
			startErr = err
			return
		}
		cfgPath, err := ensureConfig(dir, listenPort)
		if err != nil {
			startErr = err
			return
		}
		conf.SetConfigFile(cfgPath)
		go func() {
			defer func() {
				if r := recover(); r != nil {
					log.Error(context.Background(), "axonhub panic", log.Any("panic", r))
				}
			}()
			startAxonServer()
		}()
	})
	if startErr != nil {
		return C.CString("error: " + startErr.Error())
	}
	return C.CString("started")
}

//export AxonHubVersion
func AxonHubVersion() *C.char {
	return C.CString(build.GetBuildInfo().String())
}

func main() {
	_ = unsafe.Pointer(nil)
}

func importDB(url, dir string) error {
	client := &http.Client{Timeout: 120 * time.Second}
	resp, err := client.Get(url)
	if err != nil {
		return fmt.Errorf("download db: %w", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("download status %d", resp.StatusCode)
	}
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return err
	}
	if len(body) < 100 || string(body[:15]) != "SQLite format 3" {
		return fmt.Errorf("invalid sqlite db (%d bytes)", len(body))
	}
	dbPath := filepath.Join(dir, "axonhub.db")
	tmp := dbPath + ".import"
	if err := os.WriteFile(tmp, body, 0o644); err != nil {
		return err
	}
	for _, suffix := range []string{"-wal", "-shm"} {
		_ = os.Remove(dbPath + suffix)
	}
	if _, err := os.Stat(dbPath); err == nil {
		bak := dbPath + fmt.Sprintf(".bak-%d", time.Now().Unix())
		if err := os.Rename(dbPath, bak); err != nil {
			return err
		}
	}
	return os.Rename(tmp, dbPath)
}
