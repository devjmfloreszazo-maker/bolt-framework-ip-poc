// telemetry.mjs — inicia Azure Monitor (OpenTelemetry) si hay connection string.
//
// Se importa LO PRIMERO en server.mjs para que el distro auto-instrumente el
// servidor http (peticiones MCP entrantes -> requests) y fetch/undici (llamadas
// salientes a la Responses API de Foundry -> dependencies), propagando el header
// W3C `traceparent` para que las trazas del agente en Foundry se correlacionen.
//
// Sin connection string (p.ej. en local), no hace nada: el servicio sigue sin
// dependencias obligatorias.

const conn = process.env.APPLICATIONINSIGHTS_CONNECTION_STRING;
if (conn) {
  try {
    const { useAzureMonitor } = await import("@azure/monitor-opentelemetry");
    useAzureMonitor(); // lee APPLICATIONINSIGHTS_CONNECTION_STRING y OTEL_SERVICE_NAME del entorno
    console.error("[telemetry] Azure Monitor OpenTelemetry activo (trazas de delegacion a Foundry).");
  } catch (e) {
    console.error(`[telemetry] Azure Monitor no iniciado: ${e.message}`);
  }
}
