import {test} from 'node:test';
import assert from 'node:assert';
import {spawn} from 'node:child_process';
import {join} from 'node:path';
import {Host} from './host';
import type {TableSchema} from './schema_connection';

// Stub schemas linear-inbox declares in inbox/hotdata_client.py (_STUB_SCHEMAS):
// only the columns its models use; nothing executes locally.
const STUBS: Record<string, TableSchema> = {
  emails: {
    event_id: 'varchar',
    message_id: 'varchar',
    created_at: 'timestamp',
    subject: 'varchar',
    direction: 'varchar',
    from_address: 'varchar',
    body_markdown: 'varchar',
    email_id: 'varchar',
    body_text: 'varchar',
    cc_addresses: 'varchar',
    headers_json: 'varchar',
  },
  email_embeddings: {message_id: 'varchar'},
  sender_events: {
    address: 'varchar',
    event: 'varchar',
    value: 'varchar',
    source_issue_id: 'varchar',
    at: 'timestamp',
  },
};

const MODELS = join(__dirname, '..', '..', 'tests', 'models');

const COLUMNS = `source: columns is duckdb.table('information_schema.columns') extend {
  view: by_position is {
    select: table_schema, table_name, column_name, data_type, ordinal_position
    order_by: ordinal_position
  }
}`;

test('dotted information_schema table compiles', async () => {
  const host = new Host();
  const r = await host.handle({
    id: 1,
    op: 'compile',
    model: COLUMNS,
    query: 'run: columns -> by_position',
  });
  await host.close();
  assert.ok(r.sql?.includes('information_schema.columns'), JSON.stringify(r));
  assert.ok(r.sql?.includes('ORDER BY 5'), r.sql);
});

test('stub table from init compiles with aggregates', async () => {
  const host = new Host();
  await host.handle({
    id: 1,
    op: 'init',
    tables: {emails: {message_id: 'varchar', direction: 'varchar'}},
  });
  const r = await host.handle({
    id: 2,
    op: 'compile',
    model: `source: e is duckdb.table('emails') extend { measure: n is count() }`,
    query: 'run: e -> { group_by: direction aggregate: n }',
  });
  await host.close();
  assert.ok(r.sql?.includes('COUNT(1)'), JSON.stringify(r));
});

test('linear-inbox models compile (vendored in tests/models)', async () => {
  const host = new Host();
  await host.handle({id: 1, op: 'init', tables: STUBS});
  // Per-sender filters as built by linear-inbox's hotdata_client.compile_views.
  const where = "{where: contains!boolean(lower(from_address), 'a@x.com')}";
  const subject = "{where: subject_key = decode!(from_hex!('68656c6c6f'))}";
  const cases: Array<[string, string, string]> = [
    ['table_columns.malloy', 'run: columns -> by_position', 'information_schema.columns'],
    ['emails.malloy', 'run: emails -> { select: event_id }', 'ROW_NUMBER()'],
    ['emails.malloy', 'run: emails -> lookup', '"event_id"'],
    ['emails.malloy', 'run: emails -> first_run', '2000'],
    ['emails.malloy', 'run: pending_emails -> pending', 'email_embeddings'],
    ['sender_events.malloy', 'run: sender_events -> current_tags', '"last_added"'],
    ['sender_events.malloy', 'run: sender_events -> latest_event', 'ROW_NUMBER()'],
    ['sender_stats.malloy', `run: sender_emails -> summary + ${where}`, '"recent"'],
    ['sender_stats.malloy', `run: sender_emails -> gaps + ${where}`, 'LAG('],
    ['sender_stats.malloy', `run: sender_emails -> subjects + ${where}`, '"subject"'],
    ['sender_stats.malloy', `run: sender_emails -> same_subject + ${where} + ${subject}`, 'from_hex'],
  ];
  let id = 2;
  for (const [model, query, needle] of cases) {
    const r = await host.handle({
      id: id++,
      op: 'compile',
      modelPath: join(MODELS, model),
      query,
    });
    assert.ok(r.sql?.includes(needle), `${model} ${query}: ${JSON.stringify(r)}`);
  }
  await host.close();
});

test('stdio: one JSON request per line, long-lived, exits on stdin close', async () => {
  const child = spawn(process.execPath, [join(__dirname, 'main.js')], {
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  let out = '';
  child.stdout.setEncoding('utf8');
  child.stdout.on('data', chunk => (out += chunk));
  child.stdin.write(JSON.stringify({id: 1, op: 'init', tables: STUBS}) + '\n');
  child.stdin.write(
    JSON.stringify({
      id: 2,
      op: 'compile',
      modelPath: join(MODELS, 'sender_events.malloy'),
      query: 'run: sender_events -> current_tags',
    }) + '\n',
  );
  child.stdin.write(
    JSON.stringify({id: 3, op: 'compile', model: 'source: x is', query: 'run: x'}) + '\n',
  );
  child.stdin.end();
  const code = await new Promise<number | null>((resolve, reject) => {
    child.once('error', reject);
    child.once('close', resolve);
  });
  assert.equal(code, 0);
  const replies = out
    .trim()
    .split('\n')
    .map(line => JSON.parse(line));
  assert.equal(replies.length, 3);
  assert.equal(replies[0].id, 1);
  assert.ok(replies[1].sql?.includes('sender_events'), JSON.stringify(replies[1]));
  assert.ok(replies[2].error, JSON.stringify(replies[2]));
});

test('errors come back as replies', async () => {
  const host = new Host();
  const r = await host.handle({id: 3, op: 'compile', model: 'source: x is', query: 'run: x'});
  await host.close();
  assert.ok(r.error, JSON.stringify(r));
});
