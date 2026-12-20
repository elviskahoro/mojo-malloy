"""The `Connection` trait: a source of table schemas for the Malloy compiler.

Nothing executes: the compiler only needs column names and types to emit SQL.
"""


trait Connection:
    def dialect(self) -> String:
        """The SQL dialect the compiler emits for this connection (e.g. `duckdb`)."""
        ...

    def table_names(self) -> List[String]:
        """Names of the tables this connection declares."""
        ...

    def columns(self, table: String) -> List[Tuple[String, String]]:
        """(column name, DuckDB type) pairs for one declared table."""
        ...


struct StaticConnection(Connection, Movable):
    """A connection with a fixed set of declared tables."""

    var tables: List[String]
    var schemas: List[List[Tuple[String, String]]]

    def __init__(out self):
        self.tables = List[String]()
        self.schemas = List[List[Tuple[String, String]]]()

    def add_table(mut self, name: String, columns: List[Tuple[String, String]]):
        self.tables.append(name.copy())
        self.schemas.append(columns.copy())

    def dialect(self) -> String:
        return "duckdb"

    def table_names(self) -> List[String]:
        return self.tables.copy()

    def columns(self, table: String) -> List[Tuple[String, String]]:
        for i in range(len(self.tables)):
            if self.tables[i] == table:
                return self.schemas[i].copy()
        return List[Tuple[String, String]]()
