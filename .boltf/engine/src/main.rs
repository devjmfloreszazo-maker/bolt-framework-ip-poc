//! boltf — motor de determinismo de Bolt Framework (binario nativo).
//!
//! REPARTO DE ROLES (la regla de oro de la PoC):
//!   - El "cerebro" (skills + definiciones de agentes) vive en Azure AI Foundry
//!     y se invoca por A2A a traves del servicio MCP. NUNCA toca el disco.
//!   - Este binario son las "manos": lee el token de licencia, llama al MCP
//!     (`tools/call`) y ESCRIBE los artefactos en el repo del cliente.
//!
//! El binario es la pieza DETERMINISTA: el enrutado de fases lo deciden los
//! orquestadores en Foundry, pero la secuencia de llamadas y la escritura de
//! ficheros son codigo reproducible, no improvisacion del LLM cliente.
//!
//! Comandos:
//!   boltf list-agents
//!   boltf list-skills
//!   boltf get-skill   --name <n> [--out <ruta>]
//!   boltf orchestrate --goal <g> [--state <s>] [--out <ruta>]
//!   boltf ask         --agent <name> (--task <t> | --task-file <f>) [--out <ruta>]
//!   boltf run         --goal <g> [--state <s>] [--root <dir>] [--max-steps <n>] [--dry-run]
//!
//! Configuracion (precedencia: flag > env > config.json > default):
//!   --service <url>     env BOLTF_SERVICE     (endpoint MCP, .../mcp)
//!   --token <jwt>       env BOLTF_TOKEN
//!   --token-file <p>    (default: el de config.json, o .boltf-token.txt)
//!   --config <p>        (default: .boltf/config.json)

use std::collections::HashMap;
use std::error::Error;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::exit;

type R<T> = Result<T, Box<dyn Error>>;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.is_empty() {
        usage();
        exit(2);
    }
    let cmd = args[0].clone();
    let opts = parse_opts(&args[1..]);

    let result = match cmd.as_str() {
        "list-agents" => cmd_simple("list_agents", &opts),
        "list-skills" => cmd_simple("list_skills", &opts),
        "get-skill" => cmd_get_skill(&opts),
        "orchestrate" => cmd_orchestrate(&opts),
        "ask" => cmd_ask(&opts),
        "run" => cmd_run(&opts),
        "-h" | "--help" | "help" => {
            usage();
            return;
        }
        other => Err(format!("comando desconocido: {other}").into()),
    };

    if let Err(e) = result {
        eprintln!("[boltf] error: {e}");
        exit(1);
    }
}

fn usage() {
    eprintln!(
        "boltf — motor de determinismo de Bolt Framework\n\n\
         USO:\n  \
         boltf list-agents\n  \
         boltf list-skills\n  \
         boltf get-skill   --name <n> [--out <ruta>]\n  \
         boltf orchestrate --goal <g> [--state <s>] [--out <ruta>]\n  \
         boltf ask         --agent <name> (--task <t> | --task-file <f>) [--out <ruta>]\n  \
         boltf run         --goal <g> [--state <s>] [--root <dir>] [--max-steps <n>] [--dry-run]\n\n\
         CONFIG (flag > env > config.json > default):\n  \
         --service <url>   env BOLTF_SERVICE   (endpoint MCP, .../mcp)\n  \
         --token <jwt>     env BOLTF_TOKEN\n  \
         --token-file <p>  (default config.json o .boltf-token.txt)\n  \
         --config <p>      (default .boltf/config.json)"
    );
}

// ---------------------------------------------------------------------------
// Parsing de opciones --clave valor (y flags booleanas como --dry-run)
// ---------------------------------------------------------------------------
fn parse_opts(args: &[String]) -> HashMap<String, String> {
    let mut m = HashMap::new();
    let mut i = 0;
    while i < args.len() {
        let a = &args[i];
        if let Some(key) = a.strip_prefix("--") {
            let next_is_val = i + 1 < args.len() && !args[i + 1].starts_with("--");
            if next_is_val {
                m.insert(key.to_string(), args[i + 1].clone());
                i += 2;
            } else {
                m.insert(key.to_string(), "true".to_string()); // flag booleana
                i += 1;
            }
        } else {
            i += 1;
        }
    }
    m
}

// ---------------------------------------------------------------------------
// Configuracion / credenciales
// ---------------------------------------------------------------------------
struct Cfg {
    service: String,
    token: String,
}

fn load_cfg(opts: &HashMap<String, String>) -> R<Cfg> {
    // 1) config.json (opcional)
    let cfg_path = opts
        .get("config")
        .cloned()
        .unwrap_or_else(|| ".boltf/config.json".to_string());
    let mut cfg_service = String::new();
    let mut cfg_token_file = String::new();
    if Path::new(&cfg_path).exists() {
        let raw = fs::read_to_string(&cfg_path)?;
        let v: serde_json::Value = serde_json::from_str(&raw)?;
        cfg_service = v.get("service").and_then(|s| s.as_str()).unwrap_or("").to_string();
        cfg_token_file = v
            .get("tokenFile")
            .and_then(|s| s.as_str())
            .unwrap_or("")
            .to_string();
    }

    // 2) service: flag > env > config
    let service = opts
        .get("service")
        .cloned()
        .or_else(|| std::env::var("BOLTF_SERVICE").ok())
        .filter(|s| !s.is_empty())
        .or_else(|| if cfg_service.is_empty() { None } else { Some(cfg_service) })
        .ok_or("falta el endpoint del servicio MCP (--service / BOLTF_SERVICE / config.json:service)")?;

    // 3) token: flag > env > token-file (flag > config) 
    let token = if let Some(t) = opts.get("token").cloned() {
        t
    } else if let Ok(t) = std::env::var("BOLTF_TOKEN") {
        if t.is_empty() {
            read_token_file(opts, &cfg_token_file)?
        } else {
            t
        }
    } else {
        read_token_file(opts, &cfg_token_file)?
    };

    Ok(Cfg {
        service,
        token: token.trim().to_string(),
    })
}

fn read_token_file(opts: &HashMap<String, String>, cfg_token_file: &str) -> R<String> {
    let path = opts
        .get("token-file")
        .cloned()
        .filter(|s| !s.is_empty())
        .or_else(|| if cfg_token_file.is_empty() { None } else { Some(cfg_token_file.to_string()) })
        .unwrap_or_else(|| ".boltf-token.txt".to_string());
    if !Path::new(&path).exists() {
        return Err(format!(
            "no hay token: define --token, $env:BOLTF_TOKEN, o crea {path} (login de licencia)"
        )
        .into());
    }
    Ok(fs::read_to_string(&path)?)
}

// ---------------------------------------------------------------------------
// Llamada MCP (JSON-RPC tools/call) -> devuelve el TEXTO del resultado
// ---------------------------------------------------------------------------
fn mcp_call(cfg: &Cfg, tool: &str, arguments: serde_json::Value) -> R<String> {
    let body = serde_json::json!({
        "jsonrpc": "2.0",
        "id": 1,
        "method": "tools/call",
        "params": { "name": tool, "arguments": arguments }
    });

    let agent = ureq::AgentBuilder::new()
        .tls_connector(std::sync::Arc::new(native_tls::TlsConnector::new()?))
        .build();
    let resp = agent
        .post(&cfg.service)
        .set("Authorization", &format!("Bearer {}", cfg.token))
        .set("Content-Type", "application/json")
        .send_json(body);

    let json: serde_json::Value = match resp {
        Ok(r) => r.into_json()?,
        Err(ureq::Error::Status(code, r)) => {
            let txt = r.into_string().unwrap_or_default();
            return Err(format!("HTTP {code} del servicio MCP: {}", txt.chars().take(300).collect::<String>()).into());
        }
        Err(e) => return Err(format!("fallo de transporte al MCP: {e}").into()),
    };

    if let Some(err) = json.get("error") {
        return Err(format!("MCP error: {err}").into());
    }
    let result = json.get("result").ok_or("respuesta MCP sin 'result'")?;
    // tools/call devuelve { content: [ { type:"text", text } ], isError? }
    let is_error = result.get("isError").and_then(|b| b.as_bool()).unwrap_or(false);
    let text = result
        .get("content")
        .and_then(|c| c.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|item| item.get("text").and_then(|t| t.as_str()))
                .collect::<Vec<_>>()
                .join("\n")
        })
        .unwrap_or_default();
    if is_error {
        return Err(format!("el servicio devolvio error: {text}").into());
    }
    Ok(text)
}

// ---------------------------------------------------------------------------
// Comandos
// ---------------------------------------------------------------------------
fn cmd_simple(tool: &str, opts: &HashMap<String, String>) -> R<()> {
    let cfg = load_cfg(opts)?;
    let out = mcp_call(&cfg, tool, serde_json::json!({}))?;
    emit(&out, opts)
}

fn cmd_get_skill(opts: &HashMap<String, String>) -> R<()> {
    let cfg = load_cfg(opts)?;
    let name = opts.get("name").ok_or("falta --name")?;
    let out = mcp_call(&cfg, "get_skill", serde_json::json!({ "name": name }))?;
    emit(&out, opts)
}

fn cmd_orchestrate(opts: &HashMap<String, String>) -> R<()> {
    let cfg = load_cfg(opts)?;
    let goal = opts.get("goal").ok_or("falta --goal")?;
    let state = opts.get("state").cloned().unwrap_or_default();
    let out = mcp_call(&cfg, "orchestrate", serde_json::json!({ "goal": goal, "state": state }))?;
    emit(&out, opts)
}

fn cmd_ask(opts: &HashMap<String, String>) -> R<()> {
    let cfg = load_cfg(opts)?;
    let agent = opts.get("agent").ok_or("falta --agent")?;
    let task = resolve_task(opts)?;
    let out = mcp_call(&cfg, "ask_agent", serde_json::json!({ "name": agent, "task": task }))?;
    emit(&out, opts)
}

/// run: cadena determinista MASTER -> SUB-ORQUESTADOR -> ESPECIALISTA -> escribir.
/// El binario fija la secuencia de llamadas y la escritura; el enrutado de fase
/// lo deciden los agentes en Foundry. Repite hasta `--max-steps` (default 1).
fn cmd_run(opts: &HashMap<String, String>) -> R<()> {
    let cfg = load_cfg(opts)?;
    let goal = opts.get("goal").ok_or("falta --goal")?.clone();
    let root = PathBuf::from(opts.get("root").cloned().unwrap_or_else(|| ".".to_string()));
    let dry = opts.get("dry-run").map(|v| v == "true").unwrap_or(false);
    let max_steps: usize = opts
        .get("max-steps")
        .and_then(|s| s.parse().ok())
        .unwrap_or(1);

    for step in 1..=max_steps {
        // 1) Estado: explicito (--state) o escaneado del repo (determinista).
        let state = match opts.get("state") {
            Some(s) => s.clone(),
            None => scan_state(&root),
        };

        // 2) MASTER: detecta fase + sub-orquestador.
        eprintln!("[boltf] paso {step}: orchestrate (master) ...");
        let master = mcp_call(&cfg, "orchestrate", serde_json::json!({ "goal": goal, "state": state }))?;
        let sub = field(&master, "Sub-orquestador")
            .or_else(|| field(&master, "Siguiente agente"))
            .ok_or("el orquestador maestro no devolvio 'Sub-orquestador'")?;
        let sub = clean_name(&sub);
        let sub_task = block(&master, "Tarea para el sub-orquestador")
            .or_else(|| block(&master, "Tarea para ese agente"))
            .unwrap_or_else(|| goal.clone());
        let phase = field(&master, "Fase detectada").unwrap_or_default();
        eprintln!("[boltf]   fase={phase}  sub-orquestador={sub}");

        // 3) SUB-ORQUESTADOR: detecta especialista + artefacto + tarea.
        let plan = mcp_call(&cfg, "ask_agent", serde_json::json!({ "name": sub, "task": sub_task }))?;
        let specialist = field(&plan, "Siguiente agente")
            .map(|s| clean_name(&s))
            .ok_or("el sub-orquestador no devolvio 'Siguiente agente'")?;
        let artifact = field(&plan, "Artefacto destino").map(|s| clean_path(&s));
        let task = block(&plan, "Tarea para ese agente").unwrap_or_else(|| goal.clone());
        let end_phase = field(&plan, "Fin de fase").unwrap_or_default();
        eprintln!("[boltf]   especialista={specialist}  artefacto={:?}", artifact);

        // 4) ESPECIALISTA: genera el artefacto (el TRABAJO).
        let work = mcp_call(&cfg, "ask_agent", serde_json::json!({ "name": specialist, "task": task }))?;

        // 5) Escribir el artefacto (las "manos").
        match &artifact {
            Some(rel) if !rel.is_empty() => {
                let dest = root.join(rel);
                if dry {
                    println!("[dry-run] escribiria {} ({} bytes)", dest.display(), work.len());
                } else {
                    if let Some(parent) = dest.parent() {
                        fs::create_dir_all(parent)?;
                    }
                    fs::write(&dest, &work)?;
                    let lines = work.lines().count();
                    println!("[boltf] OK -> {} ({lines} lineas)", dest.display());
                }
            }
            _ => {
                println!("[boltf] (sin artefacto destino) salida del especialista:\n{work}");
            }
        }

        if end_phase.to_lowercase().contains("si") {
            eprintln!("[boltf] fin de fase detectado; deten el run o avanza al siguiente goal.");
            break;
        }
    }
    Ok(())
}

// ---------------------------------------------------------------------------
// Helpers de tarea / salida / parsing
// ---------------------------------------------------------------------------
fn resolve_task(opts: &HashMap<String, String>) -> R<String> {
    if let Some(t) = opts.get("task") {
        return Ok(t.clone());
    }
    if let Some(f) = opts.get("task-file") {
        return Ok(fs::read_to_string(f)?);
    }
    Err("falta la tarea: usa --task <txt> o --task-file <ruta>".into())
}

fn emit(out: &str, opts: &HashMap<String, String>) -> R<()> {
    if let Some(path) = opts.get("out") {
        if let Some(parent) = Path::new(path).parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }
        fs::write(path, out)?;
        println!("[boltf] OK -> {} ({} lineas)", path, out.lines().count());
    } else {
        println!("{out}");
    }
    Ok(())
}

/// Extrae el valor de una linea tipo `- Campo: valor` (una sola linea).
fn field(text: &str, key: &str) -> Option<String> {
    let needle = format!("{}:", key.to_lowercase());
    for line in text.lines() {
        let l = line.trim_start_matches(['-', '*', ' ', '\t']);
        if l.to_lowercase().starts_with(&needle) {
            let val = l[needle.len()..].trim();
            if !val.is_empty() && val != "|" {
                return Some(val.to_string());
            }
        }
    }
    None
}

/// Extrae un bloque multilinea tipo `- Campo: |` seguido de lineas indentadas,
/// hasta el siguiente bullet de nivel 0 (`- `) o fin de seccion.
fn block(text: &str, key: &str) -> Option<String> {
    let needle = format!("{}:", key.to_lowercase());
    let lines: Vec<&str> = text.lines().collect();
    let mut i = 0;
    while i < lines.len() {
        let l = lines[i].trim_start_matches(['-', '*', ' ', '\t']);
        if l.to_lowercase().starts_with(&needle) {
            // valor en la misma linea (no es bloque |)
            let inline = l[needle.len()..].trim();
            if !inline.is_empty() && inline != "|" {
                return Some(inline.to_string());
            }
            // recolecta lineas siguientes mas indentadas
            let mut collected = Vec::new();
            let mut j = i + 1;
            while j < lines.len() {
                let raw = lines[j];
                let trimmed = raw.trim_start();
                let is_bullet0 = raw.starts_with("- ") || raw.starts_with("## ");
                if trimmed.is_empty() && collected.is_empty() {
                    j += 1;
                    continue;
                }
                if is_bullet0 {
                    break;
                }
                collected.push(trimmed.to_string());
                j += 1;
            }
            let joined = collected.join("\n").trim().to_string();
            if !joined.is_empty() {
                return Some(joined);
            }
        }
        i += 1;
    }
    None
}

/// Limpia un nombre de agente: quita backticks, comillas, <>, espacios.
fn clean_name(s: &str) -> String {
    s.trim()
        .trim_matches(|c| c == '`' || c == '"' || c == '\'' || c == '<' || c == '>')
        .trim()
        .to_string()
}

/// Limpia una ruta de artefacto: quita backticks, comillas, <>.
fn clean_path(s: &str) -> String {
    clean_name(s)
}

/// Escaneo determinista del estado del repo: que artefactos clave existen.
/// Sirve para que el orquestador maestro deduzca la fase.
fn scan_state(root: &Path) -> String {
    let exists = |p: &str| root.join(p).exists();
    let has_dir_nonempty = |p: &str| {
        root.join(p)
            .read_dir()
            .map(|mut d| d.next().is_some())
            .unwrap_or(false)
    };
    let mut parts = Vec::new();
    parts.push(format!(
        "constitution={}",
        exists(".boltf/memory/constitution.md")
    ));
    parts.push(format!("specs={}", has_dir_nonempty("specs")));
    parts.push(format!("adrs={}", has_dir_nonempty("docs/adr")));
    parts.push(format!("src={}", has_dir_nonempty("src")));
    parts.push(format!("tests={}", has_dir_nonempty("tests")));
    parts.push(format!(
        "workflows={}",
        has_dir_nonempty(".github/workflows")
    ));
    format!("Estado del repo (escaneo): {}", parts.join(", "))
}
