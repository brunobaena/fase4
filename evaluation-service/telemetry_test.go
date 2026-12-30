package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"

	"go.opentelemetry.io/otel"
)

func TestRunServiceExportsOTLPSignals(t *testing.T) {
	received := make(map[string]bool)
	var mu sync.Mutex
	collector := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			t.Errorf("método OTLP = %s, esperado POST", r.Method)
		}
		mu.Lock()
		received[r.URL.Path] = true
		mu.Unlock()
		w.Header().Set("Content-Type", "application/x-protobuf")
		w.WriteHeader(http.StatusOK)
	}))
	t.Cleanup(collector.Close)

	t.Setenv("OTEL_SDK_DISABLED", "false")
	t.Setenv("OTEL_RESOURCE_ATTRIBUTES", "")
	t.Setenv("OTEL_EXPORTER_OTLP_ENDPOINT", collector.URL)
	t.Setenv("OTEL_EXPORTER_OTLP_HEADERS", "")
	for signal, path := range map[string]string{"TRACES": "traces", "METRICS": "metrics", "LOGS": "logs"} {
		t.Setenv("OTEL_EXPORTER_OTLP_"+signal+"_ENDPOINT", collector.URL+"/v1/"+path)
		t.Setenv("OTEL_EXPORTER_OTLP_"+signal+"_HEADERS", "")
	}

	logger := slog.Default()
	tracerProvider := otel.GetTracerProvider()
	meterProvider := otel.GetMeterProvider()
	propagator := otel.GetTextMapPropagator()
	errorHandler := otel.GetErrorHandler()
	t.Cleanup(func() {
		slog.SetDefault(logger)
		otel.SetTracerProvider(tracerProvider)
		otel.SetMeterProvider(meterProvider)
		otel.SetTextMapPropagator(propagator)
		otel.SetErrorHandler(errorHandler)
	})

	const serviceName = "evaluation-service"
	exitCode := runService(serviceName, func(ctx context.Context) error {
		ctx, span := otel.Tracer(serviceName).Start(ctx, "test request")
		defer span.End()

		counter, err := otel.Meter(serviceName).Int64Counter("test.requests")
		if err != nil {
			return err
		}
		counter.Add(ctx, 1)
		slog.InfoContext(ctx, "Requisição de teste")
		return nil
	})
	if exitCode != 0 {
		t.Fatalf("runService retornou %d, esperado 0", exitCode)
	}

	mu.Lock()
	defer mu.Unlock()
	for _, path := range []string{"/v1/traces", "/v1/metrics", "/v1/logs"} {
		if !received[path] {
			t.Errorf("collector não recebeu %s no encerramento", path)
		}
	}
}

func TestRunServiceReturnsFailure(t *testing.T) {
	t.Setenv("OTEL_SDK_DISABLED", "true")
	exitCode := runService("evaluation-service", func(context.Context) error {
		return errors.New("falha no serviço")
	})
	if exitCode != 1 {
		t.Errorf("runService retornou %d, esperado 1", exitCode)
	}
}

func TestRunServiceRejectsInvalidTelemetryResource(t *testing.T) {
	t.Setenv("OTEL_SDK_DISABLED", "false")
	t.Setenv("OTEL_EXPORTER_OTLP_ENDPOINT", "http://127.0.0.1:1")
	t.Setenv("OTEL_RESOURCE_ATTRIBUTES", "atributo-sem-valor")
	exitCode := runService("evaluation-service", func(context.Context) error {
		t.Error("o serviço foi iniciado com atributos OTLP inválidos")
		return nil
	})
	if exitCode != 1 {
		t.Errorf("runService retornou %d, esperado 1", exitCode)
	}
}

func TestServeHTTP(t *testing.T) {
	handler := http.NewServeMux()
	t.Run("reports a listen failure", func(t *testing.T) {
		if err := serveHTTP(t.Context(), "127.0.0.1:invalid", "evaluation-service", handler); err == nil {
			t.Fatal("serveHTTP não retornou o erro de escuta")
		}
	})
	t.Run("shuts down on cancellation", func(t *testing.T) {
		ctx, cancel := context.WithCancel(t.Context())
		cancel()
		if err := serveHTTP(ctx, "127.0.0.1:0", "evaluation-service", handler); err != nil {
			t.Fatalf("serveHTTP retornou erro ao encerrar: %v", err)
		}
	})
}
