from std.ffi import external_call
from malloy import Runtime, StaticConnection


def main() raises:
    var rt = Runtime("build/malloy-host")

    # dotted table name (the case that broke malloy-py)
    var sql = rt.get_sql("tests/models/table_columns.malloy", "columns -> by_position")
    if "FROM information_schema.columns" not in sql or "ORDER BY 5" not in sql:
        raise Error("unexpected sql: " + sql)

    # declared stub table with an aggregate
    var conn = StaticConnection()
    conn.add_table("emails", [("message_id", "varchar"), ("direction", "varchar")])
    rt.use_connection(conn)
    sql = rt.get_sql("tests/models/emails.malloy", "emails -> { group_by: direction aggregate: n }")
    if "COUNT(1)" not in sql:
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
    sql = rt.get_sql("tests/models/emails.malloy", "emails -> { group_by: direction aggregate: n }")
    if "COUNT(1)" not in sql:
        raise Error("not restarted: " + sql)
    rt.close()
    print("ok")
