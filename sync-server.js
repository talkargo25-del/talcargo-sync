/*
  TAL Cargo Sync Server
  Compatible with lib/services/sync_manager.dart protocol.

  Run:
    npm i ws
    node sync-server.js

  Env (optional):
    SYNC_PORT=8080
    SYNC_DATA_FILE=./sync-data.json
    SSL_KEY_PATH=./certs/server.key
    SSL_CERT_PATH=./certs/server.crt
    SSL_CA_PATH=./certs/ca.crt

  Notes:
    - If SSL_KEY_PATH + SSL_CERT_PATH are provided => WSS mode.
    - Otherwise => WS mode.
*/

const fs = require("fs");
const path = require("path");
const http = require("http");
const https = require("https");
const { WebSocketServer } = require("ws");

const PORT = Number(process.env.SYNC_PORT || 8080);
const DATA_FILE = process.env.SYNC_DATA_FILE || path.join(process.cwd(), "sync-data.json");
const SSL_KEY_PATH = process.env.SSL_KEY_PATH || "";
const SSL_CERT_PATH = process.env.SSL_CERT_PATH || "";
const SSL_CA_PATH = process.env.SSL_CA_PATH || "";

const state = loadState();
const peers = new Map(); // ws -> { deviceId, userId, projectId }

const useTls = Boolean(SSL_KEY_PATH && SSL_CERT_PATH);
const server = useTls ? createHttpsServer() : createHttpServer();
const wss = new WebSocketServer({ server, path: "/ws" });

wss.on("connection", (ws) => {
  peers.set(ws, { deviceId: "", userId: "", projectId: "default" });

  ws.on("message", (buffer) => {
    let msg;
    try {
      msg = JSON.parse(buffer.toString("utf8"));
    } catch {
      return;
    }

    if (!msg || typeof msg !== "object") return;

    if (msg.type === "hello") {
      handleHello(ws, msg);
      return;
    }

    if (msg.type === "changes") {
      handleChanges(ws, msg);
      return;
    }
  });

  ws.on("close", () => {
    peers.delete(ws);
  });
});

server.listen(PORT, () => {
  const scheme = useTls ? "wss" : "ws";
  console.log(`[sync] server started on ${scheme}://0.0.0.0:${PORT}/ws`);
});

function handleHello(ws, msg) {
  const peer = peers.get(ws);
  if (!peer) return;

  peer.deviceId = String(msg.deviceId || "");
  peer.userId = String(msg.userId || "anonymous");
  peer.projectId = String(msg.projectId || "default");
  peers.set(ws, peer);

  const project = getProject(peer.projectId);
  send(ws, {
    type: "remote_state",
    state: project.snapshot,
    serverClock: project.serverClock,
  });
}

function handleChanges(ws, msg) {
  const peer = peers.get(ws);
  if (!peer) return;

  const projectId = String(msg.projectId || peer.projectId || "default");
  const project = getProject(projectId);
  const changes = Array.isArray(msg.changes) ? msg.changes : [];

  if (changes.length === 0) {
    send(ws, { type: "ack", ackedChangeIds: [], serverClock: project.serverClock });
    return;
  }

  const acked = [];
  const acceptedForBroadcast = [];

  for (const raw of changes) {
    const ch = normalizeChange(raw, peer.deviceId);
    if (!ch) continue;

    project.serverClock += 1;
    ch.serverClock = project.serverClock;
    project.events.push(ch);
    applyChangeToSnapshot(project.snapshot, ch);

    acked.push(ch.changeId);
    acceptedForBroadcast.push(ch);
  }

  saveState();

  send(ws, {
    type: "ack",
    ackedChangeIds: acked,
    serverClock: project.serverClock,
  });

  if (acceptedForBroadcast.length > 0) {
    broadcastProject(projectId, {
      type: "remote_changes",
      changes: acceptedForBroadcast,
      serverClock: project.serverClock,
    });
  }
}

function applyChangeToSnapshot(snapshot, ch) {
  if (ch.type === "full_state" && ch.state && typeof ch.state === "object") {
    snapshot.merchants = asArray(ch.state.merchants);
    snapshot.goods = asArray(ch.state.goods);
    snapshot.travelers = asArray(ch.state.travelers);
    snapshot.receivedGoods = asArray(ch.state.receivedGoods);
    return;
  }

  const collection = String(ch.collection || "");
  const id = String(ch.id || "");
  if (!collection || !id) return;

  if (!Array.isArray(snapshot[collection])) snapshot[collection] = [];
  const target = snapshot[collection];
  const idx = target.findIndex((x) => String(x?.id) === id);

  if (ch.type === "delete") {
    if (idx >= 0) target.splice(idx, 1);
    return;
  }

  if (ch.type === "upsert" && ch.payload && typeof ch.payload === "object") {
    const next = { ...ch.payload, id };
    if (idx >= 0) {
      target[idx] = next;
    } else {
      target.push(next);
    }
  }
}

function normalizeChange(raw, fallbackDeviceId) {
  if (!raw || typeof raw !== "object") return null;
  const type = String(raw.type || "");
  if (!["upsert", "delete", "full_state"].includes(type)) return null;

  const base = {
    changeId: String(raw.changeId || `chg_${Date.now()}_${Math.random().toString(36).slice(2, 10)}`),
    type,
    deviceId: String(raw.deviceId || fallbackDeviceId || ""),
    updatedAt: Number(raw.updatedAt || Date.now()),
  };

  if (type === "full_state") {
    return {
      ...base,
      state: raw.state && typeof raw.state === "object" ? raw.state : emptySnapshot(),
    };
  }

  return {
    ...base,
    collection: String(raw.collection || ""),
    id: String(raw.id || ""),
    payload: raw.payload && typeof raw.payload === "object" ? raw.payload : undefined,
    warehouse: raw.warehouse ? String(raw.warehouse) : undefined,
  };
}

function broadcastProject(projectId, payload) {
  const message = JSON.stringify(payload);
  for (const [ws, meta] of peers.entries()) {
    if (meta.projectId !== projectId) continue;
    if (ws.readyState !== 1) continue;
    ws.send(message);
  }
}

function send(ws, payload) {
  if (ws.readyState !== 1) return;
  ws.send(JSON.stringify(payload));
}

function getProject(projectId) {
  if (!state.projects[projectId]) {
    state.projects[projectId] = {
      serverClock: 0,
      snapshot: emptySnapshot(),
      events: [],
    };
  }
  return state.projects[projectId];
}

function emptySnapshot() {
  return {
    merchants: [],
    goods: [],
    travelers: [],
    receivedGoods: [],
  };
}

function asArray(value) {
  return Array.isArray(value) ? value : [];
}

function loadState() {
  try {
    if (!fs.existsSync(DATA_FILE)) return { projects: {} };
    const parsed = JSON.parse(fs.readFileSync(DATA_FILE, "utf8"));
    if (!parsed || typeof parsed !== "object") return { projects: {} };
    if (!parsed.projects || typeof parsed.projects !== "object") return { projects: {} };
    return parsed;
  } catch {
    return { projects: {} };
  }
}

function saveState() {
  try {
    fs.writeFileSync(DATA_FILE, JSON.stringify(state, null, 2), "utf8");
  } catch (err) {
    console.error("[sync] failed to persist data:", err?.message || err);
  }
}

function createHttpServer() {
  return http.createServer((req, res) => {
    if (req.url === "/health") {
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(JSON.stringify({ ok: true, tls: false }));
      return;
    }
    res.writeHead(404);
    res.end("Not found");
  });
}

function createHttpsServer() {
  try {
    const options = {
      key: fs.readFileSync(SSL_KEY_PATH, "utf8"),
      cert: fs.readFileSync(SSL_CERT_PATH, "utf8"),
    };
    if (SSL_CA_PATH) {
      options.ca = fs.readFileSync(SSL_CA_PATH, "utf8");
    }
    return https.createServer(options, (req, res) => {
      if (req.url === "/health") {
        res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
        res.end(JSON.stringify({ ok: true, tls: true }));
        return;
      }
      res.writeHead(404);
      res.end("Not found");
    });
  } catch (err) {
    console.error("[sync] failed to read TLS files. Falling back to HTTP.");
    console.error("[sync] reason:", err?.message || err);
    return createHttpServer();
  }
}
