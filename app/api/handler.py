"""Small task API invoked by an API Gateway HTTP API with a JWT authorizer."""

from __future__ import annotations

import json
import re
import uuid
from datetime import date, datetime, timezone
from pathlib import PurePath
from typing import Any, Callable

MAX_BODY_BYTES = 8_192
MAX_UPLOAD_BYTES = 2 * 1024 * 1024
ALLOWED_CONTENT_TYPES = {"application/pdf", "text/plain", "image/png", "image/jpeg"}
CLIENT_ID_PATTERN = re.compile(r"^[A-Za-z0-9._-]{8,128}$")


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def _response(status: int, body: dict[str, Any] | None, origin: str) -> dict[str, Any]:
    headers = {
        "content-type": "application/json; charset=utf-8",
        "access-control-allow-origin": origin,
        "access-control-allow-headers": "authorization,content-type",
        "access-control-allow-methods": "GET,POST,PATCH,DELETE,OPTIONS",
        "vary": "Origin",
    }
    return {"statusCode": status, "headers": headers, "body": "" if body is None else json.dumps(body)}


def _claims(event: dict[str, Any]) -> dict[str, str] | None:
    claims = event.get("requestContext", {}).get("authorizer", {}).get("jwt", {}).get("claims", {})
    tenant_id = claims.get("tid")
    object_id = claims.get("oid")
    if not tenant_id or not object_id:
        return None
    return {"tenant_id": str(tenant_id), "object_id": str(object_id)}


def _key_condition(user_key: str) -> Any:
    from boto3.dynamodb.conditions import Key

    return Key("userId").eq(user_key)


def _request_body(event: dict[str, Any]) -> dict[str, Any]:
    body = event.get("body") or "{}"
    if event.get("isBase64Encoded"):
        raise ValueError("Base64 request bodies are not supported.")
    if len(body.encode("utf-8")) > MAX_BODY_BYTES:
        raise ValueError("Request body is too large.")
    parsed = json.loads(body)
    if not isinstance(parsed, dict):
        raise ValueError("A JSON object is required.")
    return parsed


def _task_id(event: dict[str, Any]) -> str | None:
    value = event.get("pathParameters", {}).get("taskId")
    if not value or len(str(value)) > 64:
        return None
    return str(value)


def _find_task(table: Any, user_key: str, task_id: str) -> dict[str, Any] | None:
    result = table.get_item(Key={"userId": user_key, "recordId": f"task#{task_id}"})
    return result.get("Item")


def _valid_due_date(value: Any) -> str | None:
    if value in (None, ""):
        return None
    if not isinstance(value, str):
        raise ValueError("Son tarih YYYY-MM-DD biçiminde olmalı.")
    try:
        date.fromisoformat(value)
    except ValueError as error:
        raise ValueError("Son tarih YYYY-MM-DD biçiminde olmalı.") from error
    if len(value) != 10:
        raise ValueError("Son tarih YYYY-MM-DD biçiminde olmalı.")
    return value


def handle(
    event: dict[str, Any],
    table: Any,
    s3_client: Any,
    bucket: str,
    web_origin: str,
    *,
    max_upload_bytes: int = MAX_UPLOAD_BYTES,
    key_condition: Callable[[str], Any] = _key_condition,
) -> dict[str, Any]:
    """Route a validated API Gateway event; dependencies are injected for unit tests."""
    method = event.get("requestContext", {}).get("http", {}).get("method", "")
    path = event.get("rawPath", "")
    if method == "OPTIONS":
        return _response(204, None, web_origin)

    identity = _claims(event)
    if identity is None:
        return _response(401, {"message": "A valid Entra user token is required."}, web_origin)
    user_key = f"{identity['tenant_id']}_{identity['object_id']}"

    try:
        if method == "GET" and path == "/tasks":
            result = table.query(KeyConditionExpression=key_condition(user_key))
            tasks = [
                _public_task(item)
                for item in result.get("Items", [])
                if str(item.get("recordId", "")).startswith("task#")
            ]
            tasks.sort(key=lambda item: item.get("createdAt", ""), reverse=True)
            return _response(200, {"tasks": tasks}, web_origin)

        if method == "POST" and path == "/tasks":
            body = _request_body(event)
            title = body.get("title")
            if not isinstance(title, str) or not title.strip() or len(title.strip()) > 100:
                return _response(400, {"message": "Görev adı 1–100 karakter olmalı."}, web_origin)
            try:
                due_date = _valid_due_date(body.get("dueDate"))
            except ValueError as error:
                return _response(400, {"message": str(error)}, web_origin)
            task_id = str(uuid.uuid4())
            now = _now()
            item = {
                "userId": user_key,
                "recordId": f"task#{task_id}",
                "id": task_id,
                "title": title.strip(),
                "dueDate": due_date or "",
                "completed": False,
                "createdAt": now,
                "updatedAt": now,
                "noteName": "",
            }
            table.put_item(Item=item)
            return _response(201, {"task": _public_task(item)}, web_origin)

        task_id = _task_id(event)
        if not task_id:
            return _response(404, {"message": "Görev bulunamadı."}, web_origin)
        task = _find_task(table, user_key, task_id)
        if task is None:
            return _response(404, {"message": "Görev bulunamadı."}, web_origin)

        if method == "PATCH" and path.startswith("/tasks/") and "/upload" not in path:
            body = _request_body(event)
            if set(body) != {"completed"} or not isinstance(body.get("completed"), bool):
                return _response(400, {"message": "Yalnızca completed alanı true veya false olabilir."}, web_origin)
            now = _now()
            table.update_item(
                Key={"userId": user_key, "recordId": f"task#{task_id}"},
                UpdateExpression="SET completed = :completed, updatedAt = :updatedAt",
                ExpressionAttributeValues={":completed": body["completed"], ":updatedAt": now},
            )
            return _response(200, {"id": task_id, "completed": body["completed"]}, web_origin)

        if method == "DELETE" and path.startswith("/tasks/"):
            table.delete_item(Key={"userId": user_key, "recordId": f"task#{task_id}"})
            return _response(204, None, web_origin)

        if method == "POST" and path.endswith("/upload"):
            body = _request_body(event)
            file_name = PurePath(str(body.get("fileName", ""))).name.strip()
            content_type = body.get("contentType")
            size = body.get("size")
            client_id = str(body.get("clientId", ""))
            if not file_name or len(file_name) > 120 or file_name in {".", ".."}:
                return _response(400, {"message": "Dosya adı geçersiz."}, web_origin)
            if content_type not in ALLOWED_CONTENT_TYPES:
                return _response(400, {"message": "PDF, TXT, PNG veya JPG dosyası seç."}, web_origin)
            if not isinstance(size, int) or size < 1 or size > max_upload_bytes:
                return _response(413, {"message": "Dosya boyutu 1 bayt ile 2 MiB arasında olmalı."}, web_origin)
            if not CLIENT_ID_PATTERN.fullmatch(client_id):
                return _response(400, {"message": "Analytics client id geçersiz."}, web_origin)
            upload_id = str(uuid.uuid4())
            key = f"{user_key}/{task_id}/{upload_id}/{file_name}"
            metadata = {
                "x-amz-meta-user-id": user_key,
                "x-amz-meta-task-id": task_id,
                "x-amz-meta-client-id": client_id,
            }
            fields = {"Content-Type": content_type, **metadata}
            conditions = [
                {"Content-Type": content_type},
                *[{key_name: value} for key_name, value in metadata.items()],
                ["content-length-range", 1, max_upload_bytes],
            ]
            post = s3_client.generate_presigned_post(
                Bucket=bucket,
                Key=key,
                Fields=fields,
                Conditions=conditions,
                ExpiresIn=300,
            )
            return _response(200, {"upload": {**post, "objectKey": key}}, web_origin)

        return _response(404, {"message": "İşlem bulunamadı."}, web_origin)
    except (json.JSONDecodeError, UnicodeEncodeError, ValueError) as error:
        return _response(400, {"message": str(error)[:160]}, web_origin)


def _public_task(item: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": item.get("id", ""),
        "title": item.get("title", ""),
        "dueDate": item.get("dueDate") or None,
        "completed": bool(item.get("completed", False)),
        "createdAt": item.get("createdAt", ""),
        "noteName": item.get("noteName") or None,
    }


def lambda_handler(event: dict[str, Any], context: Any) -> dict[str, Any]:
    import boto3

    table = boto3.resource("dynamodb").Table(__import__("os").environ["TASKS_TABLE"])
    s3_client = boto3.client("s3")
    return handle(
        event,
        table,
        s3_client,
        __import__("os").environ["UPLOADS_BUCKET"],
        __import__("os").environ["WEB_ORIGIN"],
    )
