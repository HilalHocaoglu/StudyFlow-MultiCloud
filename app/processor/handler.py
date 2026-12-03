"""Process private S3 uploads after ObjectCreated and attach their metadata to tasks."""

from __future__ import annotations

import json
import logging
import os
from datetime import datetime, timezone
from urllib.parse import unquote_plus
from urllib.request import Request, urlopen
from typing import Any, Callable

LOGGER = logging.getLogger()
LOGGER.setLevel(logging.INFO)


def send_measurement_protocol(measurement_id: str, api_secret: str, client_id: str) -> None:
    """Send one GA4 event over TLS. The secret is never written to logs or state."""
    endpoint = "https://www.google-analytics.com/mp/collect"
    body = json.dumps({
        "client_id": client_id,
        "events": [{"name": "note_processed", "params": {"engagement_time_msec": 1}}],
    }).encode("utf-8")
    request = Request(
        f"{endpoint}?measurement_id={measurement_id}&api_secret={api_secret}",
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urlopen(request, timeout=4) as response:
        if response.status >= 300:
            raise RuntimeError("GA4 endpoint rejected the event.")


def process_s3_event(
    event: dict[str, Any],
    table: Any,
    s3_client: Any,
    *,
    measurement_id: str = "",
    get_api_secret: Callable[[], str] | None = None,
    send_event: Callable[[str, str, str], None] = send_measurement_protocol,
    now: Callable[[], str] | None = None,
) -> int:
    """Persist upload metadata and optionally send the GA4 server event."""
    timestamp = now or (lambda: datetime.now(timezone.utc).isoformat(timespec="seconds"))
    processed = 0
    for record in event.get("Records", []):
        bucket = record["s3"]["bucket"]["name"]
        object_key = unquote_plus(record["s3"]["object"]["key"])
        parts = object_key.split("/", 3)
        if len(parts) != 4:
            raise ValueError("Upload object key does not follow the StudyFlow key format.")
        user_key, task_id, upload_id, file_name = parts
        head = s3_client.head_object(Bucket=bucket, Key=object_key)
        metadata = {str(key).lower(): str(value) for key, value in head.get("Metadata", {}).items()}
        if metadata.get("user-id") != user_key or metadata.get("task-id") != task_id:
            raise ValueError("Upload metadata does not match the object path.")

        uploaded_at = timestamp()
        file_size = int(head.get("ContentLength", 0))
        content_type = head.get("ContentType", "application/octet-stream")
        item = {
            "userId": user_key,
            "recordId": f"note#{upload_id}",
            "taskId": task_id,
            "objectKey": object_key,
            "noteName": file_name,
            "size": file_size,
            "contentType": content_type,
            "uploadedAt": uploaded_at,
        }
        table.put_item(Item=item)
        table.update_item(
            Key={"userId": user_key, "recordId": f"task#{task_id}"},
            UpdateExpression="SET noteName = :name, updatedAt = :updatedAt",
            ExpressionAttributeValues={":name": file_name, ":updatedAt": uploaded_at},
        )
        processed += 1

        client_id = metadata.get("client-id", "")
        if measurement_id and get_api_secret and client_id:
            try:
                secret = get_api_secret()
                if secret:
                    send_event(measurement_id, secret, client_id)
            except Exception as error:  # The note remains usable even if analytics is unavailable.
                LOGGER.warning("GA4 event delivery skipped (%s).", type(error).__name__)

    return processed


def lambda_handler(event: dict[str, Any], context: Any) -> dict[str, int]:
    import boto3

    dynamodb = boto3.resource("dynamodb")
    s3_client = boto3.client("s3")
    table = dynamodb.Table(os.environ["TASKS_TABLE"])
    parameter_name = os.environ.get("GA4_SECRET_PARAMETER", "")
    measurement_id = os.environ.get("GA4_MEASUREMENT_ID", "")
    ssm = boto3.client("ssm") if parameter_name and measurement_id else None

    def get_api_secret() -> str:
        if not ssm:
            return ""
        result = ssm.get_parameter(Name=parameter_name, WithDecryption=True)
        return result["Parameter"]["Value"]

    count = process_s3_event(
        event,
        table,
        s3_client,
        measurement_id=measurement_id,
        get_api_secret=get_api_secret if ssm else None,
    )
    LOGGER.info("Processed %s uploaded note(s).", count)
    return {"processed": count}
