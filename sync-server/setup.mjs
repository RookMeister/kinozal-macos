// npm run setup: puts the server into your own Cloudflare account and shows a code for the first device.
// Safe to run again: it updates the server, keeps the history and shows a new code.
import { spawnSync } from "node:child_process";
import { createHash, randomInt } from "node:crypto";
import { writeFileSync } from "node:fs";

const DATABASE = "kinozal-history";
const HOURS = 24;
process.chdir(import.meta.dirname);

const pick = (alphabet, count) => Array.from({ length: count }, () => alphabet[randomInt(alphabet.length)]).join("");

function wrangler(args, { quiet = true, canFail = false } = {}) {
  const run = spawnSync("npx", ["--yes", "wrangler@4", ...args], { encoding: "utf8", stdio: ["inherit", quiet ? "pipe" : "inherit", quiet ? "pipe" : "inherit"] });
  if (run.status !== 0 && !canFail) {
    console.error(`\nНе получилось: wrangler ${args.slice(0, 3).join(" ")}\n${run.stderr ?? ""}${run.stdout ?? ""}`);
    process.exit(1);
  }
  return run;
}

// Wrangler may say something before the JSON.
const list = (args) => {
  const text = wrangler([...args, "--json"]).stdout;
  return JSON.parse(text.slice(text.search(/^\s*\[/m)));
};

console.log("1/4 Вход в Cloudflare. Если вы ещё не вошли, откроется браузер. Когда разрешите доступ, вкладку можно закрыть, даже если последняя страница не открылась.");
if (wrangler(["whoami", "--json"], { canFail: true }).status !== 0) wrangler(["login"], { quiet: false });

console.log("2/4 База для истории.");
const find = () => list(["d1", "list"]).find((one) => one.name === DATABASE);
let database = find();
if (!database) {
  wrangler(["d1", "create", DATABASE]);
  database = find();
}

console.log("3/4 Сервер.");
const named = list(["pages", "project", "list"]).map((one) => one["Project Name"] ?? one.name).find((name) => /^kz-[a-z2-9]{5}$/.test(name));
const name = named ?? `kz-${pick("abcdefghjkmnpqrstuvwxyz23456789", 5)}`;
// Yours alone, and not for the repository: see .gitignore.
writeFileSync("wrangler.json", JSON.stringify({
  name, pages_build_output_dir: "public", compatibility_date: "2026-12-01",
  d1_databases: [{ binding: "DB", database_name: DATABASE, database_id: database.uuid }],
}, null, 2));
wrangler(["d1", "execute", DATABASE, "--remote", "--yes", "--file", "schema.sql"]);
if (!named) wrangler(["pages", "project", "create", name, "--production-branch", "main"]);
wrangler(["pages", "deploy", "--branch", "main", "--commit-dirty=true"]);

console.log("4/4 Код для первого устройства.");
const code = pick("23456789ABCDEFGHJKMNPQRSTUVWXYZ", 8);
const hash = createHash("sha256").update(code).digest("hex");
wrangler(["d1", "execute", DATABASE, "--remote", "--yes", "--command", `DELETE FROM codes; INSERT INTO codes (code_hash, expires_at) VALUES ('${hash}', ${Date.now() + HOURS * 3600_000})`]);

console.log(`
Готово. В КиноЗале откройте «Настройки» › «Устройства» и введите:
  Адрес сервера  ${name}.pages.dev
  Код            ${code.slice(0, 4)}-${code.slice(4)}
Код действует сутки и один раз. Остальным устройствам код покажет уже подключённое.`);
