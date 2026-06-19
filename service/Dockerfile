# Imagen del servicio boltf (MCP que SOLO delega tareas a los agentes de Foundry;
# no sirve skills: la IP vive server-side en Foundry).
FROM node:22-alpine
WORKDIR /app/service
# Instala dependencias (Azure Monitor OpenTelemetry) en una capa cacheable.
COPY service/package.json ./
RUN npm install --omit=dev
# Copia el resto del codigo del servicio.
COPY service/ ./
ENV PORT=8300
EXPOSE 8300
CMD ["node", "server.mjs"]
