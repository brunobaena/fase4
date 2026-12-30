package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	"github.com/go-redis/redis/v8"
)

func TestEvaluationUsesServicesAndCachesDecision(t *testing.T) {
	t.Setenv("SERVICE_API_KEY", "test-key")
	cache := miniredis.RunT(t)
	if err := cache.Set("flag_info:demo", "invalid JSON"); err != nil {
		t.Fatal(err)
	}
	client := redis.NewClient(&redis.Options{Addr: cache.Addr()})
	t.Cleanup(func() { _ = client.Close() })

	var requests atomic.Int32
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests.Add(1)
		if r.Method != http.MethodGet || r.Header.Get("Authorization") != "Bearer test-key" {
			t.Errorf("requisição sem GET autenticado para %s", r.URL.Path)
		}
		switch r.URL.Path {
		case "/flags/demo":
			_, _ = io.WriteString(w, `{"name":"demo","is_enabled":true}`)
		case "/flags/broken":
			w.WriteHeader(http.StatusBadGateway)
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	t.Cleanup(upstream.Close)
	app := &App{RedisClient: client, HttpClient: upstream.Client(), FlagServiceURL: upstream.URL, TargetingServiceURL: upstream.URL}

	for range 2 {
		response := httptest.NewRecorder()
		app.evaluationHandler(response, httptest.NewRequest(http.MethodGet, "/evaluate?flag_name=demo&user_id=alice", nil))
		var evaluation EvaluationResponse
		if response.Code != http.StatusOK || json.Unmarshal(response.Body.Bytes(), &evaluation) != nil ||
			!evaluation.Result || evaluation.FlagName != "demo" || evaluation.UserID != "alice" {
			t.Fatalf("avaliação sem regra de targeting: HTTP %d, corpo %s", response.Code, response.Body.String())
		}
	}
	t.Run("client disconnects while receiving response", func(t *testing.T) {
		evaluation := httptest.NewRecorder()
		app.evaluationHandler(disconnectedWriter{evaluation},
			httptest.NewRequest(http.MethodGet, "/evaluate?flag_name=demo&user_id=alice", nil))
		health := httptest.NewRecorder()
		app.healthHandler(disconnectedWriter{health}, httptest.NewRequest(http.MethodGet, "/health", nil))
		if evaluation.Code != http.StatusOK || health.Code != http.StatusOK {
			t.Errorf("status antes da falha de escrita: avaliação=%d, health=%d", evaluation.Code, health.Code)
		}
	})
	if got := requests.Load(); got != 2 {
		t.Errorf("os serviços receberam %d requisições, esperado 2 antes do cache hit", got)
	}

	missing := httptest.NewRecorder()
	app.evaluationHandler(missing, httptest.NewRequest(http.MethodGet, "/evaluate?flag_name=missing&user_id=alice", nil))
	var evaluation EvaluationResponse
	if missing.Code != http.StatusOK || json.Unmarshal(missing.Body.Bytes(), &evaluation) != nil || evaluation.Result {
		t.Errorf("avaliação de flag inexistente: HTTP %d, corpo %s", missing.Code, missing.Body.String())
	}

	broken := httptest.NewRecorder()
	app.evaluationHandler(broken, httptest.NewRequest(http.MethodGet, "/evaluate?flag_name=broken&user_id=alice", nil))
	if broken.Code != http.StatusBadGateway {
		t.Errorf("falha do flag-service retornou HTTP %d, esperado 502", broken.Code)
	}

	// A indisponibilidade do Redis não deve impedir a avaliação pelos serviços.
	if err := client.Close(); err != nil {
		t.Fatal(err)
	}
	if result, err := app.getDecision(t.Context(), "alice", "demo"); err != nil || !result {
		t.Errorf("avaliação com Redis indisponível retornou %t, %v", result, err)
	}
}

type disconnectedWriter struct{ *httptest.ResponseRecorder }

func (disconnectedWriter) Write([]byte) (int, error) {
	return 0, errors.New("cliente desconectado")
}

func TestFetchFlagAndRuleErrors(t *testing.T) {
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/rules/demo":
			_, _ = io.WriteString(w, `{"flag_name":"demo","is_enabled":true,"rules":{"type":"PERCENTAGE","value":100}}`)
		case "/flags/invalid":
			_, _ = io.WriteString(w, "invalid JSON")
		case "/flags/truncated":
			w.Header().Set("Content-Length", "100")
			_, _ = io.WriteString(w, "{}")
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	t.Cleanup(upstream.Close)
	app := &App{HttpClient: upstream.Client(), FlagServiceURL: upstream.URL, TargetingServiceURL: upstream.URL}

	rule, err := app.fetchRule(t.Context(), "demo")
	if err != nil || rule.Rules.Type != "PERCENTAGE" || rule.Rules.Value != float64(100) {
		t.Fatalf("regra retornada: %+v, erro: %v", rule, err)
	}
	if _, err := app.fetchRule(t.Context(), "missing"); !errors.As(err, new(*NotFoundError)) {
		t.Errorf("regra inexistente retornou %v, esperado NotFoundError", err)
	}

	for path, message := range map[string]string{
		"invalid":   "desserializar resposta do flag-service",
		"truncated": "ler resposta do flag-service",
	} {
		if _, err := app.fetchFlag(t.Context(), path); err == nil || !strings.Contains(err.Error(), message) {
			t.Errorf("flag %s retornou %v, esperado erro com %q", path, err, message)
		}
	}

	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if _, err := app.fetchFlag(ctx, "demo"); !errors.Is(err, context.Canceled) {
		t.Errorf("consulta cancelada retornou %v", err)
	}
	app.FlagServiceURL = ":invalid"
	if _, err := app.fetchFlag(t.Context(), "demo"); err == nil {
		t.Error("URL inválida não foi rejeitada")
	}
}

func TestRunStartsWithRedisAndShutsDown(t *testing.T) {
	cache := miniredis.RunT(t)
	t.Setenv("PORT", "0")
	t.Setenv("REDIS_URL", "redis://"+cache.Addr())
	t.Setenv("FLAG_SERVICE_URL", "http://127.0.0.1:1")
	t.Setenv("TARGETING_SERVICE_URL", "http://127.0.0.1:1")
	t.Setenv("AWS_SQS_URL", "https://sqs.us-east-2.amazonaws.com/123456789012/test")
	t.Setenv("AWS_REGION", "us-east-2")
	t.Setenv("AWS_CONFIG_FILE", filepath.Join(t.TempDir(), "config"))
	t.Setenv("AWS_SHARED_CREDENTIALS_FILE", filepath.Join(t.TempDir(), "credentials"))
	t.Setenv("AWS_EC2_METADATA_DISABLED", "true")
	t.Setenv("AWS_PROFILE", "")
	t.Setenv("AWS_DEFAULT_PROFILE", "")

	ctx, cancel := context.WithTimeout(t.Context(), time.Second)
	defer cancel()
	if err := run(ctx); err != nil {
		t.Fatalf("serviço não encerrou após cancelar o contexto: %v", err)
	}
}

func TestRunRejectsInvalidConfiguration(t *testing.T) {
	t.Setenv("REDIS_URL", "redis://127.0.0.1:1")
	t.Setenv("FLAG_SERVICE_URL", "http://127.0.0.1:1")
	t.Setenv("TARGETING_SERVICE_URL", "http://127.0.0.1:1")
	t.Setenv("AWS_SQS_URL", "https://sqs.us-east-2.amazonaws.com/123456789012/test")
	t.Setenv("AWS_REGION", "us-east-2")
	for _, scenario := range []struct{ variable, value, message string }{
		{"REDIS_URL", "", "REDIS_URL deve ser definida"},
		{"FLAG_SERVICE_URL", "", "FLAG_SERVICE_URL deve ser definida"},
		{"TARGETING_SERVICE_URL", "", "TARGETING_SERVICE_URL deve ser definida"},
		{"AWS_REGION", "", "AWS_REGION deve ser definida"},
		{"REDIS_URL", "invalid-redis-url", "parsear a URL do Redis"},
	} {
		t.Run(scenario.message, func(t *testing.T) {
			t.Setenv(scenario.variable, scenario.value)
			if err := run(t.Context()); err == nil || !strings.Contains(err.Error(), scenario.message) {
				t.Errorf("run retornou %v, esperado erro %q", err, scenario.message)
			}
		})
	}
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if err := run(ctx); err == nil || !strings.Contains(err.Error(), "conectar ao Redis") {
		t.Errorf("run com Redis indisponível retornou %v", err)
	}
}
