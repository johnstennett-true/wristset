import type { Client } from "./store.ts";

const HEADERS = {
  "content-type": "text/html; charset=utf-8",
  "content-security-policy": "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'",
  "referrer-policy": "no-referrer",
  "cache-control": "no-store",
};

const escape = (text: string) => text.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

const page = (status: number, body: string) =>
  new Response(
    `<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width">
<title>Connect to Wristset</title>
<style>
  :root { color-scheme: light dark; --brand: #9d2235; }
  body { font: 17px/1.45 -apple-system, system-ui, sans-serif; max-width: 26rem; margin: 12vh auto; padding: 0 1.25rem; }
  h1 { font-size: 1.6rem; line-height: 1.2; }
  label { display: block; font-weight: 600; margin-top: 1.5rem; }
  input { box-sizing: border-box; width: 100%; margin-top: .5rem; padding: .7rem; border: 1px solid #8888; border-radius: .7rem;
    font: 600 1.4rem ui-monospace, monospace; letter-spacing: .15em; text-align: center; text-transform: uppercase; }
  button { width: 100%; margin-top: .8rem; padding: .8rem; border: 0; border-radius: .7rem; font: inherit; font-weight: 600; cursor: pointer; }
  .go { background: var(--brand); color: #fff; }
  .problem { color: light-dark(#b3261e, #ff8a80); }
  small { opacity: .75; }
</style>
${body}
</html>`,
    { status, headers: HEADERS },
  );

export const errorPage = (message: string) => page(400, `<h1>Can't connect</h1><p>${escape(message)}</p>`);

export function signInPage(options: {
  client: Client;
  redirectUri: string;
  params: URLSearchParams;
  problem?: string | undefined;
}): Response {
  const { client, redirectUri, params, problem } = options;
  const { hostname, protocol } = new URL(redirectUri);
  const keep = ["response_type", "client_id", "redirect_uri", "code_challenge", "code_challenge_method", "resource", "state", "scope"];
  const hidden = keep
    .filter((name) => params.has(name))
    .map((name) => `<input type="hidden" name="${name}" value="${escape(params.get(name)!)}">`)
    .join("\n");
  const where =
    protocol === "http:"
      ? "It runs on this computer. Only continue if you just started this from an app you trust."
      : `You'll go back to <strong>${escape(hostname)}</strong>. Only continue if that's where you came from.`;
  return page(
    problem ? 400 : 200,
    `<h1>Let ${escape(client.name)} see your Wristset data?</h1>
<p>It can read what you share from the app, and can't change anything. ${where}</p>
<form method="post" action="/authorize">
${hidden}
<label for="code">Code from Wristset</label>
<small>In the app: Settings, AI Agents, Get a Code.</small>
<input id="code" name="pairing_code" autocomplete="one-time-code" autocapitalize="characters" spellcheck="false" maxlength="12" autofocus required>
${problem ? `<p class="problem" role="alert">${escape(problem)}</p>` : ""}
<button class="go">Connect</button>
<button name="action" value="cancel" formnovalidate>Cancel</button>
</form>
<p><small>To disconnect later, turn off sharing in the app. That deletes the server's copy too.</small></p>`,
  );
}
