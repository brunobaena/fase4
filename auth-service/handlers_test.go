package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/DATA-DOG/go-sqlmock"
)

func newAuthTestApp(t *testing.T) (*App, sqlmock.Sqlmock) {
	t.Helper()
	db, mock, err := sqlmock.New()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if err := mock.ExpectationsWereMet(); err != nil {
			t.Error(err)
		}
		_ = db.Close()
	})
	return &App{DB: db, MasterKey: "test-master"}, mock
}

func TestCreateAndValidateAPIKey(t *testing.T) {
	app, mock := newAuthTestApp(t)
	create := app.masterKeyAuthMiddleware(http.HandlerFunc(app.createKeyHandler))
	request := httptest.NewRequest(http.MethodPost, "/admin/keys", strings.NewReader(`{"name":"demo"}`))
	denied := httptest.NewRecorder()
	create.ServeHTTP(denied, request)
	if denied.Code != http.StatusForbidden {
		t.Fatalf("criação sem chave mestra retornou %d", denied.Code)
	}

	mock.ExpectQuery("INSERT INTO api_keys").WithArgs("demo", sqlmock.AnyArg()).
		WillReturnRows(sqlmock.NewRows([]string{"id"}).AddRow(1))
	request.Header.Set("Authorization", "Bearer "+app.MasterKey)
	created := httptest.NewRecorder()
	create.ServeHTTP(created, request)
	var response CreateKeyResponse
	if created.Code != http.StatusCreated || json.Unmarshal(created.Body.Bytes(), &response) != nil ||
		response.Name != "demo" || response.Key == "" {
		t.Fatalf("criação não retornou a chave de demo: status %d", created.Code)
	}

	validate := httptest.NewRequest(http.MethodGet, "/validate", nil)
	validate.Header.Set("Authorization", "Bearer "+response.Key)
	mock.ExpectQuery("SELECT id FROM api_keys").WithArgs(hashAPIKey(response.Key)).
		WillReturnRows(sqlmock.NewRows([]string{"id"}).AddRow(1))
	valid := httptest.NewRecorder()
	app.validateKeyHandler(valid, validate)
	if valid.Code != http.StatusOK {
		t.Errorf("validação retornou %d para chave ativa", valid.Code)
	}

	mock.ExpectQuery("SELECT id FROM api_keys").WithArgs(hashAPIKey(response.Key)).WillReturnError(sql.ErrNoRows)
	inactive := httptest.NewRecorder()
	app.validateKeyHandler(inactive, validate)
	if inactive.Code != http.StatusUnauthorized {
		t.Errorf("validação retornou %d para chave inativa", inactive.Code)
	}

	mock.ExpectQuery("INSERT INTO api_keys").WithArgs("demo", sqlmock.AnyArg()).
		WillReturnError(errors.New("banco indisponível"))
	request = httptest.NewRequest(http.MethodPost, "/admin/keys", strings.NewReader(`{"name":"demo"}`))
	request.Header.Set("Authorization", "Bearer "+app.MasterKey)
	failed := httptest.NewRecorder()
	create.ServeHTTP(failed, request)
	if failed.Code != http.StatusInternalServerError {
		t.Errorf("falha no banco retornou HTTP %d, esperado 500", failed.Code)
	}
}

type disconnectedWriter struct{ *httptest.ResponseRecorder }

func (disconnectedWriter) Write([]byte) (int, error) {
	return 0, errors.New("cliente desconectado")
}

func TestHandlersLogResponseWriteErrors(t *testing.T) {
	app, mock := newAuthTestApp(t)
	var logs bytes.Buffer
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&logs, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })

	mock.ExpectQuery("SELECT id FROM api_keys").WithArgs(hashAPIKey("test-key")).
		WillReturnRows(sqlmock.NewRows([]string{"id"}).AddRow(1))
	mock.ExpectQuery("INSERT INTO api_keys").WithArgs("demo", sqlmock.AnyArg()).
		WillReturnRows(sqlmock.NewRows([]string{"id"}).AddRow(2))

	writer := disconnectedWriter{httptest.NewRecorder()}
	app.healthHandler(writer, httptest.NewRequest(http.MethodGet, "/health", nil))
	request := httptest.NewRequest(http.MethodGet, "/validate", nil)
	request.Header.Set("Authorization", "Bearer test-key")
	app.validateKeyHandler(disconnectedWriter{httptest.NewRecorder()}, request)
	app.createKeyHandler(disconnectedWriter{httptest.NewRecorder()},
		httptest.NewRequest(http.MethodPost, "/admin/keys", strings.NewReader(`{"name":"demo"}`)))

	for _, endpoint := range []string{"health", "validação", "criação de chave"} {
		if !strings.Contains(logs.String(), "Erro ao escrever resposta de "+endpoint) {
			t.Errorf("falha de escrita de %s não foi registrada", endpoint)
		}
	}
}

func TestRunReportsDatabaseConnectionError(t *testing.T) {
	t.Setenv("MASTER_KEY", "test-master")
	t.Setenv("DATABASE_URL", "postgres://test@127.0.0.1:1/test?sslmode=disable")
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if err := run(ctx); err == nil || !strings.Contains(err.Error(), "conectar ao banco de dados") {
		t.Fatalf("run retornou %v, esperado erro de conexão", err)
	}
}

func TestRunRequiresDatabaseURLAndMasterKey(t *testing.T) {
	t.Setenv("DATABASE_URL", "")
	t.Setenv("MASTER_KEY", "")
	if err := run(t.Context()); err == nil || !strings.Contains(err.Error(), "DATABASE_URL") {
		t.Fatalf("run sem DATABASE_URL retornou %v", err)
	}
	t.Setenv("DATABASE_URL", "postgres://127.0.0.1/test")
	if err := run(t.Context()); err == nil || !strings.Contains(err.Error(), "MASTER_KEY") {
		t.Fatalf("run sem MASTER_KEY retornou %v", err)
	}
}

func TestRunClosesDatabaseAfterShutdown(t *testing.T) {
	app, mock := newAuthTestApp(t)
	mock.ExpectClose()
	t.Setenv("DATABASE_URL", "postgres://example.test/auth")
	t.Setenv("MASTER_KEY", "test-master")
	t.Setenv("PORT", "0")
	ctx, cancel := context.WithCancel(t.Context())
	cancel()

	if err := runWithDatabase(ctx, func(_ context.Context, databaseURL string) (*sql.DB, error) {
		if databaseURL != "postgres://example.test/auth" {
			t.Errorf("URL recebida = %q", databaseURL)
		}
		return app.DB, nil
	}); err != nil {
		t.Fatalf("serviço não encerrou corretamente: %v", err)
	}
}
