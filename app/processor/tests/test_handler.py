import unittest

from handler import process_s3_event


class FakeTable:
    def __init__(self):
        self.items = {}
        self.updates = []

    def put_item(self, Item):
        self.items[(Item["userId"], Item["recordId"])] = dict(Item)

    def update_item(self, **kwargs):
        self.updates.append(kwargs)


class FakeS3:
    def head_object(self, Bucket, Key):
        return {
            "Metadata": {"user-id": "tenant_student", "task-id": "task-7", "client-id": "12345.67890"},
            "ContentLength": 1234,
            "ContentType": "application/pdf",
        }


def s3_event(key="tenant_student/task-7/upload-9/week-4.pdf"):
    return {"Records": [{"s3": {"bucket": {"name": "private-notes"}, "object": {"key": key}}}]}


class ProcessorTests(unittest.TestCase):
    def setUp(self):
        self.table = FakeTable()
        self.s3 = FakeS3()
        self.sent = []

    def test_upload_metadata_is_saved_and_ga4_event_is_sent(self):
        count = process_s3_event(
            s3_event(), self.table, self.s3, measurement_id="G-ABC123",
            get_api_secret=lambda: "test-secret",
            send_event=lambda measurement_id, secret, client_id: self.sent.append((measurement_id, secret, client_id)),
            now=lambda: "2026-12-03T10:00:00+00:00",
        )
        note = self.table.items[("tenant_student", "note#upload-9")]
        self.assertEqual(count, 1)
        self.assertEqual(note["noteName"], "week-4.pdf")
        self.assertEqual(note["size"], 1234)
        self.assertEqual(len(self.table.updates), 1)
        self.assertEqual(self.sent, [("G-ABC123", "test-secret", "12345.67890")])

    def test_missing_analytics_secret_does_not_break_note_processing(self):
        count = process_s3_event(s3_event(), self.table, self.s3, measurement_id="", now=lambda: "now")
        self.assertEqual(count, 1)
        self.assertIn(("tenant_student", "note#upload-9"), self.table.items)
        self.assertEqual(self.sent, [])

    def test_rejects_key_outside_application_format(self):
        with self.assertRaises(ValueError):
            process_s3_event(s3_event("not-a-studyflow-key"), self.table, self.s3)

    def test_rejects_mismatched_metadata(self):
        class MismatchedS3(FakeS3):
            def head_object(self, Bucket, Key):
                return {"Metadata": {"user-id": "somebody_else", "task-id": "task-7"}}

        with self.assertRaises(ValueError):
            process_s3_event(s3_event(), self.table, MismatchedS3())


if __name__ == "__main__":
    unittest.main()
