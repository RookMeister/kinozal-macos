// The sync server: keeps the history's records and hands each device what the others changed. See ../README.md.

const CODE_LIFETIME = 10 * 60 * 1000;
const CODE_TRIES = 10;
const PAGE = 200;
const MAX_BODY = 1_000_000;
const ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"; // no 0/O, 1/I/L

class Refusal extends Error {
  constructor(status, error) {
    super(error);
    this.status = status;
  }
}

export default {
  async fetch(request, env) {
    try {
      return answer(200, await route(request, env.DB, new URL(request.url).pathname));
    } catch (error) {
      if (error instanceof Refusal) return answer(error.status, { error: error.message });
      console.error(error);
      return answer(500, { error: "server" });
    }
  },
};

function answer(status, body) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", "x-content-type-options": "nosniff" },
  });
}

async function route(request, db, path) {
  const now = Date.now();
  const at = `${request.method} ${path}`;
  if (at === "POST /v1/pair") return pair(db, await body(request), now);

  const device = await signedIn(request, db);
  if (now - device.seen_at > 3600_000) await db.prepare("UPDATE devices SET seen_at = ? WHERE id = ?").bind(now, device.id).run();

  if (at === "POST /v1/sync") return sync(db, device, await body(request));
  if (at === "POST /v1/codes") return newCode(db, now);
  if (at === "GET /v1/devices") {
    const { results } = await db.prepare("SELECT id, name, created_at AS createdAt, seen_at AS seenAt FROM devices ORDER BY created_at").all();
    return { devices: results.map((one) => ({ ...one, isThis: one.id === device.id })) };
  }
  const gone = at.match(/^DELETE \/v1\/devices\/([0-9a-f-]{36})$/);
  if (gone) {
    await db.prepare("DELETE FROM devices WHERE id = ?").bind(gone[1]).run();
    return {};
  }
  throw new Refusal(404, "not_found");
}

async function body(request) {
  const text = await request.text();
  if (text.length > MAX_BODY) throw new Refusal(413, "too_large");
  try {
    const value = JSON.parse(text);
    if (value && typeof value === "object" && !Array.isArray(value)) return value;
  } catch {}
  throw new Refusal(400, "bad_request");
}

// Devices

async function signedIn(request, db) {
  const token = request.headers.get("authorization")?.match(/^Bearer ([\w-]{43})$/)?.[1];
  const device = token && (await db.prepare("SELECT id, seen_at FROM devices WHERE token_hash = ?").bind(await hash(token)).first());
  if (!device) throw new Refusal(401, "unauthorized");
  return device;
}

async function newCode(db, now) {
  const code = [...randomBelow(ALPHABET.length, 8)].map((n) => ALPHABET[n]).join("");
  // One at a time: a new one takes the place of the last.
  await db.batch([
    db.prepare("DELETE FROM codes"),
    db.prepare("INSERT INTO codes (code_hash, expires_at) VALUES (?, ?)").bind(await hash(code), now + CODE_LIFETIME),
  ]);
  return { code, expiresAt: now + CODE_LIFETIME };
}

async function pair(db, { code, name }, now) {
  if (typeof code !== "string" || typeof name !== "string" || !name.trim()) throw new Refusal(400, "bad_request");
  const codeHash = await hash(code.toUpperCase().replace(/[^A-Z0-9]/g, ""));
  // Taken in one step, so a code can't serve two devices.
  const taken = await db.prepare("DELETE FROM codes WHERE code_hash = ? AND expires_at > ? AND tries < ? RETURNING code_hash").bind(codeHash, now, CODE_TRIES).first();
  if (!taken) {
    // Guessing: ten wrong ones, and the code is no good. With no code waiting nothing is written.
    await db.prepare("UPDATE codes SET tries = tries + 1 WHERE tries < ? AND expires_at > ?").bind(CODE_TRIES, now).run();
    throw new Refusal(403, "bad_code");
  }
  const token = base64url(crypto.getRandomValues(new Uint8Array(32)));
  const id = crypto.randomUUID();
  await db.prepare("INSERT INTO devices (id, name, token_hash, created_at, seen_at) VALUES (?, ?, ?, ?, ?)").bind(id, name.trim().slice(0, 60), await hash(token), now, now).run();
  return { deviceId: id, token };
}

// Records

async function sync(db, device, { account, after = 0, changes = [] }) {
  if (typeof account !== "string" || !/^[\w-]{1,64}$/.test(account)) throw new Refusal(400, "bad_account");
  if (!Number.isSafeInteger(after) || after < 0) throw new Refusal(400, "bad_request");
  if (!Array.isArray(changes) || changes.length > PAGE || !changes.every(isRecord)) throw new Refusal(400, "bad_changes");

  const read = [
    db.prepare("SELECT epoch, revision FROM meta"),
    db.prepare("SELECT kind, id, stamp, data, device, revision FROM records WHERE account = ? AND revision > ? ORDER BY revision LIMIT ?").bind(account, after, PAGE + 1),
  ];
  // One transaction: the numbers go up in the order the changes can be read in.
  const write = changes.length === 0 ? [] : [
    db.prepare("UPDATE meta SET revision = revision + ?").bind(changes.length),
    db.prepare(`
      INSERT INTO records (account, kind, id, stamp, data, device, revision)
      SELECT ?1, value ->> 'kind', value ->> 'id', value ->> 'stamp', value ->> 'data', ?2, (SELECT revision FROM meta) - ?3 + 1 + key
      FROM json_each(?4) WHERE true
      ON CONFLICT (account, kind, id) DO UPDATE SET
        stamp = excluded.stamp, data = excluded.data, device = excluded.device, revision = excluded.revision
      WHERE excluded.stamp > records.stamp
    `).bind(account, device.id, changes.length, JSON.stringify(changes.map((one) => ({ ...one, data: one.data === null ? null : JSON.stringify(one.data) })))),
  ];
  const [meta, records] = (await db.batch([...write, ...read])).slice(-2).map((one) => one.results);
  const page = records.slice(0, PAGE);
  return {
    epoch: meta[0].epoch,
    cursor: page.at(-1)?.revision ?? after,
    more: records.length > PAGE,
    changes: page.map(({ kind, id, stamp, data, device: by }) => ({ kind, id, stamp, device: by, data: data === null ? null : JSON.parse(data) })),
  };
}

function isRecord(one) {
  return one && /^[a-z]{1,16}$/.test(one.kind) && typeof one.id === "string" && one.id.length > 0 && one.id.length <= 500
    && Number.isSafeInteger(one.stamp) && one.stamp >= 0
    && (one.data === null || (typeof one.data === "object" && !Array.isArray(one.data)));
}

// Secrets

async function hash(text) {
  const bytes = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
  return [...bytes].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

function base64url(bytes) {
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function* randomBelow(limit, count) {
  while (count > 0) {
    const [byte] = crypto.getRandomValues(new Uint8Array(1));
    if (byte >= 256 - (256 % limit)) continue;
    count -= 1;
    yield byte % limit;
  }
}
