"""Compile Malloy to SQL by talking to the malloy-host binary over stdio."""

from .connection import Connection
from .json import quote, string_field
from .process import Child


struct Runtime(Movable, Writable):
    """One long-lived host process; each call is one request and one reply."""

    var host: Child
    var next_id: Int
    var host_path: String
    var declared: List[String]  # init bodies, replayed if the host is restarted
    var raw_inits: List[String]  # init lines forwarded by the service, replayed too

    def __init__(out self, host_path: String) raises:
        self.host = Child(host_path)
        self.next_id = 0
        self.host_path = host_path.copy()
        self.declared = List[String]()
        self.raw_inits = List[String]()

    def write_repr_to(self, mut writer: Some[Writer]):
        writer.write("malloy.Runtime")

    def write_to(self, mut writer: Some[Writer]):
        writer.write("malloy.Runtime(", self.host_path, ")")

    def declare_table(mut self, name: String, columns: List[Tuple[String, String]]) raises:
        """Declare a table's schema (column name, DuckDB type); nothing executes."""
        var cols = String("{")
        for i in range(len(columns)):
            if i > 0:
                cols += ","
            cols += quote(columns[i][0]) + ":" + quote(columns[i][1])
        cols += "}"
        var body = '"op":"init","tables":{' + quote(name) + ":" + cols + "}"
        _ = self._call(body)
        self.declared.append(body)

    def use_connection[C: Connection](mut self, conn: C) raises:
        """Declare every table of `conn` to the compiler."""
        var names = conn.table_names()
        for i in range(len(names)):
            self.declare_table(names[i], conn.columns(names[i]))

    def get_sql(mut self, model_path: String, query: String) raises -> String:
        """SQL for `query` (bare form, e.g. `columns -> by_position`) on a model file."""
        var full = query.copy()
        if not query.startswith("run:") and not query.startswith("query:"):
            full = "run: " + query
        var reply = self._call(
            '"op":"compile","modelPath":' + quote(model_path) + ',"query":' + quote(full)
        )
        var err = string_field(reply, "error")
        if err:
            raise Error(err.value())
        var sql = string_field(reply, "sql")
        if not sql:
            raise Error("host reply had no sql: " + reply)
        return sql.value()

    def _restart(mut self) raises:
        """Replace a dead host with a fresh one and re-declare the tables."""
        self.host.close()
        self.host = Child(self.host_path)
        for i in range(len(self.declared)):
            var body = self.declared[i].copy()
            _ = self._send(body)
        for i in range(len(self.raw_inits)):
            var l = self.raw_inits[i].copy()
            _ = self.host_roundtrip(l)

    def _send(mut self, body: String) raises -> String:
        self.next_id += 1
        self.host.write_line("{" + '"id":' + String(self.next_id) + "," + body + "}")
        return self.host.read_line()

    def _call(mut self, body: String) raises -> String:
        var reply: String
        try:
            reply = self._send(body)
        except:
            # The host died (crash or kill): restart it once and retry.
            self._restart()
            reply = self._send(body)
        var err = string_field(reply, "error")
        if err:
            raise Error(err.value())
        return reply

    def forward(mut self, line: String) raises -> String:
        """Send one raw request line to the host and return its raw reply line.

        A dead host is restarted once and the request retried."""
        var reply: String
        var is_init = '"op":"init"' in line
        try:
            reply = self.host_roundtrip(line)
        except:
            self._restart()
            reply = self.host_roundtrip(line)
        if is_init:
            self.raw_inits.append(line.copy())
        return reply

    def host_roundtrip(mut self, line: String) raises -> String:
        self.host.write_line(line)
        return self.host.read_line()

    def close(mut self):
        self.host.close()
