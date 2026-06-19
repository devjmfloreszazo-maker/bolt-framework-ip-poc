# RFP — Plataforma "Lúpulo Feliz" 🍺
### Request for Proposal · Fábrica de Cervezas Artesanales

**Cliente:** Cervecería Artesanal *Lúpulo Feliz, S.L.*
**Fecha:** 2026-06-18
**Referencia:** RFP-LF-2026-001
**Contacto:** Marta Cebada (Directora de Operaciones) · operaciones@lupulofeliz.example

---

## 1. Contexto y motivación

*Lúpulo Feliz* es una cervecería artesanal en plena expansión: pasamos de 3 a 12
recetas y de 1 a 4 salas de fermentación en dos años. Hoy gestionamos **todo en
hojas de cálculo y una pizarra blanca**, y eso ya nos cuesta dinero: lotes que se
pasan de fermentación, faltas de stock de malta en pleno fin de semana, y cero
visibilidad de qué barril está en qué bar.

Buscamos una **plataforma digital divertida y práctica** que controle el ciclo
completo: de la receta al vaso. El tono de la marca es cercano y gamberro, así que
la herramienta debería ser **agradable de usar**, no un ERP aburrido.

## 2. Objetivo del proyecto

Construir la plataforma **"Lúpulo Feliz"** (greenfield) que permita:

1. **Gestionar recetas** de cerveza (ingredientes, IBUs, ABV, pasos de elaboración).
2. **Seguir lotes de producción** (brew → fermentación → maduración → embarrilado)
   con alertas de tiempos y temperaturas.
3. **Controlar inventario** de materias primas (malta, lúpulo, levadura) y de
   producto terminado (barriles y latas) con avisos de stock mínimo.
4. **Gestionar pedidos** de bares y distribuidores y saber **dónde está cada barril**.
5. **Un panel "Tap Room"** público y divertido que muestre qué cervezas hay tiradas
   ahora mismo, con su nivel restante en cada barril.

## 3. Alcance funcional (requisitos)

### 3.1 Recetas (RF-01)
- Alta/edición de recetas con ingredientes, cantidades, IBU, ABV y notas de cata.
- Versionado de recetas (la "Hazy IPA v3" no es la v2).
- Cálculo automático de coste estimado por litro a partir del inventario.

### 3.2 Producción / Lotes (RF-02)
- Crear un lote a partir de una receta; estados: `planificado → macerando →
  fermentando → madurando → embarrilado → agotado`.
- Registro de lecturas (densidad, temperatura) y **alertas** si se sale de rango.
- Trazabilidad: de un barril servido poder volver al lote y a la receta.

### 3.3 Inventario (RF-03)
- Stock de materias primas con unidad, lote de proveedor y caducidad.
- Descuento automático de stock al lanzar un lote.
- Avisos de **stock mínimo** y sugerencia de reposición.

### 3.4 Pedidos y distribución (RF-04)
- Clientes (bares, distribuidores) y sus pedidos.
- Asignación de barriles a pedidos; estado de entrega.
- Geolocalización simple del barril (en fábrica / en ruta / en cliente).

### 3.5 Panel "Tap Room" (RF-05)
- Vista pública (TV en el bar) con las cervezas activas, estilo, ABV y % restante.
- Diseño divertido y marca cervecera; auto-refresco.

## 4. Requisitos no funcionales

| Código | Requisito |
|---|---|
| RNF-01 | **Web responsive**; el panel Tap Room debe verse bien en una TV y en móvil. |
| RNF-02 | **Multiusuario** con roles: Maestro Cervecero, Almacén, Ventas, Invitado. |
| RNF-03 | **Disponibilidad** razonable (no es banca): objetivo 99% en horario laboral. |
| RNF-04 | **Auditoría** de cambios en lotes e inventario (quién tocó qué y cuándo). |
| RNF-05 | **Seguridad**: autenticación, control de acceso por rol, OWASP Top 10. |
| RNF-06 | **Trazabilidad alimentaria**: poder reconstruir el historial de un lote. |
| RNF-07 | Preparada para **crecer** de 4 a ~20 fermentadores sin reescribir. |

## 5. Restricciones y preferencias técnicas

- **Cloud:** preferencia por **Azure** (ya tenemos una suscripción).
- **Presupuesto contenido:** somos una pyme; nada de sobre-ingeniería.
- **Equipo pequeño:** 3-4 desarrolladores; preferimos un stack mainstream y
  productivo.
- **Time-to-market:** queremos una primera versión usable para la **Fiesta de la
  Cosecha de Lúpulo** (4 meses vista).
- **Datos:** necesitamos consistencia fuerte en inventario y lotes (no queremos
  vender un barril que no existe).

## 6. Entregables esperados del proveedor

1. **Constitution** del proyecto (stack, arquitectura, calidad, seguridad, entrega).
2. **Decisiones de arquitectura** (ADRs) para las decisiones irreversibles.
3. Especificaciones de las features prioritarias (RF-02 Producción y RF-03 Inventario).
4. Un **MVP** desplegable en Azure con las features 01–03 y el panel Tap Room (05).
5. Plan de pruebas y *quality gates*.

## 7. Criterios de evaluación

- Encaje funcional y **claridad de la arquitectura** (40%).
- **Time-to-market** y simplicidad de operación (25%).
- Coste total (20%).
- Calidad, seguridad y trazabilidad (15%).

## 8. Prioridades (MoSCoW)

- **Must:** RF-01 Recetas, RF-02 Producción, RF-03 Inventario, RNF-05 Seguridad.
- **Should:** RF-04 Pedidos, RF-05 Tap Room, RNF-04 Auditoría.
- **Could:** geolocalización avanzada, app móvil nativa.
- **Won't (por ahora):** integración contable, e-commerce B2C.

---

> *"Que no se nos vaya ninguna cerveza por el desagüe — ni ningún barril sin
> rastrear."* — Marta Cebada, Directora de Operaciones.
