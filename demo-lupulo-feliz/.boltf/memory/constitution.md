# Constitution · Plataforma "Lúpulo Feliz"

## 1. Metadatos

**Nombre del Proyecto:** Plataforma "Lúpulo Feliz"  
**Practice:** Desarrollo Ágil y DevOps  
**Tipo:** Proyecto Greenfield  
**Scopes activos:** RF-01 Recetas, RF-02 Producción, RF-03 Inventario, RF-05 Tap Room  
**Entrega inicial:** MVP funcional desplegable en Azure en 4 meses  

---

## Artículo I — Tech Stack

1. **Lenguajes:** 
   - Backend: **TypeScript** sobre **Node.js**.
   - Frontend: **React** con **TypeScript**.
2. **Frameworks aprobados:**
   - Backend: **NestJS** (estructura modular con soporte a principios SOLID).  
   - Frontend: **Next.js** con SSR para rendimiento en el Panel Tap Room.
3. **Bases de datos:** 
   - Inventario y trazabilidad: **PostgreSQL** (consistencia fuerte, soporte ACID).  
   - Opcional para logs y auditoría: **Azure Table Storage**.
4. **Infraestructura:** 
   - **Azure App Service** para desplegar aplicaciones y APIs.
   - Autenticación basada en **Azure Active Directory**.
   - **Blob Storage de Azure** para almacenamiento de activos.
5. **Herramientas adicionales:**
   - Testing: **Jest** para unit y integration tests, **Playwright** para pruebas E2E.
   - Linting: **ESLint** (JavaScript/TypeScript) y **Prettier** para estilo de código.
   - CI/CD: **GitHub Actions** para pipelines automáticas y gates.

---

## Artículo II — Arquitectura

1. **Patrón Arquitectónico:** 
   - Monolito modular, con módulos independientes para cada scope funcional:
     - `recetas` (RF-01).
     - `produccion` (RF-02).
     - `inventario` (RF-03).
     - `panel_tap_room` (RF-05).
2. **Principios guía:** 
   - **SOLID** en diseño modular.
   - Clean Architecture con separación clara de capas (domain, application, infrastructure).
   - **Event-driven design** para alertas críticas (temperatura, stock mínimo).
3. **Límite de Contexto:** 
   - Cada módulo representará un contexto delimitado en el negocio (ej. trazabilidad de inventario/producción).
   - La arquitectura permitirá escalar linealmente reduciendo dependencias innecesarias.
4. **Dirección evolutiva:**
   - Preparada para expandirse a más fermentadores (de 4 actuales a ~20) sin grandes cambios estructurales.
   - Admite integración de módulos futuros como pedidos avanzados y geolocalización mejorada.

---

## Artículo III — Calidad

1. **Umbral mínimo de cobertura:** 80% de código cubierto por pruebas unitarias; todos los módulos críticos (producción e inventario) deben mantener cobertura ≥90%.
2. **Linting:** Uso obligatorio de **ESLint** y configuración de reglas estrictas (no warnings en el pipeline).
3. **Pruebas automatizadas:** 
   - Unit tests con **Jest**.
   - Pruebas de integración en módulos de inventario y producción para garantizar trazabilidad y consistencia.
   - Pruebas E2E del Panel Tap Room con **Playwright** en navegadores reales.
4. **Mutation testing:** Debe utilizarse **Stryker** para validar la calidad de las pruebas en componentes de negocio críticos.
5. **Disciplina TDD/BDD:** Todos los componentes funcionales deben seguir TDD, utilizando **Cucumber** para especificación dado/cuando/entonces en módulos sensibles.

---

## Artículo IV — Seguridad

1. **Autenticación:**
   - **Azure Active Directory** y soporte para Oauth2.
   - Multiusuario con roles (`Maestro Cervecero`, `Almacén`, `Ventas`, `Invitado`).  
   - MFA obligatorio para usuarios con privilegios elevados.
2. **Autorización:** Definida por módulos y acciones; acceso solo a lo necesario por cada rol.
3. **Cumplimiento OWASP Top 10:** Validación activa contra vulnerabilidades críticas como Inyección SQL, XSS y CSRF, integradas en CI/CD.
4. **Auditoría:** Registro detallado de cambios en lotes e inventario (quién realizó qué acción, cuándo y desde qué IP). Utilizar **Azure Monitor** para trazabilidad.
5. **Trazabilidad alimentaria:** Cada etapa de producción e inventario debe permitir reconstruir el historial completo desde el barril hasta el lote inicial y su receta.
6. **Almacenamiento seguro:** Datos sensibles cifrados en reposo y en tránsito; HTTPS obligatorio.

---

## Artículo V — Entrega

1. **Estrategia de ramas:** 
   - Adoptar el patrón **BOLT**: `main` (estable), `develop` (integración), `feature/*` para ramas de desarrollo específicas.
2. **Pipeline CI/CD:** Construido en **GitHub Actions**:
   - Build, lint, y test automáticos en cada PR.
   - Deploy automático a entornos de staging y opción a producción tras aprobación de gates.
3. **Quality gates:** Implementación obligatoria:
   - Análisis de código estático con **SonarQube**.
   - Umbrales de pruebas automatizadas cumplidos antes de merge.
4. **Entrega continua:** MVP completo desplegado en **Azure App Service**; soporte de rollback en caso de fallo.
5. **Escalabilidad inicial:** Preparado para crecer de 4 a ~20 fermentadores sin necesidad de reescribir arquitectura.

---

## Trade-offs aceptados

1. **Monolito modular sobre microservicios:** Decisión basada en simplicidad para equipo pequeño y presupuesto contenido; permite mantener agilidad en el MVP.
2. **Consistencia fuerte en inventario:** Priorizamos trazabilidad sobre disponibilidad eventual; esto asegura que no se vendan barriles inexistentes.
3. **Cloud-first en Azure:** Decisión tomada por suscripción existente del cliente y facilidad de integración en servicios nativos.

---

**Nota:** Documentar decisiones clave como ADRs (bolt-architect).
