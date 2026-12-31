# Wristset server

Lets Claude, or any other agent that supports [MCP](https://modelcontextprotocol.io), read the Wristset data a person
chooses to share. Agents can only read.

Wristset keeps its data on the iPhone, where an agent can't reach it. So a person who turns on **Settings → AI Agents**
has the app send a copy here, and keep it up to date. It is off by default, and turning it off deletes the copy and
disconnects every agent.

## Connecting an agent

1. In Wristset, open **Settings → AI Agents** and turn on **Share with AI Agents**.
2. Add the address shown there (`https://<host>/mcp`) to the agent. In Claude that is **Customize → Connectors → Add
   custom connector**. On a Team or Enterprise plan an owner adds it once for the organization, under
   **Organization settings → Connectors**.
3. The agent opens a sign-in page. Tap **Get a Code** in Wristset and type the code there.

## What an agent can read

| Tool | Returns |
| --- | --- |
| `get_overview` | Totals, streak, goals and the names of all exercises logged |
| `list_workouts` | Past workouts with every set, by date or exercise |
| `get_exercise_history` | Heaviest set, estimated one-rep max and volume over time for one exercise |
| `get_plan` | Templates and the weekly schedule |
| `get_body_weight` | Weigh-ins, only if the person shares food and body weight |
| `get_nutrition` | Daily calories and macros, only if the person shares food and body weight |

Heart rate and Apple Health data never leave the phone.

## Privacy and security

- There are no accounts, names or emails. A phone is known by a random token, and an agent gets in only with a one-time
  code from that phone. Each agent's token opens one person's data.
- Sign-in is OAuth 2.1 with PKCE, dynamic client registration and rotating refresh tokens. Codes last 10 minutes.
- Tokens and codes are stored as hashes. The shared data itself is not encrypted by this server, so whoever runs it can
  read it.
- A copy the phone hasn't updated for 180 days is deleted.
- Before this goes to App Store users, the privacy policy and the App Store privacy details have to say that health and
  fitness data is collected, where it is kept and how to delete it (App Review Guidelines
  [5.1.1 to 5.1.3](https://developer.apple.com/app-store/review/guidelines/#data-collection-and-storage)).

## Running it

Needs Node 22.18 or a later 22. There is no build step.

```bash
npm ci
npm start        # http://localhost:3000
npm test
npm run typecheck
```

| Variable | |
| --- | --- |
| `PUBLIC_URL` | The address people use, for example `https://agents.example.com`. On Render the service's own address is used if this is left out. |
| `DATABASE_PATH` | The SQLite file. Defaults to `wristset-server.sqlite`. |
| `PORT` | Defaults to 3000. |

## Going live

1. In Render, create a Blueprint from this repository. It reads [`render.yaml`](../render.yaml): one Starter web service
   with a 1 GB disk. The free plan won't do, because it has no disk and sleeps.
2. Put the service's host name in `AGENT_SERVER_HOST` in [`Config/Wristset.xcconfig`](../Config/Wristset.xcconfig) and
   release a build. Until then the app hides the feature.

If the server's file is ever lost, no workouts are: the phones still have them. People turn sharing on again and
reconnect their agents.

## The phone's side

`Wristset/AgentAccess.swift` calls these. All but the first need `Authorization: Bearer <the phone's token>`.

| Request | |
| --- | --- |
| `POST /phone` | Starts sharing. Returns the phone's token. |
| `PUT /phone/data` | Replaces the copy. The format is in [`src/export.ts`](src/export.ts), and the app's tests and these share [`test/export.json`](test/export.json). |
| `POST /phone/code` | Returns a one-time code for connecting an agent. |
| `DELETE /phone` | Deletes the copy and disconnects every agent. |
