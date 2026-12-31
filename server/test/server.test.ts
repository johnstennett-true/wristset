import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { after, before, beforeEach, test } from "node:test";
import { Client, StreamableHTTPClientTransport, UnauthorizedError, type OAuthClientProvider } from "@modelcontextprotocol/client";
import { toNodeHandler } from "@modelcontextprotocol/node";
import { createApp } from "../src/app.ts";
import { Store } from "../src/store.ts";

const sample = JSON.parse(readFileSync(new URL("export.json", import.meta.url), "utf8"));
const CALLBACK = "https://agent.example/callback";
const VERIFIER = "v".repeat(43);
const CHALLENGE = createHash("sha256").update(VERIFIER).digest("base64url");
const MINUTE = 60_000;
const DAY = 24 * 60 * MINUTE;

let server: Server;
let base: string;
let store: Store;
let now: number;
let app: ReturnType<typeof createApp>;

before(async () => {
  server = createServer(toNodeHandler({ fetch: (request) => app(request) }));
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});
after(() => server.close());
beforeEach(() => {
  now = Date.parse("2026-12-30T18:00:00Z");
  store = new Store(":memory:", () => now);
  app = createApp(store, base);
});

// MARK: Helpers

const phone = (method: string, path: string, token: string, body?: unknown) =>
  fetch(base + path, {
    method,
    headers: { authorization: `Bearer ${token}` },
    ...(body !== undefined && { body: JSON.stringify(body) }),
  });

async function newPhone(data: unknown = sample) {
  const { token } = (await (await fetch(`${base}/phone`, { method: "POST" })).json()) as { token: string };
  assert.equal((await phone("PUT", "/phone/data", token, data)).status, 204);
  return token;
}

const getCode = async (token: string) =>
  ((await (await phone("POST", "/phone/code", token)).json()) as { code: string }).code;

async function registerAgent(redirect = CALLBACK) {
  const response = await fetch(`${base}/register`, {
    method: "POST",
    body: JSON.stringify({ client_name: "Test <b>Agent</b>", redirect_uris: [redirect] }),
  });
  assert.equal(response.status, 201);
  return ((await response.json()) as { client_id: string }).client_id;
}

const authorizeParams = (clientId: string, extra: Record<string, string> = {}) =>
  new URLSearchParams({
    response_type: "code",
    client_id: clientId,
    redirect_uri: CALLBACK,
    code_challenge: CHALLENGE,
    code_challenge_method: "S256",
    resource: `${base}/mcp`,
    state: "abc",
    ...extra,
  });

const submit = (params: URLSearchParams) =>
  fetch(`${base}/authorize`, { method: "POST", body: params, redirect: "manual" });

const requestToken = (params: Record<string, string>) =>
  fetch(`${base}/token`, { method: "POST", body: new URLSearchParams(params) });

async function grantFor(phoneToken: string, clientId: string) {
  const response = await submit(authorizeParams(clientId, { pairing_code: await getCode(phoneToken) }));
  assert.equal(response.status, 303);
  return new URL(response.headers.get("location")!).searchParams.get("code")!;
}

const exchange = (clientId: string, code: string, extra: Record<string, string> = {}) =>
  requestToken({
    grant_type: "authorization_code", client_id: clientId, code, redirect_uri: CALLBACK, code_verifier: VERIFIER, ...extra,
  });

type TokenBody = { access_token: string; refresh_token: string };

async function signIn(phoneToken: string) {
  const clientId = await registerAgent();
  const response = await exchange(clientId, await grantFor(phoneToken, clientId));
  assert.equal(response.status, 200);
  return { clientId, ...((await response.json()) as TokenBody) };
}

const mcpStatus = async (accessToken: string) =>
  (await fetch(`${base}/mcp`, {
    method: "POST",
    headers: {
      authorization: `Bearer ${accessToken}`, "content-type": "application/json",
      accept: "application/json, text/event-stream",
    },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/list" }),
  })).status;

async function connect(accessToken: string) {
  const client = new Client({ name: "test", version: "1" });
  await client.connect(
    new StreamableHTTPClientTransport(new URL(`${base}/mcp`), {
      requestInit: { headers: { authorization: `Bearer ${accessToken}` } },
    }),
  );
  return client;
}

async function call(accessToken: string, name: string, args: Record<string, unknown> = {}) {
  const client = await connect(accessToken);
  const result = await client.callTool({ name, arguments: args });
  await client.close();
  const text = (result.content as { text: string }[])[0]!.text;
  return result.isError ? { error: text } : JSON.parse(text);
}

// MARK: Sign-in

test("a real MCP client discovers the sign-in, registers, signs in and reads", async () => {
  const phoneToken = await newPhone();
  let saved: Record<string, any> = {};
  let signInUrl: URL | undefined;
  const provider: OAuthClientProvider = {
    redirectUrl: CALLBACK,
    clientMetadata: { client_name: "Real client", redirect_uris: [CALLBACK] },
    clientInformation: () => saved.client,
    saveClientInformation: (client) => void (saved.client = client),
    tokens: () => saved.tokens,
    saveTokens: (tokens) => void (saved.tokens = tokens),
    redirectToAuthorization: (url) => void (signInUrl = url),
    saveCodeVerifier: (verifier) => void (saved.verifier = verifier),
    codeVerifier: () => saved.verifier,
  };
  const url = new URL(`${base}/mcp`);
  const first = new StreamableHTTPClientTransport(url, { authProvider: provider });
  await assert.rejects(new Client({ name: "real", version: "1" }).connect(first), UnauthorizedError);

  const page = await fetch(signInUrl!);
  assert.equal(page.status, 200);
  assert.match(await page.text(), /Let Real client see your Wristset data\?/);

  const params = new URLSearchParams(signInUrl!.search);
  params.set("pairing_code", await getCode(phoneToken));
  const back = new URL((await submit(params)).headers.get("location")!);
  assert.equal(back.searchParams.get("iss"), base);
  await first.finishAuth(back.searchParams);

  const client = new Client({ name: "real", version: "1" });
  await client.connect(new StreamableHTTPClientTransport(url, { authProvider: provider }));
  const { tools } = await client.listTools();
  assert.deepEqual(
    tools.map((t) => t.name),
    ["get_overview", "list_workouts", "get_exercise_history", "get_plan", "get_body_weight", "get_nutrition"],
  );
  assert.ok(tools.every((t) => t.annotations?.readOnlyHint));
  await client.close();
});

test("each person's agent sees only that person's data", async () => {
  const other = structuredClone(sample);
  other.workouts = [{ ...sample.workouts[1], name: "Someone else's" }];
  const mine = await signIn(await newPhone());
  const theirs = await signIn(await newPhone(other));
  assert.equal((await call(mine.access_token, "list_workouts")).matching, 2);
  const seen = await call(theirs.access_token, "list_workouts");
  assert.deepEqual(seen.workouts.map((w: { name: string }) => w.name), ["Someone else's"]);
});

test("without a valid token there is no data, only a pointer to the sign-in", async () => {
  const response = await fetch(`${base}/mcp`, { method: "POST", body: "{}" });
  assert.equal(response.status, 401);
  assert.equal(
    response.headers.get("www-authenticate"),
    `Bearer resource_metadata="${base}/.well-known/oauth-protected-resource/mcp"`,
  );
  const phoneToken = await newPhone();
  assert.equal(await mcpStatus(phoneToken), 401, "a phone's token isn't an agent's");
  const { access_token } = await signIn(phoneToken);
  assert.equal((await phone("DELETE", "/phone", access_token)).status, 401, "an agent's token isn't a phone's");
});

test("a code works once, for ten minutes, and typed loosely", async () => {
  const phoneToken = await newPhone();
  const clientId = await registerAgent();
  const code = await getCode(phoneToken);
  const typed = `${code.slice(0, 4).toLowerCase()}-${code.slice(4)} `;
  assert.equal((await submit(authorizeParams(clientId, { pairing_code: typed }))).status, 303);
  assert.equal((await submit(authorizeParams(clientId, { pairing_code: code }))).status, 400);

  const late = await getCode(phoneToken);
  now += 10 * MINUTE;
  assert.equal((await submit(authorizeParams(clientId, { pairing_code: late }))).status, 400);

  const replaced = await getCode(phoneToken);
  await getCode(phoneToken);
  assert.equal((await submit(authorizeParams(clientId, { pairing_code: replaced }))).status, 400);
});

test("guessing codes is slowed down", async () => {
  const clientId = await registerAgent();
  const statuses = [];
  for (let i = 0; i < 31; i++) statuses.push((await submit(authorizeParams(clientId, { pairing_code: "WRONG" }))).status);
  assert.equal(statuses[29], 400);
  assert.equal(statuses[30], 429);
});

test("never redirects to an address the agent didn't register", async () => {
  const clientId = await registerAgent();
  for (const redirect_uri of ["https://evil.example/", `${CALLBACK}/x`, "javascript:alert(1)", ""]) {
    const response = await fetch(`${base}/authorize?${authorizeParams(clientId, { redirect_uri })}`, { redirect: "manual" });
    assert.equal(response.status, 400);
    assert.equal(response.headers.get("location"), null);
  }
  for (const uri of ["http://evil.example/", "javascript:alert(1)", "wristset://x"]) {
    const response = await fetch(`${base}/register`, { method: "POST", body: JSON.stringify({ redirect_uris: [uri] }) });
    assert.equal(response.status, 400);
  }
});

test("a loopback agent may use any port", async () => {
  const clientId = await registerAgent("http://localhost/callback");
  const ask = (redirect_uri: string) => fetch(`${base}/authorize?${authorizeParams(clientId, { redirect_uri })}`);
  const page = await ask("http://localhost:3118/callback");
  assert.equal(page.status, 200);
  assert.match(await page.text(), /runs on this computer/);
  assert.equal((await ask("http://localhost:3118/other")).status, 400);
});

test("the page escapes what the agent says about itself", async () => {
  const response = await fetch(`${base}/authorize?${authorizeParams(await registerAgent(), { state: '"><script>' })}`);
  const html = await response.text();
  assert.ok(!html.includes("<b>Agent") && !html.includes("<script>"));
  assert.match(html, /agent\.example/);
  assert.match(response.headers.get("content-security-policy")!, /frame-ancestors 'none'/);
});

test("a request without PKCE, or for another server, goes back as an error", async () => {
  const clientId = await registerAgent();
  for (const [bad, error] of [
    [{ code_challenge_method: "plain" }, "invalid_request"],
    [{ resource: "https://other.example/mcp" }, "invalid_target"],
    [{ action: "cancel" }, "access_denied"],
  ] as const) {
    const back = new URL((await submit(authorizeParams(clientId, bad))).headers.get("location")!);
    assert.equal(back.searchParams.get("error"), error);
    assert.equal(back.searchParams.get("state"), "abc");
  }
});

test("a sign-in needs the right verifier, agent and address, and works once", async () => {
  const phoneToken = await newPhone();
  const clientId = await registerAgent();
  const mistakes: Record<string, string>[] = [
    { code_verifier: "w".repeat(43) },
    { client_id: await registerAgent() },
    { redirect_uri: "https://agent.example/other" },
  ];
  for (const wrong of mistakes) {
    const response = await exchange(clientId, await grantFor(phoneToken, clientId), wrong);
    assert.deepEqual([response.status, ((await response.json()) as { error: string }).error], [400, "invalid_grant"]);
  }
  const code = await grantFor(phoneToken, clientId);
  assert.equal((await exchange(clientId, code)).status, 200);
  assert.equal((await exchange(clientId, code)).status, 400);
});

test("tokens expire and refresh, and reusing a refresh token ends the connection", async () => {
  const first = await signIn(await newPhone());
  now += 60 * MINUTE;
  assert.equal(await mcpStatus(first.access_token), 401);

  const refresh = (refresh_token: string) =>
    requestToken({ grant_type: "refresh_token", client_id: first.clientId, refresh_token });
  const second = (await (await refresh(first.refresh_token)).json()) as TokenBody;
  assert.equal(await mcpStatus(second.access_token), 200);

  const reused = await refresh(first.refresh_token);
  assert.equal(((await reused.json()) as { error: string }).error, "invalid_grant");
  assert.equal(await mcpStatus(second.access_token), 401);
  assert.equal((await refresh(second.refresh_token)).status, 400);
});

// MARK: The phone

test("turning sharing off deletes the copy and disconnects agents", async () => {
  const phoneToken = await newPhone();
  const { access_token, refresh_token, clientId } = await signIn(phoneToken);
  assert.equal((await phone("DELETE", "/phone", phoneToken)).status, 204);
  assert.equal(await mcpStatus(access_token), 401);
  assert.equal((await requestToken({ grant_type: "refresh_token", client_id: clientId, refresh_token })).status, 400);
  assert.equal((await phone("PUT", "/phone/data", phoneToken, sample)).status, 401);
});

test("refuses data that isn't a Wristset export, and keeps the last good copy", async () => {
  const phoneToken = await newPhone();
  const { access_token } = await signIn(phoneToken);
  for (const bad of [{}, { ...sample, wristsetExport: 2 }, { ...sample, timeZone: "Mars/Olympus" }]) {
    assert.equal((await phone("PUT", "/phone/data", phoneToken, bad)).status, 400);
  }
  assert.equal((await call(access_token, "get_overview")).workouts, 2);
});

test("an abandoned copy is deleted after 180 days, an updated one isn't", async () => {
  const kept = await newPhone();
  const abandoned = await newPhone();
  now += 100 * DAY;
  await phone("PUT", "/phone/data", kept, sample);
  now += 100 * DAY;
  store.prune();
  assert.equal((await phone("POST", "/phone/code", kept)).status, 200);
  assert.equal((await phone("POST", "/phone/code", abandoned)).status, 401);
});

test("pruning leaves a working connection alone", async () => {
  const phoneToken = await newPhone();
  const { clientId, refresh_token } = await signIn(phoneToken);
  now += 5 * DAY;
  store.prune();
  assert.equal((await requestToken({ grant_type: "refresh_token", client_id: clientId, refresh_token })).status, 200);
});

// MARK: Tools

test("get_overview", async () => {
  const { access_token } = await signIn(await newPhone());
  assert.deepEqual(await call(access_token, "get_overview"), {
    asOf: "2026-12-30T18:00:00Z",
    unit: "lb",
    timeZone: "America/Chicago",
    streakDays: { current: 3, best: 12 },
    workouts: 2,
    firstWorkout: "2026-12-26",
    lastWorkout: "2026-12-29", // 9:30 PM in Chicago
    exercises: ["Back Squat", "Bench Press", "Push-Up"],
    goals: [
      { kind: "lift", name: "Bench Press", target: 220.5, current: 187.4, unit: "lb" },
      { kind: "custom", name: "Run", target: 10, current: 4, unit: "km" },
      { kind: "protein", name: "Daily Protein", target: 150, current: 40 },
    ],
    sharesFoodAndBodyWeight: true,
  });
});

test("list_workouts filters by local date and by exercise", async () => {
  const { access_token } = await signIn(await newPhone());
  const evening = await call(access_token, "list_workouts", { from: "2026-12-29", to: "2026-12-29" });
  assert.deepEqual(evening.workouts, [
    {
      date: "2026-12-29", name: "Push Day", minutes: 45, volume: 1444,
      exercises: [
        { exercise: "Bench Press", sets: [{ reps: 5, weight: 176.4 }, { reps: 3, weight: 187.4 }] },
        { exercise: "Push-Up", sets: [{ reps: 20, weight: 0 }] },
      ],
    },
  ]);
  assert.equal((await call(access_token, "list_workouts", { exercise: "back squats" })).matching, 1);
  assert.equal((await call(access_token, "list_workouts", { limit: 1 })).workouts.length, 1);
  assert.match((await call(access_token, "list_workouts", { from: "yesterday" })).error, /from/);
});

test("get_exercise_history", async () => {
  const { access_token } = await signIn(await newPhone());
  const bench = await call(access_token, "get_exercise_history", { exercise: "bench press" });
  assert.deepEqual(bench.allTime, {
    heaviest: { reps: 3, weight: 187.4, date: "2026-12-29" },
    estimatedOneRepMax: { weight: 216.4, date: "2026-12-26" },
  });
  assert.deepEqual(bench.workouts.map((w: { date: string }) => w.date), ["2026-12-29", "2026-12-26"]);
  assert.match((await call(access_token, "get_exercise_history", { exercise: "Curl" })).note, /get_overview/);
});

test("get_plan", async () => {
  const { access_token } = await signIn(await newPhone());
  const plan = await call(access_token, "get_plan");
  assert.equal(plan.week.Tuesday, "Push Day");
  assert.equal(plan.week.Monday, "Rest");
  assert.deepEqual(plan.templates[0].exercises, [{ name: "Bench Press", sets: 4, reps: 6, weight: 176.4 }]);
});

test("food and body weight show only when shared", async () => {
  const { access_token } = await signIn(await newPhone());
  const food = await call(access_token, "get_nutrition", { includeFoods: true });
  assert.deepEqual(food.days.map((d: any) => [d.date, d.calories, d.foods[0].name]), [
    ["2026-12-30", 140, "Eggs"],
    ["2026-12-29", 200, "Rice"],
  ]);
  assert.deepEqual((await call(access_token, "get_body_weight")).weighIns, [{ date: "2026-12-29", weight: 168 }]);

  const { food: _, weighIns: __, ...workoutsOnly } = sample;
  const other = await signIn(await newPhone(workoutsOnly));
  assert.equal((await call(other.access_token, "get_nutrition")).shared, false);
  assert.equal((await call(other.access_token, "get_body_weight")).shared, false);
});

test("before the first upload the tools say so", async () => {
  const { token } = (await (await fetch(`${base}/phone`, { method: "POST" })).json()) as { token: string };
  const { access_token } = await signIn(token);
  assert.match((await call(access_token, "get_overview")).error, /Open Wristset/);
});
