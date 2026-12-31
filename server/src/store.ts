import { createHash, randomBytes, randomInt, randomUUID } from "node:crypto";
import { DatabaseSync } from "node:sqlite";
import type { Export } from "./export.ts";

const MINUTE = 60_000;
const DAY = 24 * 60 * MINUTE;
export const CODE_LIFETIME = 10 * MINUTE;
export const ACCESS_LIFETIME = 60 * MINUTE;
const GRANT_LIFETIME = MINUTE;
const REFRESH_LIFETIME = 90 * DAY;
/** A copy the phone has stopped updating is deleted, for people who removed the app without turning sharing off. */
const IDLE_LIFETIME = 180 * DAY;

// No 0/O, 1/I/L or U, so a code is easy to read off a phone.
const CODE_LETTERS = "23456789ABCDEFGHJKMNPQRSTVWXYZ";
const CODE_LENGTH = 8;

export interface Client {
  id: string;
  name: string;
  redirectUris: string[];
}

export interface Grant {
  clientId: string;
  personId: string;
  redirectUri: string;
  challenge: string;
}

export interface Tokens {
  access: string;
  refresh: string;
}

const secret = () => randomBytes(32).toString("base64url");
/** Tokens and codes are stored only as hashes, so a leaked database can't be used to sign in. */
const hash = (value: string) => createHash("sha256").update(value).digest("base64url");

/** Everything the server keeps. One file; the phone holds the original and can always send it again. */
export class Store {
  readonly #db: DatabaseSync;
  readonly #now: () => number;

  constructor(path: string, now: () => number = Date.now) {
    this.#now = now;
    this.#db = new DatabaseSync(path);
    this.#db.exec(`
      PRAGMA foreign_keys = ON;
      PRAGMA journal_mode = WAL;
      PRAGMA secure_delete = ON;
      CREATE TABLE IF NOT EXISTS people (
        id TEXT PRIMARY KEY, token TEXT NOT NULL UNIQUE, data TEXT, updated_at INTEGER NOT NULL) STRICT;
      CREATE TABLE IF NOT EXISTS codes (
        code TEXT PRIMARY KEY, person_id TEXT NOT NULL UNIQUE REFERENCES people(id) ON DELETE CASCADE,
        expires_at INTEGER NOT NULL) STRICT;
      CREATE TABLE IF NOT EXISTS clients (
        id TEXT PRIMARY KEY, name TEXT NOT NULL, redirect_uris TEXT NOT NULL, created_at INTEGER NOT NULL) STRICT;
      CREATE TABLE IF NOT EXISTS grants (
        code TEXT PRIMARY KEY, client_id TEXT NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
        person_id TEXT NOT NULL REFERENCES people(id) ON DELETE CASCADE,
        redirect_uri TEXT NOT NULL, challenge TEXT NOT NULL, expires_at INTEGER NOT NULL) STRICT;
      CREATE TABLE IF NOT EXISTS connections (
        id TEXT PRIMARY KEY, client_id TEXT NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
        person_id TEXT NOT NULL REFERENCES people(id) ON DELETE CASCADE) STRICT;
      CREATE TABLE IF NOT EXISTS tokens (
        token TEXT PRIMARY KEY, connection_id TEXT NOT NULL REFERENCES connections(id) ON DELETE CASCADE,
        kind TEXT NOT NULL, used INTEGER NOT NULL DEFAULT 0, expires_at INTEGER NOT NULL) STRICT;
      CREATE INDEX IF NOT EXISTS tokens_connection ON tokens(connection_id);
    `);
  }

  close(): void {
    this.#db.close();
  }

  // MARK: The phone

  /** Returns the phone's own token. No name, email or password is involved. */
  addPerson(): string {
    const token = secret();
    this.#db.prepare("INSERT INTO people VALUES (?, ?, NULL, ?)").run(randomUUID(), hash(token), this.#now());
    return token;
  }

  personForPhone(token: string): string | undefined {
    const row = this.#db.prepare("SELECT id FROM people WHERE token = ?").get(hash(token));
    return row?.id as string | undefined;
  }

  saveData(personId: string, data: Export): void {
    this.#db
      .prepare("UPDATE people SET data = ?, updated_at = ? WHERE id = ?")
      .run(JSON.stringify(data), this.#now(), personId);
  }

  data(personId: string): Export | undefined {
    const row = this.#db.prepare("SELECT data FROM people WHERE id = ?").get(personId);
    return row?.data ? (JSON.parse(row.data as string) as Export) : undefined;
  }

  /** Deletes the copy and disconnects every agent. */
  deletePerson(personId: string): void {
    this.#db.prepare("DELETE FROM people WHERE id = ?").run(personId);
    this.#db.exec("PRAGMA wal_checkpoint(TRUNCATE)");
  }

  /** A one-time code the person types on the sign-in page. A new code replaces the last one. */
  addCode(personId: string): string {
    const code = Array.from({ length: CODE_LENGTH }, () => CODE_LETTERS[randomInt(CODE_LETTERS.length)]).join("");
    this.#db
      .prepare("INSERT OR REPLACE INTO codes VALUES (?, ?, ?)")
      .run(hash(code), personId, this.#now() + CODE_LIFETIME);
    return code;
  }

  /** The person a code belongs to. Each code works once. */
  useCode(typed: string): string | undefined {
    const code = typed.toUpperCase().replace(/[^0-9A-Z]/g, "");
    const row = this.#db
      .prepare("DELETE FROM codes WHERE code = ? RETURNING person_id, expires_at")
      .get(hash(code));
    return row && (row.expires_at as number) > this.#now() ? (row.person_id as string) : undefined;
  }

  // MARK: Agents

  addClient(name: string, redirectUris: string[]): Client {
    const client = { id: randomUUID(), name, redirectUris };
    this.#db
      .prepare("INSERT INTO clients VALUES (?, ?, ?, ?)")
      .run(client.id, name, JSON.stringify(redirectUris), this.#now());
    return client;
  }

  client(id: string): Client | undefined {
    const row = this.#db.prepare("SELECT name, redirect_uris FROM clients WHERE id = ?").get(id);
    return row && { id, name: row.name as string, redirectUris: JSON.parse(row.redirect_uris as string) as string[] };
  }

  addGrant(grant: Grant): string {
    const code = secret();
    this.#db
      .prepare("INSERT INTO grants VALUES (?, ?, ?, ?, ?, ?)")
      .run(hash(code), grant.clientId, grant.personId, grant.redirectUri, grant.challenge, this.#now() + GRANT_LIFETIME);
    return code;
  }

  useGrant(code: string): Grant | undefined {
    const row = this.#db.prepare("DELETE FROM grants WHERE code = ? RETURNING *").get(hash(code));
    if (!row || (row.expires_at as number) <= this.#now()) return undefined;
    return {
      clientId: row.client_id as string,
      personId: row.person_id as string,
      redirectUri: row.redirect_uri as string,
      challenge: row.challenge as string,
    };
  }

  connect(clientId: string, personId: string): Tokens {
    const id = randomUUID();
    this.#db.prepare("INSERT INTO connections VALUES (?, ?, ?)").run(id, clientId, personId);
    return this.#issue(id);
  }

  /** Swaps a refresh token for new tokens. Using one twice means it leaked, so that connection ends. */
  refresh(token: string, clientId: string): Tokens | undefined {
    const row = this.#db
      .prepare(
        `SELECT t.connection_id, t.used, t.expires_at FROM tokens t JOIN connections c ON c.id = t.connection_id
         WHERE t.token = ? AND t.kind = 'refresh' AND c.client_id = ?`,
      )
      .get(hash(token), clientId);
    if (!row || (row.expires_at as number) <= this.#now()) return undefined;
    const connection = row.connection_id as string;
    if (row.used) {
      this.#db.prepare("DELETE FROM connections WHERE id = ?").run(connection);
      return undefined;
    }
    this.#db.prepare("UPDATE tokens SET used = 1 WHERE token = ?").run(hash(token));
    this.#db.prepare("DELETE FROM tokens WHERE connection_id = ? AND kind = 'access'").run(connection);
    return this.#issue(connection);
  }

  #issue(connectionId: string): Tokens {
    const tokens = { access: secret(), refresh: secret() };
    const insert = this.#db.prepare("INSERT INTO tokens VALUES (?, ?, ?, 0, ?)");
    insert.run(hash(tokens.access), connectionId, "access", this.#now() + ACCESS_LIFETIME);
    insert.run(hash(tokens.refresh), connectionId, "refresh", this.#now() + REFRESH_LIFETIME);
    return tokens;
  }

  /** Whose data an agent's token opens. */
  personForAgent(token: string): { personId: string; clientId: string } | undefined {
    const row = this.#db
      .prepare(
        `SELECT c.person_id, c.client_id, t.expires_at FROM tokens t JOIN connections c ON c.id = t.connection_id
         WHERE t.token = ? AND t.kind = 'access'`,
      )
      .get(hash(token));
    if (!row || (row.expires_at as number) <= this.#now()) return undefined;
    return { personId: row.person_id as string, clientId: row.client_id as string };
  }

  /** Removes whatever has expired. Run now and then. */
  prune(): void {
    const now = this.#now();
    this.#db.prepare("DELETE FROM codes WHERE expires_at <= ?").run(now);
    this.#db.prepare("DELETE FROM grants WHERE expires_at <= ?").run(now);
    this.#db.prepare("DELETE FROM tokens WHERE expires_at <= ?").run(now);
    this.#db.exec("DELETE FROM connections WHERE id NOT IN (SELECT connection_id FROM tokens)");
    // Agents register before the person has signed in, so give a new one a day.
    this.#db
      .prepare("DELETE FROM clients WHERE created_at <= ? AND id NOT IN (SELECT client_id FROM connections)")
      .run(now - DAY);
    this.#db
      .prepare("DELETE FROM people WHERE updated_at <= ? OR (data IS NULL AND updated_at <= ?)")
      .run(now - IDLE_LIFETIME, now - DAY);
  }
}
