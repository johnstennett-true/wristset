import { createHash } from "node:crypto";
import { z } from "zod";
import { signInPage, errorPage } from "./pages.ts";
import { ACCESS_LIFETIME, type Client, type Store } from "./store.ts";

// The sign-in agents use: OAuth 2.1 with PKCE and dynamic client registration, as Claude's connector docs ask for.
// There are no accounts. A person proves whose data it is by typing the one-time code shown in the app.

const SCOPE = "wristset.read";
const NO_STORE = { "cache-control": "no-store" };

const oauthError = (error: string, description: string, status = 400) =>
  Response.json({ error, error_description: description }, { status, headers: NO_STORE });

export function metadata(base: string) {
  return {
    resource: {
      resource: `${base}/mcp`,
      resource_name: "Wristset",
      authorization_servers: [base],
      scopes_supported: [SCOPE],
      bearer_methods_supported: ["header"],
    },
    server: {
      issuer: base,
      authorization_endpoint: `${base}/authorize`,
      token_endpoint: `${base}/token`,
      registration_endpoint: `${base}/register`,
      scopes_supported: [SCOPE],
      response_types_supported: ["code"],
      grant_types_supported: ["authorization_code", "refresh_token"],
      token_endpoint_auth_methods_supported: ["none"],
      code_challenge_methods_supported: ["S256"],
      authorization_response_iss_parameter_supported: true,
    },
  };
}

// MARK: Registration

const isLoopback = (url: URL) => url.protocol === "http:" && ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);

function isAllowedRedirect(value: string): boolean {
  if (!URL.canParse(value)) return false;
  const url = new URL(value);
  return !url.hash && !url.username && (url.protocol === "https:" || isLoopback(url));
}

const Registration = z.object({
  client_name: z.string().trim().min(1).max(100).default("An agent"),
  redirect_uris: z.array(z.string().max(2000).refine(isAllowedRedirect)).min(1).max(10),
});

export async function register(request: Request, store: Store): Promise<Response> {
  const body = Registration.safeParse(await request.json().catch(() => undefined));
  if (!body.success) {
    return oauthError("invalid_redirect_uri", "Send client_name and https or loopback redirect_uris.");
  }
  const client = store.addClient(body.data.client_name, body.data.redirect_uris);
  return Response.json(
    {
      client_id: client.id,
      client_name: client.name,
      redirect_uris: client.redirectUris,
      grant_types: ["authorization_code", "refresh_token"],
      response_types: ["code"],
      token_endpoint_auth_method: "none",
    },
    { status: 201, headers: NO_STORE },
  );
}

/** Exact match, except that a loopback address may use any port (RFC 8252). */
function isRegistered(client: Client, redirectUri: string): boolean {
  if (client.redirectUris.includes(redirectUri)) return true;
  if (!isAllowedRedirect(redirectUri)) return false;
  const url = new URL(redirectUri);
  if (!isLoopback(url)) return false;
  url.port = "";
  return client.redirectUris.some((registered) => {
    const other = new URL(registered);
    other.port = "";
    return other.href === url.href;
  });
}

// MARK: Signing in

const Authorization = z.object({
  response_type: z.literal("code"),
  code_challenge: z.string().regex(/^[\w-]{43}$/),
  code_challenge_method: z.literal("S256"),
  resource: z.string().optional(),
  state: z.string().optional(),
});

/** GET shows the page that asks for the code. POST checks the code and sends the person back to the agent. */
export async function authorize(request: Request, base: string, store: Store): Promise<Response> {
  const params =
    request.method === "POST" ? new URLSearchParams(await request.text()) : new URL(request.url).searchParams;

  // Until these two check out there is nowhere safe to redirect to.
  const client = store.client(params.get("client_id") ?? "");
  const redirectUri = params.get("redirect_uri") ?? "";
  if (!client || !isRegistered(client, redirectUri)) {
    return errorPage("This sign-in link isn't valid. Remove Wristset from your agent and add it again.");
  }

  const goBack = (answer: Record<string, string>) => {
    const url = new URL(redirectUri);
    const state = params.get("state");
    for (const [name, value] of Object.entries({ ...answer, ...(state !== null && { state }), iss: base })) {
      url.searchParams.set(name, value);
    }
    return new Response(null, { status: 303, headers: { location: url.href, ...NO_STORE } });
  };

  const asked = Authorization.safeParse(Object.fromEntries(params));
  if (!asked.success) return goBack({ error: "invalid_request" });
  if (asked.data.resource && !isThisServer(asked.data.resource, base)) return goBack({ error: "invalid_target" });

  const page = (problem?: string) => signInPage({ client, redirectUri, params, problem });
  if (request.method !== "POST") return page();
  if (params.get("action") === "cancel") return goBack({ error: "access_denied" });

  const personId = store.useCode(params.get("pairing_code") ?? "");
  if (!personId) return page("That code didn't work. Codes last 10 minutes and work once, so get a new one in Wristset.");
  return goBack({
    code: store.addGrant({ clientId: client.id, personId, redirectUri, challenge: asked.data.code_challenge }),
  });
}

const isThisServer = (resource: string, base: string) => [base, `${base}/mcp`].includes(resource.replace(/\/$/, ""));

// MARK: Tokens

export async function token(request: Request, base: string, store: Store): Promise<Response> {
  const params = new URLSearchParams(await request.text());
  const get = (name: string) => params.get(name) ?? "";
  const resource = params.get("resource");
  if (resource && !isThisServer(resource, base)) return oauthError("invalid_target", "Unknown resource.");
  if (!store.client(get("client_id"))) return oauthError("invalid_client", "Unknown client. Register again.", 401);

  let tokens;
  switch (get("grant_type")) {
    case "authorization_code": {
      const grant = store.useGrant(get("code"));
      const challenge = createHash("sha256").update(get("code_verifier")).digest("base64url");
      if (
        grant &&
        grant.clientId === get("client_id") &&
        grant.redirectUri === get("redirect_uri") &&
        grant.challenge === challenge
      ) {
        tokens = store.connect(grant.clientId, grant.personId);
      }
      break;
    }
    case "refresh_token":
      tokens = store.refresh(get("refresh_token"), get("client_id"));
      break;
    default:
      return oauthError("unsupported_grant_type", "Use authorization_code or refresh_token.");
  }
  if (!tokens) return oauthError("invalid_grant", "Expired, already used or not valid. Sign in again.");
  return Response.json(
    {
      access_token: tokens.access,
      token_type: "Bearer",
      expires_in: ACCESS_LIFETIME / 1000,
      refresh_token: tokens.refresh,
      scope: SCOPE,
    },
    { headers: NO_STORE },
  );
}
