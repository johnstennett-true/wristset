import { createMcpHandler } from "@modelcontextprotocol/server";
import { Export } from "./export.ts";
import { authorize, metadata, register, token } from "./oauth.ts";
import { CODE_LIFETIME, type Store } from "./store.ts";
import { wristsetServer } from "./tools.ts";

const bearer = (request: Request) => request.headers.get("authorization")?.match(/^Bearer (.+)$/i)?.[1] ?? "";
const empty = (status: number, headers?: Record<string, string>) => new Response(null, { status, headers });

/** Allows `max` calls a minute for each key. Enough for one small server; it resets on restart. */
function limiter(max: number) {
  let counts = new Map<string, number>();
  setInterval(() => (counts = new Map()), 60_000).unref();
  return (key: string) => {
    const count = (counts.get(key) ?? 0) + 1;
    counts.set(key, count);
    return count <= max;
  };
}

/** The whole server as one function from request to response. `base` is its public address. */
export function createApp(store: Store, base: string): (request: Request) => Promise<Response> {
  const about = metadata(base);
  const allow = limiter(30);
  const mcp = createMcpHandler((context) => {
    const personId = context.authInfo?.extra?.personId as string;
    return wristsetServer(() => store.data(personId));
  });

  async function agent(request: Request): Promise<Response> {
    const token = bearer(request);
    const who = store.personForAgent(token);
    if (!who) {
      const error = token ? ', error="invalid_token"' : "";
      return empty(401, {
        "www-authenticate": `Bearer resource_metadata="${base}/.well-known/oauth-protected-resource/mcp"${error}`,
      });
    }
    return mcp.fetch(request, {
      authInfo: { token, clientId: who.clientId, scopes: ["wristset.read"], extra: { personId: who.personId } },
    });
  }

  async function phone(request: Request, route: string): Promise<Response> {
    const personId = store.personForPhone(bearer(request));
    if (!personId) return empty(401);
    switch (route) {
      case "PUT /phone/data": {
        const data = Export.safeParse(await request.json().catch(() => undefined));
        if (!data.success) return Response.json({ error: data.error.issues[0]?.message }, { status: 400 });
        store.saveData(personId, data.data);
        return empty(204);
      }
      case "POST /phone/code":
        return Response.json({ code: store.addCode(personId), expiresInSeconds: CODE_LIFETIME / 1000 });
      case "DELETE /phone":
        store.deletePerson(personId);
        return empty(204);
      default:
        return empty(404);
    }
  }

  return async (request) => {
    const { pathname } = new URL(request.url);
    const route = `${request.method} ${pathname}`;

    // Anyone can call these, and each one stores something or guesses at a code.
    if (["POST /phone", "POST /register", "POST /authorize"].includes(route)) {
      const address = request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ?? "";
      if (!allow(`${route} ${address}`)) return empty(429, { "retry-after": "60" });
    }

    switch (route) {
      case "GET /health":
        return new Response("ok");
      case "GET /.well-known/oauth-protected-resource":
      case "GET /.well-known/oauth-protected-resource/mcp":
        return Response.json(about.resource);
      case "GET /.well-known/oauth-authorization-server":
        return Response.json(about.server);
      case "POST /register":
        return register(request, store);
      case "GET /authorize":
      case "POST /authorize":
        return authorize(request, base, store);
      case "POST /token":
        return token(request, base, store);
      case "POST /phone":
        return Response.json({ token: store.addPerson() }, { status: 201 });
    }
    if (pathname === "/mcp") return agent(request);
    if (pathname.startsWith("/phone")) return phone(request, route);
    return empty(404);
  };
}
