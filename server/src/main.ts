import { createServer } from "node:http";
import { toNodeHandler } from "@modelcontextprotocol/node";
import { createApp } from "./app.ts";
import { Store } from "./store.ts";

const port = Number(process.env.PORT ?? 3000);
// Render sets RENDER_EXTERNAL_URL. Set PUBLIC_URL when the server has its own domain.
const base = (process.env.PUBLIC_URL ?? process.env.RENDER_EXTERNAL_URL ?? `http://localhost:${port}`).replace(/\/$/, "");

const store = new Store(process.env.DATABASE_PATH ?? "wristset-server.sqlite");
store.prune();
setInterval(() => store.prune(), 60 * 60_000).unref();

const app = createApp(store, base);
const handler = toNodeHandler({ fetch: (request) => app(request) }, { maxRequestBodySize: 8 * 1024 * 1024 });
const server = createServer(handler).listen(port, () => console.log(`Wristset server on ${base}`));

process.on("SIGTERM", () => {
  server.close(() => store.close());
  server.closeIdleConnections();
});
