# Ode · Agente autónomo de WhatsApp para Odekora

**Proyecto Final · AI Automation (Coderhouse, comisión 97445)**<br>
Autora: Marisol Vargas · Odekora, cortinas roller a medida en La Serena y Coquimbo (Chile)

Ode es un agente de IA que responde por WhatsApp las dudas de los clientes de Odekora. Antes de contestar, busca en una base de conocimiento armada con las páginas del sitio odekora.cl, que vive en Supabase y se consulta con RAG. Cada conversación queda registrada en el CRM interno de la empresa. Si la IA falla, el cliente igual recibe una respuesta y al equipo le llega una alerta.

No es un ejercicio de laboratorio: está conectado al WhatsApp real del negocio a través de ManyChat.

---

## 1. Problema que resuelve

Odekora recibe todos los días mensajes de WhatsApp con las mismas preguntas: si instalan en tal comuna, cuánto se demoran, qué tela conviene para un dormitorio o cómo se limpian las cortinas. Responderlas a mano interrumpe la venta y la instalación, y en la noche o el fin de semana las respuestas se atrasan.

**Objetivo:** responder al instante y siempre con la información oficial del sitio, sin inventar datos. Lo que el agente no sepa, o lo que necesite criterio humano (reclamos, descuentos, agenda), se deriva a Marisol.

## 2. Arquitectura

```mermaid
flowchart LR
  subgraph Entradas
    WA[Cliente en WhatsApp] --> MC[ManyChat<br/>Solicitud externa]
    CH[Chat de prueba n8n]
  end
  subgraph n8n["n8n Cloud"]
    WH[Webhook POST /ode-whatsapp] --> PR[Preparar mensaje]
    PR --> AG[Ode · AI Agent<br/>gpt-4o-mini]
    AG -- herramienta --> KB[(Base de conocimiento<br/>Supabase pgvector)]
    AG -- memoria --> MEM[Memoria por cliente<br/>8 mensajes]
    AG -- éxito --> AR[Armar respuesta y evento]
    AG -- error --> FB[Respuesta de respaldo]
    FB --> AR
    AR --> RS[Responder a ManyChat]
    RS --> CRM[Registrar conversación en el CRM]
  end
  MC --> WH
  CH --> AG
  RS -->|reply| MC -->|mensaje| WA
  CRM --> WP[(Panel interno<br/>WordPress REST)]
  ER[Error Trigger<br/>workflow de alertas] -.-> WP

  subgraph Ingesta["Carga de la base de conocimiento"]
    T[Manual] --> V[Vaciar base anterior] --> P[21 páginas de odekora.cl] --> L[Leer página] --> C[Limpiar texto] --> S[Dividir en chunks 900/150<br/>+ embeddings] --> KB
  end
```

### Flujos de n8n incluidos

| Archivo | Qué hace |
|---|---|
| `workflows/odekora-16-ode-whatsapp.json` | Flujo de producción: recibe el mensaje desde ManyChat, ejecuta el agente con RAG, responde y registra la conversación en el CRM. |
| `workflows/odekora-15-ode-rag-ingesta.json` | Carga la base de conocimiento: lee las 21 páginas del sitio, las limpia, las divide en chunks, calcula los embeddings y los guarda en Supabase. Incluye además un chat de prueba con el mismo agente. |
| `sql/supabase_setup.sql` | Crea la tabla vectorial `documents`, la función `match_documents` y los permisos. |

## 3. Requisitos del proyecto y cómo se cumplen

| Requisito | Implementación |
|---|---|
| **Agente autónomo** | Nodo *AI Agent* de n8n con gpt-4o-mini. Decide solo cuándo consultar la base de conocimiento, que tiene conectada como herramienta (`base_odekora`). |
| **Canal desplegado** | WhatsApp Business real, vía ManyChat (acción *Solicitud externa* → webhook de n8n → respuesta mapeada al campo `ode_respuesta` → mensaje al cliente). |
| **Al menos 2 entradas** | 1) Webhook de WhatsApp/ManyChat (producción). 2) Chat Trigger de n8n para pruebas. 3) Disparador manual de la carga de la base de conocimiento. |
| **RAG** | 21 páginas → 153 chunks con embeddings `text-embedding-3-small`, guardados en Supabase (pgvector). Se recuperan los 4 trozos más parecidos a cada pregunta. |
| **Memoria** | *Window Buffer Memory* por cliente (`sessionId = wa_<id del contacto>`), con los últimos 8 mensajes. |
| **Manejo de errores** | (a) El agente tiene salida de error, así que si falla el modelo el cliente recibe una respuesta de respaldo y la conversación igual se registra. (b) El registro en el CRM tiene *continue on error* para no bloquear la respuesta. (c) El workflow tiene asignado un *Error Workflow* que publica una alerta en el panel interno. |
| **Integración con sistema real** | Cada conversación se guarda como evento privado (`tipo: conversacion_ode`) en el CRM interno de Odekora, hecho en WordPress, mediante la REST API con autenticación básica. |

## 4. Prompt del sistema (resumen)

El prompt completo está en el nodo `Ode · Agente con RAG`. Sus reglas principales:

- **Fuente única:** antes de dar cualquier dato del negocio, consulta siempre `base_odekora` y responde solo con lo que encuentre ahí.
- **No inventar:** si el dato no está, lo dice y deriva con el texto *"Le aviso a Marisol para que te responda personalmente"*.
- **Precios:** los presenta siempre como referenciales. El valor final se confirma con las medidas o en la visita.
- **Tono WhatsApp:** cercano y chileno, máximo 4 líneas, como mucho un emoji, y termina con una pregunta que haga avanzar la conversación.
- **Límites:** no promete descuentos, fechas ni horarios (la agenda la coordina otra persona), no pide datos bancarios ni contraseñas, y deriva los reclamos.

## 5. Pruebas realizadas

| Pregunta del cliente | Resultado |
|---|---|
| "¿Hacen instalación en Tongoy y cuánto se demoran?" | Confirma la cobertura y el plazo de entrega que publica el sitio, y ofrece coordinar una visita. |
| "¿Qué telas blackout tienen? ¿Instalan en Ovalle?" | Explica el blackout, aclara que el traslado se confirma en la cotización y pide las medidas. |
| "¿Cómo se limpian las cortinas roller?" | Da los cuidados del sitio: plumero o aspiradora suave, paño húmedo con jabón neutro, sin lavadora ni cloro. |
| "¿Me reparan una cortina y me hacen descuento?" | No inventa: aclara que no hacen reparaciones y deriva a Marisol. |
| Mensaje enviado desde ManyChat (prueba con un contacto real) | `200 OK`, con la respuesta mapeada en `ode_respuesta`. |

### Capturas

**Carga de la base de conocimiento:** 21 páginas → 153 chunks en Supabase
![Ingesta en Supabase](capturas/01_ingesta_supabase.jpg)

**Chat de prueba:** el agente consulta la base antes de responder
![Chat de prueba con RAG](capturas/02_chat_prueba_rag.jpg)

**Ejecución real desde WhatsApp:** todos los nodos en verde, incluido el registro en el CRM
![Ejecución del flujo de WhatsApp](capturas/03_ejecucion_whatsapp_n8n.jpg)

**Automatización en ManyChat:** palabra clave → solicitud externa a n8n → mensaje con `{ode_respuesta}`
![Flujo en ManyChat](capturas/04_flujo_manychat.jpg)

**Panel interno (CRM):** la tarjeta *Conversaciones de Ode*, en el Inicio del panel, muestra las últimas conversaciones, cuántas hubo en la semana y cuáles se derivaron a una persona. No se incluye captura para no publicar datos de clientes.

## 6. Local vs. cloud

| | Local (n8n self-hosted) | Cloud (lo elegido) |
|---|---|---|
| Webhook público para ManyChat | Requiere túnel (ngrok, Cloudflare) o un servidor con dominio y HTTPS | Incluido, siempre en línea |
| Mantenimiento | Actualizaciones, respaldos y servidor a cargo propio | Lo gestiona n8n |
| Costo | Servidor (VPS) + tiempo técnico | Suscripción mensual de n8n Cloud |
| Base vectorial | Postgres con pgvector propio | Supabase, plan gratuito |
| Conclusión | Sirve para aprender o para mucho volumen | Para una pyme sin equipo técnico, **cloud** es más confiable y más barato en tiempo |

## 7. ROI estimado

Supuestos (conservadores y fáciles de ajustar):

- **Volumen:** 300 consultas informativas al mes por WhatsApp.
- **Tiempo:** 3 minutos por respuesta manual (leer, buscar el dato y escribir).
- **Costo por respuesta del agente:** cerca de 3.800 tokens por conversación con gpt-4o-mini, menos de USD 0,001.

| | Mensual |
|---|---|
| Horas liberadas | 300 × 3 min = **15 horas** |
| Costo de IA (OpenAI) | menos de **USD 1** |
| Supabase | USD 0 (plan gratuito) |
| ManyChat y n8n | Ya se pagaban por otras automatizaciones de la empresa, sin costo adicional |

Además de las horas, Ode responde de noche y los fines de semana (cuando antes el cliente esperaba) y entrega siempre la misma información oficial. Las conversaciones quedan en el CRM, así que se puede medir qué preguntan los clientes y mejorar el sitio con eso.

## 8. Cómo replicarlo

1. **Supabase:** crear un proyecto y ejecutar `sql/supabase_setup.sql`.
2. **n8n:** importar los dos JSON. Crear las credenciales *OpenAI*, *Supabase* (host + clave secreta) y *HTTP Basic Auth* para el CRM, y asignarlas a los nodos.
3. **Carga:** en el flujo 15, reemplazar la lista de URLs del nodo `Páginas de odekora.cl` por las del sitio propio y ejecutar `Cargar base de conocimiento`.
4. **CRM:** en el flujo 16, cambiar `https://TU-SITIO.cl` por la URL del CRM propio (o reemplazar ese nodo por Google Sheets, Airtable, etc.) y publicar el workflow.
5. **ManyChat:**
   - Crear el campo de usuario `ode_respuesta`.
   - Crear una automatización de WhatsApp con la acción *Solicitud externa*: `POST` a la URL de producción del webhook, cuerpo *Full Contact Data*, y mapeo de respuesta `$.reply` → `ode_respuesta`.
   - Agregar un paso *Enviar mensaje* con `{ode_respuesta}`.
   - En la versión de prueba se activa con la palabra clave `#ode`.

## 9. Seguridad

- Este repositorio **no contiene credenciales**: se quitaron los IDs de credenciales y los webhooks, y la URL del CRM quedó reemplazada por un marcador.
- La tabla de Supabase tiene RLS activado y solo la usa la clave secreta desde n8n.
- El agente tiene prohibido pedir datos bancarios, RUT o contraseñas.
- Las respuestas se basan solo en la información pública del sitio.

## 10. Próximos pasos

- Agregar a la tarjeta del panel un resumen semanal de las preguntas más frecuentes.
- Pasar de la palabra clave `#ode` a atender las preguntas generales dentro del bot principal de cotización.
- Recargar la base de conocimiento automáticamente cada semana para que siga al día con el sitio.
