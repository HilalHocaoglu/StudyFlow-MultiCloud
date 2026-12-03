import json
import unittest

from handler import handle


class FakeTable:
    def __init__(self):
        self.items = {}

    def query(self, KeyConditionExpression):
        return {"Items": [item for item in self.items.values() if item["userId"] == KeyConditionExpression]}

    def put_item(self, Item):
        self.items[(Item["userId"], Item["recordId"])] = dict(Item)

    def get_item(self, Key):
        item = self.items.get((Key["userId"], Key["recordId"]))
        return {"Item": dict(item)} if item else {}

    def update_item(self, Key, UpdateExpression, ExpressionAttributeValues):
        item = self.items[(Key["userId"], Key["recordId"])]
        item["completed"] = ExpressionAttributeValues[":completed"]
        item["updatedAt"] = ExpressionAttributeValues[":updatedAt"]

    def delete_item(self, Key):
        self.items.pop((Key["userId"], Key["recordId"]), None)


class FakeS3:
    def __init__(self):
        self.last_request = None

    def generate_presigned_post(self, **kwargs):
        self.last_request = kwargs
        return {"url": "https://private.example.test", "fields": kwargs["Fields"]}


def api_event(method, path, *, body=None, task_id=None, claims=True):
    return {
        "rawPath": path,
        "pathParameters": {"taskId": task_id} if task_id else {},
        "requestContext": {
            "http": {"method": method},
            "authorizer": {"jwt": {"claims": {"tid": "tenant-1", "oid": "student-1"} if claims else {}}},
        },
        "body": json.dumps(body) if body is not None else None,
    }


class HandlerTests(unittest.TestCase):
    def setUp(self):
        self.table = FakeTable()
        self.s3 = FakeS3()
        self.invoke = lambda event: handle(
            event, self.table, self.s3, "private-notes", "https://studyflow.example.test",
            key_condition=lambda user_key: user_key,
        )

    def test_rejects_missing_entra_claims(self):
        response = self.invoke(api_event("GET", "/tasks", claims=False))
        self.assertEqual(response["statusCode"], 401)

    def test_creates_lists_updates_and_deletes_user_task(self):
        created = self.invoke(api_event("POST", "/tasks", body={"title": "Read chapter", "dueDate": "2026-12-10"}))
        self.assertEqual(created["statusCode"], 201)
        task = json.loads(created["body"])["task"]
        self.assertEqual(task["title"], "Read chapter")
        self.assertEqual(len(self.table.items), 1)

        listed = self.invoke(api_event("GET", "/tasks"))
        self.assertEqual([row["id"] for row in json.loads(listed["body"])["tasks"]], [task["id"]])

        updated = self.invoke(api_event("PATCH", f"/tasks/{task['id']}", task_id=task["id"], body={"completed": True}))
        self.assertEqual(updated["statusCode"], 200)
        self.assertTrue(self.table.items[("tenant-1_student-1", f"task#{task['id']}")]["completed"])

        deleted = self.invoke(api_event("DELETE", f"/tasks/{task['id']}", task_id=task["id"]))
        self.assertEqual(deleted["statusCode"], 204)
        self.assertFalse(self.table.items)

    def test_rejects_invalid_title_and_date(self):
        self.assertEqual(self.invoke(api_event("POST", "/tasks", body={"title": " "}))["statusCode"], 400)
        self.assertEqual(self.invoke(api_event("POST", "/tasks", body={"title": "Exam", "dueDate": "next week"}))["statusCode"], 400)

    def test_upload_requires_owned_task_allowed_type_and_size_limit(self):
        created = self.invoke(api_event("POST", "/tasks", body={"title": "Prepare slides"}))
        task_id = json.loads(created["body"])["task"]["id"]
        body = {"fileName": "notes.pdf", "contentType": "application/pdf", "size": 200, "clientId": "12345.67890"}

        too_large = self.invoke(api_event("POST", f"/tasks/{task_id}/upload", task_id=task_id, body={**body, "size": 3 * 1024 * 1024}))
        self.assertEqual(too_large["statusCode"], 413)
        unsupported = self.invoke(api_event("POST", f"/tasks/{task_id}/upload", task_id=task_id, body={**body, "contentType": "application/octet-stream"}))
        self.assertEqual(unsupported["statusCode"], 400)
        uploaded = self.invoke(api_event("POST", f"/tasks/{task_id}/upload", task_id=task_id, body=body))
        self.assertEqual(uploaded["statusCode"], 200)
        self.assertEqual(self.s3.last_request["ExpiresIn"], 300)
        self.assertEqual(self.s3.last_request["Bucket"], "private-notes")
        self.assertIn(["content-length-range", 1, 2 * 1024 * 1024], self.s3.last_request["Conditions"])

    def test_cors_preflight_does_not_require_token(self):
        response = self.invoke(api_event("OPTIONS", "/tasks", claims=False))
        self.assertEqual(response["statusCode"], 204)
        self.assertEqual(response["headers"]["access-control-allow-origin"], "https://studyflow.example.test")


if __name__ == "__main__":
    unittest.main()
