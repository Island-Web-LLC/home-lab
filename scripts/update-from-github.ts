// Runs inside Komodo every 5 minutes, as the Action "update-from-github".
// Checks each change merged on GitHub. An app that passes is locked to that exact commit, then started.
// Its schedule runs the locked copy, so a refused merge never runs: the last approved version stays.
// Set up by scripts/load-app-map.sh --automatic. A merge can't change this copy: rerun that to update it.
// Never write two opening square brackets together here: Komodo would read them as a secret's name.
const REPO = "Island-Web-LLC/home-lab", GIT = `https://github.com/${REPO}`, MEMORY = "HOME_LAB_DEPLOYED";
const ALERTER = "slack-alerts", SECRETS = ["SLACK_WEBHOOK"], CHECK = ARGS.check === true;
const RESERVED = ["periphery", "komodo"]; // Komodo's own containers
const REGISTRY = { registry_provider: "ghcr.io", registry_account: "islandwebllc-arch" }; // Komodo logs in, so lab images can stay private
const STACK_KEYS = ["server", "repo", "run_directory", "file_paths", "ignore_services", "environment"];
const SCHEDULE_KEYS = ["schedule_format", "schedule", "schedule_timezone", "schedule_alert", "schedule_enabled", "stage"];
const SERVICE_KEYS = ["image", "command", "restart", "init", "mem_limit", "read_only", "cap_drop", "security_opt",
  "user", "environment", "ports", "volumes", "tmpfs", "depends_on", "profiles"];
// At most twice an hour: second 0, one or two minutes, hours, every day, then ? or weekday names.
const TIMES = /^0 [0-5]?\d(,[0-5]?\d)? (\*|(1?\d|2[0-3])(,(1?\d|2[0-3]))*) \* \* (\?|(MON|TUE|WED|THU|FRI|SAT|SUN)([,-](MON|TUE|WED|THU|FRI|SAT|SUN))*)$/;
const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);
const extra = (o, allowed) => Object.keys(o).filter((k) => !allowed.includes(k));
const stable = (v) => JSON.stringify(v, (_, x) => isObject(x) ? Object.fromEntries(Object.entries(x).sort()) : x);
const same = (a, b) => stable(a) === stable(b);
const NOT_STARTED = "failed to start. It won't be tried again until its files or settings change";
const why = (e) => clean(e?.message ?? e?.result?.error ?? "unknown error");
const clean = (t) => String(t).replace(/[^\w .,:;()'"\/-]/g, "?").slice(0, 300);

// What the app map may contain. Returns the problems found.
function checkMap(map) {
  const bad = extra(map, ["server", "stack", "procedure"]).map((k) => `"${k}" isn't allowed`);
  const stacks = map.stack ?? [], schedules = map.procedure ?? [];
  if (!Array.isArray(stacks) || !Array.isArray(schedules) || !(stacks.length || map.server?.length)) return [...bad, "it has no readable list of apps"];
  const names = [...stacks, ...schedules].map((r) => r?.name);
  if (new Set(names).size !== names.length) bad.push("a name is used twice");
  for (const s of stacks) {
    const c = s?.config, no = (why) => bad.push(`${s?.name}: ${why}`);
    if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(s?.name ?? "") || RESERVED.includes(s.name) || !isObject(c)) { no("bad name or no settings"); continue; }
    for (const k of [...extra(s, ["name", "config"]), ...extra(c, STACK_KEYS)]) no(`setting "${k}" isn't allowed`);
    if (!/^air-\d+$/.test(c.server ?? "")) no("it must run on an Air");
    if (c.repo !== REPO || c.run_directory !== `apps/${s.name}` || !same(c.file_paths, ["compose.yaml"])) no("it must run compose.yaml from its own folder in this repo");
    if (!same(c.ignore_services ?? [], []) && !same(c.ignore_services, [s.name])) no("ignore_services may only name the app itself");
    for (const line of String(c.environment ?? "").split("\n").map((l) => l.trim()).filter(Boolean))
      if (!SECRETS.some((n) => line.replace(/\s/g, "") === `${n}=[` + `[${n}]]`)) no("environment may only pass on listed secrets, one per line");
  }
  for (const p of schedules) {
    const app = String(p?.name ?? "").replace(/-schedule$/, ""), c = p?.config, no = (why) => bad.push(`${p?.name}: ${why}`);
    if (p?.name !== `${app}-schedule` || !stacks.some((s) => s?.name === app) || !isObject(c)) { no("it must be named after an app in the map"); continue; }
    for (const k of [...extra(p, ["name", "config"]), ...extra(c, SCHEDULE_KEYS)]) no(`setting "${k}" isn't allowed`);
    if (c.schedule_format !== "Cron" || !TIMES.test(c.schedule ?? "") || c.schedule_timezone !== "Pacific/Honolulu")
      no("it needs Cron times, at most twice an hour, in Pacific/Honolulu");
    const run = { type: "RunStackService", params: { stack: app, service: app, no_tty: true, no_deps: true } };
    if (!same(c.stage, [{ name: "Run", executions: [{ execution: run }] }])) no("it may only run its own app, written as in the template");
  }
  return bad;
}

// What an app's folder may contain. `files` is Git's own list, which shows links for what they are.
function checkApp(app, scheduled, files, text) {
  const bad = files.some((f) => !/^100(644|755) blob /.test(f)) ? ["links to other files aren't allowed"] : [];
  if (files.some((f) => /\/\.env[^\/]*$/i.test(f))) bad.push(".env files aren't allowed"); // Docker would read its settings
  let data;
  try { data = YAML.parse(text); } catch { return [...bad, "compose.yaml can't be read"]; }
  if (!isObject(data) || !isObject(data.services)) return [...bad, "compose.yaml has no services"];
  bad.push(...extra(data, ["services"]).map((k) => `"${k}" isn't allowed in compose.yaml`));
  const isJob = (s) => s?.restart === "no" && same(s.profiles, ["scheduled"]);
  if (scheduled && !isJob(data.services[app])) bad.push(`it has a schedule, so its service ${app} needs restart: "no" and profiles: scheduled`);
  for (const [name, s] of Object.entries(data.services)) {
    const no = (why) => bad.push(`${name}: ${why}`);
    if (!isObject(s)) { no("can't be read"); continue; }
    for (const k of extra(s, SERVICE_KEYS)) no(`"${k}" isn't allowed`);
    if (s.security_opt && !same(s.security_opt, ["no-new-privileges:true"])) no("security_opt isn't allowed");
    if (!isJob(s) && (s.restart !== "unless-stopped" || s.profiles)) no('needs restart: unless-stopped, or restart: "no" with profiles: scheduled');
    for (const p of s.ports ?? []) if (!/^127\.0\.0\.1:8\d{3}:\d+$/.test(p) || p.includes(":8443:")) no("ports must look like 127.0.0.1:8XXX:PORT");
    for (const v of s.volumes ?? []) {
      const ownFile = /^\.\/\w[\w.\/-]*:\/[^:]*:ro$/.test(v) && !v.includes("..");
      if (!ownFile && !new RegExp(`^/srv/data/${app}:/[^:]*(:ro)?$`).test(v)) no(`folders must be ./FILE:PATH:ro or /srv/data/${app}:PATH`);
    }
  }
  return bad;
}

async function git(...args) {
  const r = await new Deno.Command("git", { args, env: { GIT_TERMINAL_PROMPT: "0" }, signal: AbortSignal.timeout(120_000) }).output();
  if (!r.success) throw new Error(`git ${args.find((a) => /^[a-z-]+$/.test(a))} failed`);
  return new TextDecoder().decode(r.stdout);
}
async function run(type, params) {
  const update = await komodo.execute_and_poll(type, params, { timeout_ms: 20 * 60_000 });
  if (!update.success) throw new Error(`${type} failed at: ${update.logs.filter((l) => !l.success).map((l) => l.stage).join(", ")}`);
}
async function put(type, name, config) {
  const exists = (await komodo.read(`List${type}s`, {})).some((r) => r.name === name);
  await (exists ? komodo.write(`Update${type}`, { id: name, config }) : komodo.write(`Create${type}`, { name, config }));
}
async function scheduleOff(app) {
  const name = `${app}-schedule`;
  if ((await komodo.read("ListProcedures", {})).some((p) => p.name === name)) await put("Procedure", name, { schedule_enabled: false });
}

// Applies one commit. Fills in `problems` (what's wrong, by name) and `news`. Returns true if it's worth trying again.
async function apply(commit, dir, memory, problems, news, save) {
  const show = (path) => git("-C", dir, "show", `${commit}:${path}`);
  let map, bad, again = false;
  try { map = TOML.parse(await show("machines/apps.toml")); bad = checkMap(map); } catch { bad = ["it can't be read"]; }
  if (bad.length) {
    Object.assign(problems, memory.problems, { "app map": `refused, so nothing changed: ${bad.map(clean).join("; ")}` });
    return false;
  }
  const servers = await komodo.read("ListServers", {});
  for (const { name: app, config } of map.stack ?? []) {
    try { // One app's trouble never stops the others from being checked.
      const schedule = (map.procedure ?? []).find((p) => p.name === `${app}-schedule`)?.config;
      const files = (await git("-C", dir, "ls-tree", "-r", commit, `apps/${app}/`)).split("\n").filter(Boolean);
      const refused = files.some((f) => f.endsWith(`\tapps/${app}/compose.yaml`))
        ? checkApp(app, Boolean(schedule), files, await show(`apps/${app}/compose.yaml`)) : ["compose.yaml is missing"];
      if (refused.length) { problems[app] = `refused, so its last approved version stays: ${refused.map(clean).join("; ")}`; continue; }

      const server = servers.find((s) => s.name === config.server), online = server?.info.state === "Ok";
      const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(JSON.stringify([config, files])));
      const version = [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");
      const last = memory.apps[app], changed = ![version, `failed ${version}`].includes(last);
      if (CHECK) {
        news.push(`${app}: ${changed ? `would be started or updated on ${config.server} (${online ? "connected" : "NOT connected"})` : "no change"}`);
        if (schedule) news.push(`${app}: ${schedule.schedule_enabled === false ? "schedule off" : `runs at "${schedule.schedule}" Hawaii time (second minute hour ...)`}`);
        continue;
      }
      if (!server) { problems[app] = `waiting for ${config.server}, which isn't in Komodo yet`; again = true; continue; }
      if (changed) {
        memory.apps[app] ??= "";
        await save();
        await put("Stack", app, { server_id: server.id, repo: REPO, branch: "main", commit, run_directory: config.run_directory,
          file_paths: config.file_paths, ignore_services: config.ignore_services ?? [], environment: config.environment ?? "", ...REGISTRY });
      }
      if (schedule) await put("Procedure", `${app}-schedule`, { schedule_format: "Cron", schedule: schedule.schedule, schedule_timezone: "Pacific/Honolulu",
        schedule_alert: false, failure_alert: true, schedule_enabled: schedule.schedule_enabled !== false, stages: schedule.stage });
      else await scheduleOff(app);
      if (last === `failed ${version}`) { problems[app] = NOT_STARTED; continue; }
      if (changed && !online) { problems[app] = `waiting for ${config.server} to connect`; again = true; continue; }
      if (changed) { // Each version is started once, whatever its containers do afterwards.
        memory.apps[app] = `failed ${version}`; // Stays if this stops halfway, so it's never started twice.
        await save();
        try { await run("DeployStack", { stack: app, force_recreate: true }); }
        catch (e) { console.log(app, why(e)); problems[app] = NOT_STARTED; continue; }
        memory.apps[app] = version;
        await save();
        news.push(`${app}: started or updated on ${config.server}`);
      }
    } catch (e) { console.log(app, why(e)); problems[app] = "couldn't be updated, still trying"; again = true; }
  }
  const names = (map.stack ?? []).map((s) => s.name);
  for (const app of Object.keys(memory.apps).filter((a) => !names.includes(a))) {
    if (CHECK) { news.push(`${app}: would be stopped`); continue; }
    try {
      await scheduleOff(app);
      if (memory.apps[app]) await run("StopStack", { stack: app, services: [] });
      delete memory.apps[app];
      await save();
      news.push(`${app}: stopped, because it was removed from the app map. Its saved data was kept`);
    } catch (e) { console.log(app, why(e)); problems[app] = "was removed, but couldn't be stopped yet, still trying"; again = true; }
  }
  return again;
}

// What was done before. If it's lost or damaged, start fresh: each app is started once more, which is harmless.
async function recall() {
  let value = "";
  try { value = (await komodo.read("GetVariable", { name: MEMORY })).value; } catch (e) {
    if (e?.status !== 404) throw e;
    if (!CHECK) await komodo.write("CreateVariable", { name: MEMORY, value: "", description: "What update-from-github has started", is_secret: false });
  }
  try { const m = JSON.parse(value); if (isObject(m.apps) && isObject(m.problems)) return m; } catch { /* fresh */ }
  return { commit: "", apps: {}, problems: {}, trouble: 0, again: false };
}

if ((await komodo.read("GetActionActionState", { action: "update-from-github" })).running > 1) return console.log("The last run is still going.");
const memory = await recall(), problems = {}, news = [];
if (CHECK) memory.problems = {}; // so every problem is shown
const save = async () => { if (!CHECK) await komodo.write("UpdateVariableValue", { name: MEMORY, value: JSON.stringify(memory) }); };
let dir, commit = "";
try {
  commit = (await git("ls-remote", GIT, "refs/heads/main")).slice(0, 40);
  if (!/^[0-9a-f]{40}$/.test(commit)) throw new Error("GitHub gave no commit");
  if (commit === memory.commit && !memory.again && !CHECK) {
    if (!memory.trouble) return console.log("Nothing new.");
    Object.assign(problems, memory.problems);
    delete problems["automatic updates"];
  } else {
    dir = await Deno.makeTempDir();
    await git("clone", "--quiet", "--bare", "--depth", "1", "--branch", "main", GIT, dir);
    commit = (await git("-C", dir, "rev-parse", "HEAD")).trim();
    memory.again = await apply(commit, dir, memory, problems, news, save);
    memory.commit = commit;
  }
  memory.trouble = 0;
} catch (e) { // GitHub being down for a moment isn't worth a message. Three tries in a row is.
  if (CHECK) throw e;
  console.log(why(e));
  for (const [k, v] of Object.entries(memory.problems)) problems[k] ??= v;
  memory.trouble = Math.min((memory.trouble ?? 0) + 1, 3);
  if (memory.trouble === 3) problems["automatic updates"] = "can't read GitHub, still trying";
} finally { if (dir) await Deno.remove(dir, { recursive: true }); }

// Slack hears about each problem once when it starts and once when it clears. Saved first, so nothing repeats.
const isNew = Object.entries(problems).filter(([k, v]) => memory.problems[k] !== v).map(([k, v]) => `PROBLEM, ${k}: ${v}`);
const lines = [...isNew, ...news, ...Object.keys(memory.problems).filter((k) => !(k in problems)).map((k) => `Cleared: ${k}`)];
memory.problems = problems;
await save();
for (const line of lines) console.log(line);
if (CHECK && isNew.length) throw new Error("Fix the problems above first.");
if (lines.length && !CHECK) {
  const sent = await komodo.execute_and_poll("SendAlert", { level: isNew.length ? "WARNING" : "OK",
    message: `Home lab ${commit.slice(0, 7)}`, details: lines.join("\n"), alerters: [ALERTER] });
  if (!sent.success) console.log("Couldn't send that to Slack.");
}
