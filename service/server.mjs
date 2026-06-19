// server.mjs — servicio MCP de Avanade (se despliega en Azure Container Apps).
//
// IP 100% server-side: el MCP NUNCA sirve el texto de las skills. Las skills
// (las "recetas" Bolt de metodologia y stack) viven SOLO en Azure AI Foundry y
// las consumen los agentes de Foundry via toolbox. El MCP unicamente DELEGA la
// TAREA al agente joya (Responses API / A2A) y devuelve el TRABAJO terminado;
// la definicion/receta nunca sale de Foundry ni llega al contexto del cliente.
//
// Puerta de entrada: JWT RS256 emitido por Keycloak, validado contra su JWKS.
// Sin dependencias externas (node:http/crypto/fs + fetch).

import "./telemetry.mjs"; // PRIMERO: instrumenta http+fetch para trazas en App Insights.
import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { verifyJwt } from "./jwt.mjs";
import { audit } from "./audit.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PORT = process.env.PORT || 8300;

// Config (en Azure llegan como env vars / Key Vault refs).
const CFG = {
  jwksUrl: process.env.JWKS_URL || "http://127.0.0.1:8081/jwks",       // Keycloak: .../realms/boltf/protocol/openid-connect/certs
  issuer: process.env.JWT_ISSUER || "http://127.0.0.1:8081/",          // Keycloak: .../realms/boltf
  audience: process.env.JWT_AUDIENCE || "boltf-skills",
  requiredScope: process.env.JWT_SCOPE || "boltf:skills",
  foundryEndpoint: process.env.FOUNDRY_PROJECT_ENDPOINT || "",         // https://<acct>.services.ai.azure.com/api/projects/<proj>
  foundryAgentName: process.env.FOUNDRY_AGENT_NAME || "",              // legacy: agente unico (compat ask_architect)
  foundryA2A: process.env.FOUNDRY_A2A_URL || "",                       // endpoint A2A alternativo (legacy/preview)
  foundryAgentsJson: process.env.FOUNDRY_AGENTS_JSON || "",            // catalogo multi-agente (slice Bolt)
};

// --- Catalogo de agentes JOYA (mapea nombre logico -> agente en Foundry) ---
// Cada definicion vive en Foundry; aqui solo guardamos el nombre y la descripcion.
// Orden de resolucion: 1) env FOUNDRY_AGENTS_JSON, 2) foundry/agents.json (fuente
// de verdad del manifiesto), 3) slice minimo de respaldo.
function buildAgents() {
  if (CFG.foundryAgentsJson) {
    try { const j = JSON.parse(CFG.foundryAgentsJson); return Array.isArray(j) ? j : (j.agents || []); }
    catch { /* cae al fichero */ }
  }
  try {
    const manifest = path.join(__dirname, "foundry", "agents.json");
    const j = JSON.parse(fs.readFileSync(manifest, "utf8"));
    if (Array.isArray(j.agents) && j.agents.length) return j.agents;
  } catch { /* cae al default */ }
  return [
    { name: "bolt-framework", foundry: "bolt-framework-orchestrator", desc: "Orquestador del ciclo de vida: detecta la fase y enruta.", orchestrator: true, phase: "*" },
    { name: "bolt-constitution", foundry: "bolt-constitution-agent", desc: "Genera/refina la constitution (.boltf/memory/constitution.md).", phase: "INCEPTION" },
    { name: "bolt-architect", foundry: CFG.foundryAgentName || "bolt-architect-agent", desc: "Arquitectura y ADRs (docs/adr/).", phase: "DISCOVERY" },
    { name: "bolt-implement", foundry: "bolt-implement-agent", desc: "Implementa codigo con quality gates (src/).", phase: "CONSTRUCTION" },
  ];
}
const AGENTS = buildAgents();
const findAgent = (name) => AGENTS.find((a) => a.name === name || a.foundry === name);
const orchestratorAgent = () => AGENTS.find((a) => a.orchestrator) || null;

// Token de Entra via la managed identity del Container App (sin secretos).
// Container Apps inyecta IDENTITY_ENDPOINT + IDENTITY_HEADER; AZURE_CLIENT_ID
// selecciona la user-assigned identity correcta.
async function entraToken(resource) {
  const ep = process.env.IDENTITY_ENDPOINT, hdr = process.env.IDENTITY_HEADER;
  if (!ep || !hdr) throw new Error("managed_identity_unavailable");
  const cid = process.env.AZURE_CLIENT_ID || "";
  const url = `${ep}?resource=${encodeURIComponent(resource)}&api-version=2019-08-01${cid ? `&client_id=${encodeURIComponent(cid)}` : ""}`;
  const r = await fetch(url, { headers: { "X-IDENTITY-HEADER": hdr } });
  if (!r.ok) throw new Error(`mi_token_http_${r.status}`);
  return (await r.json()).access_token;
}

const rpcOk = (id, result) => ({ jsonrpc: "2.0", id, result });
const rpcErr = (id, code, message) => ({ jsonrpc: "2.0", id, error: { code, message } });
const text = (t) => ({ content: [{ type: "text", text: t }] });
const errText = (t) => ({ isError: true, content: [{ type: "text", text: t }] });

// Delegacion a un agente joya en Foundry. En la PoC sin Foundry, se simula la
// respuesta: lo IMPORTANTE es que devuelve TRABAJO, nunca la definicion.
// `foundryName` es el nombre del agente en Foundry; `task` la tarea del cliente.
// `userId` (opcional) = sub del JWT: se envia como x-memory-user-id para aislar la
// memoria (memory stores, preview) por usuario sin hardcodear identidades.
async function askFoundryAgent(foundryName, task, userId) {
  // Camino REAL: invoca el agente joya en Foundry via Responses API.
  // La definicion (instructions) NUNCA viaja: solo enviamos la tarea y
  // recibimos el trabajo terminado. Auth con la managed identity del servicio.
  if (CFG.foundryEndpoint && foundryName) {
    try {
      const token = await entraToken("https://ai.azure.com");
      const url = `${CFG.foundryEndpoint.replace(/\/$/, "")}/openai/v1/responses`;
      const headers = { "content-type": "application/json", authorization: `Bearer ${token}` };
      if (userId) headers["x-memory-user-id"] = String(userId);
      const r = await fetch(url, {
        method: "POST",
        headers,
        body: JSON.stringify({ input: task, agent_reference: { name: foundryName, type: "agent_reference" } }),
      });
      const j = await r.json();
      if (typeof j.output_text === "string" && j.output_text) return j.output_text;
      const txt = (j.output || []).flatMap((o) => (o.content || []).map((c) => c.text)).filter(Boolean).join("\n");
      return txt || `Foundry sin texto utilizable: ${JSON.stringify(j).slice(0, 400)}`;
    } catch (e) {
      return `No se pudo invocar el agente de Foundry (${e.message}).`;
    }
  }
  if (CFG.foundryA2A) {
    // Alternativa: POST A2A (JSON-RPC) al endpoint de Foundry con el token del agente.
    const r = await fetch(CFG.foundryA2A, {
      method: "POST",
      headers: { "content-type": "application/json", authorization: `Bearer ${process.env.FOUNDRY_AGENT_TOKEN || ""}` },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "message/send", params: { message: { role: "user", parts: [{ kind: "text", text: task }] } } }),
    });
    const j = await r.json();
    return j.result?.parts?.map((p) => p.text).join("\n") || JSON.stringify(j);
  }
  // Stub PoC: trabajo hecho, SIN exponer la receta.
  return [
    `# Resultado del agente \`${foundryName || "bolt"}\` (ejecutado en Foundry)`,
    `Tarea: ${task}`,
    ``,
    `> El cliente recibe ESTE resultado. La heuristica/los pesos/el catalogo que lo`,
    `> produjeron viven en Foundry y nunca se transmiten.`,
  ].join("\n");
}

// Compat: ask_architect delega en el agente arquitecto del catalogo.
const askArchitect = (task, userId) => {
  const a = findAgent("bolt-architect");
  return askFoundryAgent(a ? a.foundry : CFG.foundryAgentName, task, userId);
};

const server = http.createServer((req, res) => {
  if (req.method !== "POST" || !req.url.startsWith("/mcp")) {
    res.writeHead(404).end(JSON.stringify({ error: "not_found" }));
    return;
  }
  let body = "";
  req.on("data", (c) => (body += c));
  req.on("end", async () => {
    const ip = req.socket.remoteAddress;
    let msg;
    try { msg = JSON.parse(body); } catch { res.writeHead(400).end(JSON.stringify(rpcErr(null, -32700, "parse_error"))); return; }
    const send = (o) => { res.writeHead(200, { "content-type": "application/json" }).end(JSON.stringify(o)); };

    if (msg.method === "initialize")
      return send(rpcOk(msg.id, { protocolVersion: "2025-06-18", capabilities: { tools: {} }, serverInfo: { name: "boltf-skills", version: "0.2.0-poc" } }));

    if (msg.method === "tools/list")
      return send(rpcOk(msg.id, { tools: [
        { name: "list_agents", description: "Lista los agentes Bolt disponibles (corren en Foundry). Devuelve nombres y descripciones, nunca definiciones.", inputSchema: { type: "object", properties: {} } },
        { name: "orchestrate", description: "Orquesta el ciclo de vida Bolt: detecta la fase del proyecto y recomienda el siguiente agente y su tarea.", inputSchema: { type: "object", properties: { goal: { type: "string" }, state: { type: "string", description: "(opcional) resumen del estado del repo: que ficheros existen" } }, required: ["goal"] } },
        { name: "ask_agent", description: "Delega una tarea a un agente Bolt concreto (corre en Foundry). Devuelve el trabajo, no la definicion.", inputSchema: { type: "object", properties: { name: { type: "string" }, task: { type: "string" } }, required: ["name", "task"] } },
        { name: "ask_architect", description: "Atajo: delega al Agente Arquitecto (equivale a ask_agent name=bolt-architect).", inputSchema: { type: "object", properties: { task: { type: "string" } }, required: ["task"] } },
      ] }));

    if (msg.method === "tools/call") {
      const tool = msg.params?.name;
      const args = msg.params?.arguments || {};

      // --- PUERTA DE LICENCIA: JWT de Keycloak ---
      const authz = req.headers["authorization"] || "";
      const token = authz.startsWith("Bearer ") ? authz.slice(7) : null;
      const check = token ? await verifyJwt(token, CFG) : { ok: false, reason: "no_token" };
      if (!check.ok) {
        audit({ ip, tool, decision: "DENEGADO", reason: check.reason, sub: check.claims?.sub || null });
        return send(rpcOk(msg.id, errText(`Acceso denegado: ${check.reason}. Solicita/renueva licencia a Avanade.`)));
      }
      const licensee = check.claims.licensee || check.claims.azp || check.claims.sub;
      const sub = check.claims.sub;

      if (tool === "list_agents") {
        audit({ ip, tool, decision: "CONCEDIDO", licensee, sub });
        const role = (a) => a.orchestrator ? " [MAESTRO]" : (a.sub_orchestrator ? " [sub-orquestador]" : "");
        const lines = AGENTS.map((a) => `- ${a.name}${role(a)} (${a.phase || "*"}): ${a.desc}`).join("\n");
        return send(rpcOk(msg.id, text(`Agentes Bolt (server-side, corren en Foundry):\n${lines}`)));
      }
      if (tool === "orchestrate") {
        const orch = orchestratorAgent();
        if (!orch) return send(rpcOk(msg.id, errText("No hay orquestador configurado.")));
        audit({ ip, tool, decision: "CONCEDIDO", mode: "A2A->Foundry", agent: orch.foundry, licensee, sub });
        const prompt = `Objetivo: ${args.goal || ""}\n\nEstado del repo (si se conoce): ${args.state || "desconocido"}`;
        const work = await askFoundryAgent(orch.foundry, prompt, sub);
        return send(rpcOk(msg.id, text(work)));
      }
      if (tool === "ask_agent") {
        const a = findAgent(args.name || "");
        if (!a) { audit({ ip, tool, agent: args.name, decision: "DENEGADO", reason: "agent_not_found", licensee, sub }); return send(rpcOk(msg.id, errText(`Agente no encontrado: ${args.name}. Usa list_agents.`))); }
        audit({ ip, tool, agent: a.foundry, decision: "CONCEDIDO", mode: "A2A->Foundry", licensee, sub });
        const work = await askFoundryAgent(a.foundry, args.task || "", sub);
        return send(rpcOk(msg.id, text(work)));
      }
      if (tool === "ask_architect") {
        audit({ ip, tool, decision: "CONCEDIDO", mode: "A2A->Foundry", licensee, sub });
        const work = await askArchitect(args.task || "", sub);
        return send(rpcOk(msg.id, text(work)));
      }
      return send(rpcErr(msg.id, -32601, `tool_no_encontrada: ${tool}`));
    }
    send(rpcErr(msg.id ?? null, -32601, `metodo_no_soportado: ${msg.method}`));
  });
});

server.listen(PORT, () => {
  console.error(`[service] boltf skills/agents en http://127.0.0.1:${PORT}/mcp`);
  const foundryMode = CFG.foundryEndpoint ? `responses (${AGENTS.length} agentes)` : (CFG.foundryA2A ? "a2a" : "stub");
  console.error(`[service] JWKS=${CFG.jwksUrl}  scope=${CFG.requiredScope}  foundry=${foundryMode}`);
  console.error(`[service] agentes: ${AGENTS.map((a) => a.name).join(", ")}`);
});
