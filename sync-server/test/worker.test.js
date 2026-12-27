// node --test sync-server/test: the server on a database in memory, with made-up records.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import test from "node:test";
import worker from "../public/_worker.js";

// D1's calls over node's SQLite.
function d1() {
  const db = new DatabaseSync(":memory:");
  db.exec(readFileSync(new URL("../schema.sql", import.meta.url), "utf8"));
  const statement = (sql, args = []) => ({
    bind: (...values) => statement(sql, values),
    rows: () => db.prepare(sql).all(...args),
    async all() { return { results: this.rows() }; },
    async first() { return this.rows()[0] ?? null; },
    async run() { return this.all(); },
  });
  return {
    sql: db,
    prepare: (sql) => statement(sql),
    async batch(all) {
      db.exec("BEGIN");
      try {
        const results = all.map((one) => ({ results: one.rows() }));
        db.exec("COMMIT");
        return results;
      } catch (error) {
        db.exec("ROLLBACK");
        throw error;
      }
    },
  };
}

async function server() {
  const DB = d1();
  const call = async (method, path, { token, body } = {}) => {
    const response = await worker.fetch(new Request(`https://sync.test${path}`, {
      method, body: body && JSON.stringify(body), headers: token ? { authorization: `Bearer ${token}` } : {},
    }), { DB });
    return { status: response.status, ...(await response.json()) };
  };
  DB.sql.prepare("INSERT INTO codes (code_hash, expires_at) VALUES (?, ?)").run(createHash("sha256").update("FIRSTCDE").digest("hex"), Date.now() + 60_000);
  const mac = (await call("POST", "/v1/pair", { body: { code: "first-cde", name: "Mac" } })).token;
  const { code } = await call("POST", "/v1/codes", { token: mac });
  const tv = (await call("POST", "/v1/pair", { body: { code, name: "Apple TV" } })).token;
  const sync = async (token, after, changes = [], account = "7") => {
    const got = await call("POST", "/v1/sync", { token, body: { account, after, changes } });
    // Which device a change is from has a check of its own.
    return { ...got, from: got.changes?.map((one) => one.device), changes: got.changes?.map(({ device, ...one }) => one) };
  };
  return { DB, call, mac, tv, sync };
}

const viewing = (id, stamp, position) => ({ kind: "viewing", id, stamp, data: { titleId: "1", position } });

test("a change on one device reaches the other", async () => {
  const { call, mac, tv, sync } = await server();
  const sent = await sync(mac, 0, [viewing("a", 10, 100.5)]);
  assert.equal(sent.cursor, 1);
  const got = await sync(tv, 0);
  assert.deepEqual(got.changes, [viewing("a", 10, 100.5)]);
  assert.deepEqual((await sync(tv, got.cursor)).changes, []);
  const { devices } = await call("GET", "/v1/devices", { token: mac });
  assert.deepEqual(got.from, [devices[0].id]);
});

test("the later change stands, in whatever order they come", async () => {
  const { mac, tv, sync } = await server();
  await sync(tv, 0, [viewing("a", 20, 200)]);
  const late = await sync(mac, 0, [viewing("a", 15, 150)]);
  assert.deepEqual(late.changes, [viewing("a", 20, 200)], "the one that lost hears of the other at once");
  await sync(mac, late.cursor, [viewing("a", 21, 210)]);
  assert.deepEqual((await sync(tv, late.cursor)).changes, [viewing("a", 21, 210)]);
});

test("taken back", async () => {
  const { mac, tv, sync } = await server();
  await sync(mac, 0, [{ kind: "edit", id: "1|", stamp: 1, data: { madeAt: 1 } }]);
  await sync(mac, 0, [{ kind: "edit", id: "1|", stamp: 2, data: null }]);
  assert.deepEqual((await sync(tv, 0)).changes, [{ kind: "edit", id: "1|", stamp: 2, data: null }]);
});

test("accounts don't mix", async () => {
  const { mac, tv, sync } = await server();
  await sync(mac, 0, [viewing("a", 1, 1)], "7");
  assert.deepEqual((await sync(tv, 0, [], "8")).changes, []);
});

test("thousands come in pages, none twice or missed", async () => {
  const { mac, tv, sync } = await server();
  for (let start = 0; start < 1000; start += 200) {
    await sync(mac, 0, Array.from({ length: 200 }, (_, n) => viewing(`v${start + n}`, 1, n)));
  }
  const ids = [];
  let after = 0;
  for (let more = true; more;) {
    const page = await sync(tv, after);
    ids.push(...page.changes.map((one) => one.id));
    ({ more, cursor: after } = page);
  }
  assert.equal(ids.length, 1000);
  assert.equal(new Set(ids).size, 1000);
});

test("only a connected device gets in", async () => {
  const { call, mac, tv, sync } = await server();
  assert.equal((await sync(undefined, 0)).status, 401);
  assert.equal((await sync("x".repeat(43), 0)).status, 401);
  assert.equal((await call("GET", "/v1/devices")).status, 401);
  const { devices } = await call("GET", "/v1/devices", { token: mac });
  assert.deepEqual(devices.map((one) => [one.name, one.isThis]), [["Mac", true], ["Apple TV", false]]);
  await call("DELETE", `/v1/devices/${devices[1].id}`, { token: mac });
  assert.equal((await sync(tv, 0)).status, 401);
});

test("a code: once, for ten minutes, ten tries", async () => {
  const { DB, call, mac } = await server();
  const pair = (code) => call("POST", "/v1/pair", { body: { code, name: "X" } });
  const { code } = await call("POST", "/v1/codes", { token: mac });
  assert.equal((await pair(code)).status, 200);
  assert.equal((await pair(code)).status, 403, "used");
  const old = (await call("POST", "/v1/codes", { token: mac })).code;
  DB.sql.exec("UPDATE codes SET expires_at = 1");
  assert.equal((await pair(old)).status, 403, "too late");
  const guessed = (await call("POST", "/v1/codes", { token: mac })).code;
  for (let n = 0; n < 10; n += 1) await pair("WRONG");
  assert.equal((await pair(guessed)).status, 403, "guessed at");
});

test("tokens and codes aren't kept as they are", async () => {
  const { DB, call, mac } = await server();
  const { code } = await call("POST", "/v1/codes", { token: mac });
  const all = JSON.stringify([DB.sql.prepare("SELECT * FROM devices").all(), DB.sql.prepare("SELECT * FROM codes").all()]);
  assert.ok(!all.includes(mac) && !all.includes(code));
});

test("what makes no sense is refused, and nothing of it is kept", async () => {
  const { DB, mac, sync } = await server();
  for (const wrong of [{ ...viewing("a", 1, 1), stamp: 1.5 }, { ...viewing("a", 1, 1), kind: "DROP" }, { ...viewing("", 1, 1) }, { ...viewing("a", 1, 1), data: "x" }, null]) {
    assert.equal((await sync(mac, 0, [viewing("ok", 1, 1), wrong])).status, 400);
  }
  assert.equal((await sync(mac, 0, [], "7 OR 1")).status, 400);
  assert.equal((await sync(mac, -1)).status, 400);
  assert.equal(DB.sql.prepare("SELECT count(*) AS n FROM records").get().n, 0);
});
