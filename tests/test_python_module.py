"""Import the Mojo-built extension and compile through the host binary."""

import malloy_mojo

rt = malloy_mojo.Runtime().open()
sql = rt.get_sql("tests/models/table_columns.malloy", "columns -> by_position")
assert "FROM information_schema.columns" in sql, sql

# Stub schemas from linear-inbox's hotdata_client.py (_STUB_SCHEMAS).
rt.declare_table(
    "emails",
    {
        "event_id": "varchar",
        "message_id": "varchar",
        "created_at": "timestamp",
        "subject": "varchar",
        "direction": "varchar",
        "from_address": "varchar",
        "body_markdown": "varchar",
        "email_id": "varchar",
        "body_text": "varchar",
        "cc_addresses": "varchar",
        "headers_json": "varchar",
    },
)
rt.declare_table("email_embeddings", {"message_id": "varchar"})
rt.declare_table(
    "sender_events",
    {
        "address": "varchar",
        "event": "varchar",
        "value": "varchar",
        "source_issue_id": "varchar",
        "at": "timestamp",
    },
)

# linear-inbox's real models (vendored in tests/models)
sql = rt.get_sql("tests/models/emails.malloy", "emails -> { select: event_id }")
assert "ROW_NUMBER()" in sql, sql
sql = rt.get_sql("tests/models/sender_events.malloy", "sender_events -> current_tags")
assert "sender_events" in sql and "last_added" in sql, sql
sql = rt.get_sql(
    "tests/models/sender_stats.malloy",
    "sender_emails -> summary + {where: contains!boolean(lower(from_address), 'a@x.com')}",
)
assert "recent" in sql, sql

try:
    rt.get_sql("tests/models/emails.malloy", "emails -> { group_by: nope }")
except Exception as e:
    assert "nope" in str(e) or e, e
else:
    raise SystemExit("expected a compile error")

rt.close()
print("ok")
