import importlib.util
import json
import logging
import sys
import threading
from pathlib import Path
from unittest.mock import ANY, Mock

import boto3
import dotenv
import pytest
from botocore.exceptions import ClientError
from opentelemetry import trace
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import SimpleSpanProcessor
from opentelemetry.sdk.trace.export.in_memory_span_exporter import InMemorySpanExporter


@pytest.fixture
def worker(monkeypatch):
    session = Mock()
    session.client.side_effect = {"sqs": Mock(), "dynamodb": Mock()}.__getitem__
    root_logger = logging.getLogger()
    original_level = root_logger.level
    path = Path(__file__).resolve().parents[1] / "app.py"
    spec = importlib.util.spec_from_file_location("app", path)
    module = importlib.util.module_from_spec(spec)
    with monkeypatch.context() as startup:
        startup.setenv("AWS_REGION", "us-east-2")
        startup.setenv("AWS_SQS_URL", "https://sqs.us-east-2.amazonaws.com/123456789012/test")
        startup.setenv("AWS_DYNAMODB_TABLE", "test-events")
        startup.setattr(boto3, "Session", lambda **_: session)
        startup.setattr(dotenv, "load_dotenv", lambda: False)
        startup.setattr(threading.Thread, "start", lambda self: None)
        startup.setitem(sys.modules, spec.name, module)
        spec.loader.exec_module(module)
    yield module
    root_logger.removeHandler(module.console)
    root_logger.setLevel(original_level)


@pytest.fixture
def telemetry(worker, monkeypatch):
    exporter = InMemorySpanExporter()
    provider = TracerProvider()
    provider.add_span_processor(SimpleSpanProcessor(exporter))
    counter = Mock()
    monkeypatch.setattr(worker, "tracer", provider.get_tracer("test-analytics"))
    monkeypatch.setattr(worker, "events_processed", counter)
    yield exporter, counter
    provider.shutdown()


@pytest.fixture
def evaluation_message():
    return {
        "MessageId": "message-1",
        "ReceiptHandle": "receipt-1",
        "Body": json.dumps({
            "user_id": "alice",
            "flag_name": "demo",
            "result": True,
            "timestamp": "2026-12-29T12:00:00Z",
        }),
        "MessageAttributes": {
            "traceparent": {
                "DataType": "String",
                "StringValue": "00-0123456789abcdef0123456789abcdef-1234567890abcdef-01",
            },
            "tracestate": {"DataType": "String", "StringValue": "demo=test"},
        },
    }


def test_worker_processes_event_with_producer_trace(worker, telemetry, evaluation_message):
    exporter, counter = telemetry
    worker.sqs_client.receive_message.side_effect = [{}, {"Messages": [evaluation_message]}, StopIteration]

    with pytest.raises(StopIteration):
        worker.sqs_worker_loop()

    worker.sqs_client.receive_message.assert_called_with(
        QueueUrl=worker.SQS_QUEUE_URL,
        MaxNumberOfMessages=10,
        MessageAttributeNames=["traceparent", "tracestate"],
        WaitTimeSeconds=20,
    )
    worker.dynamodb_client.put_item.assert_called_once_with(
        TableName="test-events",
        Item={
            "event_id": {"S": ANY},
            "user_id": {"S": "alice"},
            "flag_name": {"S": "demo"},
            "result": {"BOOL": True},
            "timestamp": {"S": "2026-12-29T12:00:00Z"},
        },
    )
    worker.sqs_client.delete_message.assert_called_once_with(
        QueueUrl=worker.SQS_QUEUE_URL, ReceiptHandle="receipt-1"
    )
    counter.add.assert_called_once_with(1, {"outcome": "success"})
    span, = exporter.get_finished_spans()
    assert span.kind is trace.SpanKind.CONSUMER
    assert span.parent.is_remote
    assert span.parent.span_id == 0x1234567890ABCDEF
    assert span.context.trace_id == 0x0123456789ABCDEF0123456789ABCDEF
    assert span.context.trace_state.get("demo") == "test"


@pytest.mark.parametrize("error", ["invalid_json", "missing_fields", "dynamodb"])
def test_worker_keeps_failed_message_for_retry(worker, telemetry, evaluation_message, error):
    exporter, counter = telemetry
    evaluation_message.pop("MessageAttributes")
    if error == "invalid_json":
        evaluation_message["Body"] = "{"  # Invalid JSON
    elif error == "missing_fields":
        evaluation_message["Body"] = "{}"
    else:
        worker.dynamodb_client.put_item.side_effect = ClientError(
            {"Error": {"Code": "InternalServerError"}}, "PutItem"
        )

    worker.process_message(evaluation_message)

    worker.sqs_client.delete_message.assert_not_called()
    counter.add.assert_called_once_with(1, {"outcome": "error"})
    span, = exporter.get_finished_spans()
    assert span.parent is None
    assert span.status.status_code is trace.StatusCode.ERROR


@pytest.mark.parametrize("error", [ClientError({"Error": {"Code": "Unavailable"}}, "ReceiveMessage"),
                                    boto3.exceptions.Boto3Error("SQS indisponível")])
def test_worker_waits_before_retrying_sqs_failure(worker, monkeypatch, error):
    sleep = Mock()
    monkeypatch.setattr(worker.time, "sleep", sleep)
    worker.sqs_client.receive_message.side_effect = [error, StopIteration]

    with pytest.raises(StopIteration):
        worker.sqs_worker_loop()

    sleep.assert_called_once_with(10)
    assert worker.sqs_client.receive_message.call_count == 2
