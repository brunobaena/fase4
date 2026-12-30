package main

import (
	"context"
	"encoding/json"
	"errors"
	"testing"

	"github.com/aws/aws-sdk-go/aws"
	"github.com/aws/aws-sdk-go/aws/request"
	"github.com/aws/aws-sdk-go/service/sqs"
	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/codes"
	"go.opentelemetry.io/otel/propagation"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
	"go.opentelemetry.io/otel/sdk/trace/tracetest"
	"go.opentelemetry.io/otel/trace"
)

type sqsSenderStub struct {
	input *sqs.SendMessageInput
	err   error
}

func (s *sqsSenderStub) SendMessageWithContext(_ aws.Context, input *sqs.SendMessageInput, _ ...request.Option) (*sqs.SendMessageOutput, error) {
	s.input = input
	return &sqs.SendMessageOutput{}, s.err
}

func TestSendEvaluationEventPropagatesTrace(t *testing.T) {
	for _, scenario := range []struct {
		name       string
		err        error
		spanStatus codes.Code
	}{
		{"published", nil, codes.Unset},
		{"rejected", errors.New("SQS rejeitou a mensagem"), codes.Error},
	} {
		t.Run(scenario.name, func(t *testing.T) {
			sender := &sqsSenderStub{err: scenario.err}
			app := &App{SqsSvc: sender, SqsQueueURL: "https://sqs.us-east-2.amazonaws.com/123456789012/test"}

			recorder := tracetest.NewSpanRecorder()
			provider := sdktrace.NewTracerProvider(sdktrace.WithSpanProcessor(recorder))
			previous := otel.GetTracerProvider()
			otel.SetTracerProvider(provider)
			t.Cleanup(func() {
				otel.SetTracerProvider(previous)
				if err := provider.Shutdown(context.Background()); err != nil {
					t.Error(err)
				}
			})
			propagator := propagation.TraceContext{}
			ctx := propagator.Extract(t.Context(), propagation.MapCarrier{
				"traceparent": "00-0123456789abcdef0123456789abcdef-1234567890abcdef-01",
				"tracestate":  "demo=test",
			})
			app.sendEvaluationEvent(ctx, "alice", "demo", true)

			sent := sender.input
			if sent == nil {
				t.Fatal("o endpoint SQS não recebeu a mensagem")
			}
			var event EvaluationEvent
			if err := json.Unmarshal([]byte(aws.StringValue(sent.MessageBody)), &event); err != nil ||
				event.UserID != "alice" || event.FlagName != "demo" || !event.Result || event.Timestamp.IsZero() {
				t.Errorf("evento incorreto: %+v, erro: %v", event, err)
			}
			if aws.StringValue(sent.QueueUrl) != app.SqsQueueURL {
				t.Errorf("fila incorreta: %s", aws.StringValue(sent.QueueUrl))
			}

			spans := recorder.Ended()
			if len(spans) != 1 {
				t.Fatalf("foram registrados %d spans, esperado 1", len(spans))
			}
			span := spans[0]
			parent := trace.SpanContextFromContext(ctx)
			if span.SpanKind() != trace.SpanKindProducer || span.Parent().SpanID() != parent.SpanID() ||
				span.Status().Code != scenario.spanStatus {
				t.Errorf("span inesperado: tipo %v, pai %v, status %v", span.SpanKind(), span.Parent(), span.Status())
			}
			carrier := propagation.MapCarrier{}
			for key, value := range sent.MessageAttributes {
				carrier[key] = aws.StringValue(value.StringValue)
			}
			propagated := trace.SpanContextFromContext(propagator.Extract(t.Context(), carrier))
			if !propagated.Equal(span.SpanContext().WithRemote(true)) {
				t.Errorf("contexto propagado %v difere do span produtor %v", propagated, span.SpanContext())
			}

			app.SqsQueueURL = ""
			sender.input = nil
			app.sendEvaluationEvent(ctx, "alice", "demo", true)
			if sender.input != nil {
				t.Error("uma mensagem foi enviada sem configurar a fila")
			}
		})
	}
}
