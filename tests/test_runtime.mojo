from std.ffi import external_call
from malloy import Runtime, StaticConnection


def main() raises:
    var rt = Runtime("build/malloy-host")

    # dotted table name (the case that broke malloy-py)
    var sql = rt.get_sql("tests/models/table_columns.malloy", "columns -> by_position")
    if "FROM information_schema.columns" not in sql or "ORDER BY 5" not in sql:
        raise Error("unexpected sql: " + sql)

    # Stub schemas from linear-inbox's hotdata_client.py (_STUB_SCHEMAS).
    var conn = StaticConnection()
    conn.add_table(
        "emails",
        [
            ("event_id", "varchar"),
            ("message_id", "varchar"),
            ("created_at", "timestamp"),
            ("subject", "varchar"),
            ("direction", "varchar"),
            ("from_address", "varchar"),
            ("body_markdown", "varchar"),
            ("email_id", "varchar"),
            ("body_text", "varchar"),
            ("cc_addresses", "varchar"),
            ("headers_json", "varchar"),
        ],
    )
    conn.add_table("email_embeddings", [("message_id", "varchar")])
    conn.add_table(
        "sender_events",
        [
            ("address", "varchar"),
            ("event", "varchar"),
            ("value", "varchar"),
            ("source_issue_id", "varchar"),
            ("at", "timestamp"),
        ],
    )
    rt.use_connection(conn)

    # linear-inbox's real models (vendored in tests/models)
    sql = rt.get_sql("tests/models/emails.malloy", "emails -> { select: event_id }")
    if "ROW_NUMBER()" not in sql:
        raise Error("unexpected sql: " + sql)
    sql = rt.get_sql(
        "tests/models/sender_events.malloy", "sender_events -> current_tags"
    )
    if "sender_events" not in sql or "last_added" not in sql:
        raise Error("unexpected sql: " + sql)
    sql = rt.get_sql(
        "tests/models/sender_stats.malloy",
        "sender_emails -> summary + {where: contains!boolean(lower(from_address), 'a@x.com')}",
    )
    if "recent" not in sql:
        raise Error("unexpected sql: " + sql)

    # errors surface as raised errors; the host survives them
    var failed = False
    try:
        _ = rt.get_sql("tests/models/emails.malloy", "emails -> { group_by: nope }")
    except e:
        failed = True
    if not failed:
        raise Error("expected a compile error")
    _ = rt.get_sql("tests/models/table_columns.malloy", "columns -> by_position")

    # kill the host: the next call restarts it and re-declares the tables
    _ = external_call["kill", Int32](rt.host.pid, Int32(9))
    sql = rt.get_sql("tests/models/emails.malloy", "emails -> { select: event_id }")
    if "ROW_NUMBER()" not in sql:
        raise Error("not restarted: " + sql)
    rt.close()
    print("ok")
