# Contract map — schema source of truth and how it propagates

This document is the operational reference for "where do the wire schemas
live, and what do I do when they change?"

## The contract

The Heddle wire protocol is intentionally small. Every message is one
**frame** carrying one typed **body**:

| Type | Defined in | `payload_type` | Purpose |
|---|---|---|---|
| `WireEnvelope` (frame) | `heddle.core.envelope` (Pydantic) | — | Identity (`message_id`), `origin`, `correlation_id`, `causation_id`, `occurred_at` / `recorded_at`, the body in `payload`, and the Middleware Lane (`_`-prefixed keys) |
| `TaskMessage` (body) | `heddle.core.messages` | `core.TaskMessage` | A unit of work dispatched to a worker |
| `TaskResult` (body) | `heddle.core.messages` | `core.TaskResult` | A worker's response |
| `OrchestratorGoal` (body) | `heddle.core.messages` | `core.OrchestratorGoal` | A higher-level goal handed to an orchestrator |

Parsing is two steps: validate the frame, then pick the body model by
`payload_type` from a registry each module populates at import (core owns the
registry, never its entries; Invariant #23). The frame is strict — unknown
top-level keys are rejected unless `_`-prefixed. Bodies are tolerant readers —
unknown body keys are accepted and dropped. Timestamps live only on the frame
(RFC 3339 with a UTC offset). Only `core.*` bodies are part of the exported
contract; a contrib body that rides the frame is not exported to `schemas/v1/`
or vendored to SDKs. `CheckpointState` is persisted state, not a message; it
has a schema but is not framed.

**Message text follows two I-JSON rules** (RFC 7493): member names are unique
in every object at every depth, and numbers are finite (no `NaN`,
`Infinity`, or fraction/exponent overflowing a double; integer literals keep
their exact value). A message that breaks either is a `frame` rejection,
before any schema runs, so no two receivers can read one message differently.
JSON Schema can't express this, so the decoder enforces it: heddle decodes with
`heddle.core.wire_json.loads` and sends with `allow_nan=False`, and each SDK
has its own strict decoder. The full rule is in
`heddle/schemas/v1/fixtures/README.md` ("Message text: two I-JSON rules").

Plus per-worker I/O schemas — defined per-worker in YAML, or by Pydantic
model reference (`input_schema_ref` / `output_schema_ref`).

## Source of truth

```text
      heddle.core.envelope + heddle.core.messages (Pydantic)  ← source of truth
                          │
                          │ tools/export_schemas.py
                          ▼
      heddle/schemas/v1/*.schema.json                ← frame + body schemas (draft 2020-12)
      heddle/schemas/v1/fixtures/                    ← valid/invalid wire messages + manifest.json
                          │
                          │ vendored via tools/sync_schemas.py
                          ▼
      heddle-sdk/schemas/v1/ (schemas + fixtures)    ← vendored copy
      heddle-sdk/schemas/manifest.json               ← upstream commit + hashes
                          │
                          ├─► dotnet/src/Heddle.Sdk/Wire.cs, Models.cs                  (.NET)
                          ├─► swift/Sources/HeddleActor/Wire.swift, Models.swift        (Swift)
                          └─► jvm/core/src/main/kotlin/heddle/sdk/Wire.kt, Models.kt    (JVM)
```

The Python Pydantic models are authoritative. The JSON Schema files are
the *interchange* format, and the fixtures are the *behavioral* contract:
an implementation conforms when it gives the runtime's verdict on every
fixture, at the layer the fixture names (`frame`, `body`, `dispatch`). The
language codecs are written by hand and held to the fixtures by each SDK's
test suite; heddle's `tests/test_wire_fixtures.py` holds the Python runtime
to the same files.

## NATS subject conventions

These names are part of the contract — exact bytes, same in every SDK.

| Subject | Purpose | Direction |
|---|---|---|
| `heddle.goals.incoming` | Top-level goals for orchestrators | client → orchestrator |
| `heddle.tasks.incoming` | Tasks awaiting routing | producer → router |
| `heddle.tasks.{worker_type}.{tier}` | Task delivery to workers | router → worker queue group |
| `heddle.tasks.dead_letter` | Unroutable or rate-limited tasks | router → dead-letter consumer |
| `heddle.results.{parent_task_id}` | Results from a worker, addressed to the task's parent | worker → orchestrator or standalone caller |
| `heddle.results.default` | Results for standalone tasks (where `parent_task_id` is null) | worker → caller |
| `heddle.control.reload` | Config hot-reload broadcast | control-plane → workers |

The worker always publishes to `heddle.results.{parent_task_id or "default"}` — that is the wire-level form. For orchestrator-dispatched tasks the orchestrator sets `parent_task_id == goal_id`, so orchestrator code subscribes to `heddle.results.{goal_id}` in practice; the underlying subject is still parameterized by `parent_task_id` on the worker side. The canonical form for SDK and foreign-actor docs is `parent_task_id`.

## Queue groups

| Worker class | Queue group |
|---|---|
| Python `LLMWorker` / `ProcessorWorker` | `workers-{worker_type}` |
| Foreign processor workers (SDK) | `processors-{worker_type}` |

Both subscribe to the same `heddle.tasks.{worker_type}.{tier}` subject; the
distinct queue-group names mean Python and foreign processors form
separate consumer pools and the router can be informed by deployment
which kind is available.

## Control subjects

Control subjects carry **out-of-band signals to running actors** —
hot-reload broadcasts, future shutdown signals, future health pings.
They are deliberately separate from the framed actor messages
(`TaskMessage` / `TaskResult` / `OrchestratorGoal` bodies):

| | Actor messages | Control subjects |
|---|---|---|
| Subject prefix | `heddle.tasks.*`, `heddle.results.*`, `heddle.goals.*` | `heddle.control.*` |
| Payload | `WireEnvelope` frame + typed body, schema-declared | Currently raw dicts; not in `schemas/v1/` |
| Validated by | Two-step frame/body parse; `core.contracts` shallow validation of worker I/O | Publisher discipline — no validator runs |
| Direction | Actor-to-actor | Control plane → actors (fanout) |

### Reserved control subjects today

| Subject | Payload shape (today) | Owner | Notes |
|---|---|---|---|
| `heddle.control.reload` | `{"action": "reload"}` (raw dict, not validated) | `heddle.workshop.app_manager` (`notify_reload`) | Best-effort fanout; receivers (any `BaseActor`) call `on_reload()` (default no-op). |

### Why no schema today

The control plane is exactly one subject with one payload shape. A
typed `ControlMessage` envelope is the right move *if and when* the
control plane grows beyond one or two signals — at that point the
typo-cost and the cost of "publisher discipline" exceed the cost of
maintaining a typed envelope. Until then the raw-dict shape is
deliberately lightweight; receivers branch on `data.get("action")`
without claiming the wire contract is typed.

### When to promote to a typed envelope

If you add a second control signal that needs structured fields
(e.g. a `{"action": "shutdown", "grace_seconds": 10}` or a
`{"action": "health_ping", "request_id": "..."}`), promote the
control payload to a Pydantic envelope at that point. Steps:

1. Add `ControlMessage` to `heddle.core.messages` with `action: str`
   plus per-action fields as a discriminated union (or open
   metadata dict).
2. Export the schema via `tools/export_schemas.py`.
3. Update publishers (`workshop/app_manager.py:notify_reload` and
   peers) to construct + validate `ControlMessage` instances.
4. Update `BaseActor._run_control_listener` to parse via the
   envelope's `model_validate`.
5. Vendor downstream into `heddle-sdk` and update SDK `Subjects`
   helpers if foreign actors will subscribe to control too.

Today this is **deliberately deferred** — the control plane hasn't
demonstrated the growth that justifies the typed-envelope cost.

## Reserved middleware lane: underscore-prefixed wire keys

The wire envelope has two addressable surfaces:

1. **Application contract** — the frame's declared fields and the body
   models in `heddle.core.messages`, with the matching JSON Schemas in
   `schemas/v1/`. Application code reads and writes these fields.
   Strictly typed; changes follow the workflows in this document.
2. **Middleware lane** — top-level keys on the `WireEnvelope` frame whose
   names **start with an underscore**. Owned by tagged middleware
   modules, not application code. The frame schema admits them with
   `patternProperties: {"^_": {}}` (any value) but declares no
   individual key. Senders MAY include them; receivers MUST tolerate
   their presence without validating their contents; application code
   SHOULD NOT read or write them directly. Lane keys live only on the
   frame, never inside a body.

Modern messaging stacks all separate these lanes (HTTP body vs
traceparent header; Kafka body vs headers; gRPC message vs metadata;
CloudEvents typed fields vs extensions map). Heddle's wire envelope
is a single JSON object, so the underscore-prefix convention is what
distinguishes the lanes within one object. The rule is
formalized as **Invariant #22** in the framework documentation (see
**[`heddle/docs/DESIGN_INVARIANTS.md`](../../heddle/docs/DESIGN_INVARIANTS.md#22-middleware-lane)**).

### Why this matters

The pattern lets new middleware concerns (tracing, correlation,
tenant tagging, etc.) ride on the existing envelope without expanding
the typed contract or breaking forward-compatibility. Application
schemas stay focused on what application code reads/writes;
middleware evolves on its own cadence.

### Reserved keys today

| Key | Owner | Spec |
|---|---|---|
| `_trace_context` | `heddle.tracing.otel` | W3C Trace Context (`traceparent` / `tracestate` headers, dict-shaped) |

Adding a new reserved key requires:

1. A tagged middleware module that owns the read/write of the key
   (e.g. `heddle.X.inject_X()` / `heddle.X.extract_X()`).
2. An update to this table.
3. An update to the allowlist in
   `heddle/tools/check_envelope_convention.py` (the mechanical
   enforcement of the convention).
4. Mention in `heddle/CHANGELOG.md` under `[Unreleased]` —
   middleware-lane additions are behavioural changes for downstream
   consumers.

### Rules

- **Application Pydantic models** (the frame and the bodies) MUST NOT
  declare fields whose names start with `_`. The middleware lane is
  reserved.
- **JSON Schemas** in `schemas/v1/` MUST NOT declare properties whose
  names start with `_`. Middleware-lane fields are intentionally
  unschema'd to preserve forward compatibility.
- **The frame schema is strict and carves the lane out.**
  `wire_envelope.schema.json` sets `additionalProperties: false` (a
  misspelled frame field is rejected) together with
  `patternProperties: { "^_": {} }`, so `_` keys always pass. Any
  schema that sets `additionalProperties: false` MUST carry the same
  carve-out. **Body schemas stay open**: receivers accept unknown body
  keys, which is how bodies grow by optional fields.
- **Middleware modules** (those listed in the allowlist above) MUST
  only read and write `_`-prefixed keys on the wire carrier. Reading
  or writing a non-`_` key on the carrier is a violation.
- **Every actor, in any language, MUST propagate underscore-prefixed
  keys unchanged** (Invariant #22): a worker copies the inbound task
  frame's lane onto its result frame; the router republishes the
  inbound frame; an orchestrator copies a goal's lane onto the subtasks
  it dispatches and onto the final result. SDKs carry lane values as
  opaque JSON — they don't parse or modify them — and MUST NOT reject
  frames that include them.

### Enforcement

Convention durability is enforced by three mechanisms, in order of
strength:

1. **Lint** — `heddle/tools/check_envelope_convention.py` runs in CI
   and rejects: Pydantic models declaring `_*` fields; middleware
   modules touching non-`_*` carrier keys; schemas declaring `_*`
   properties; schemas setting `additionalProperties: false` without
   the underscore carve-out.
2. **Tests** — `heddle/tests/test_envelope_convention.py` pins the
   runtime contract: middleware fields round-trip through Pydantic
   without rejection or contamination of the typed envelope. The
   conformance fixture `task_message_middleware_lane.json` holds every
   SDK to the same rule.
3. **This document** — the human-readable rule, for new contributors
   and reviewers.

Drift on any of the three layers is recoverable but visible.

## When the contract changes

The frame and core body fields were **locked on 2026-11-06** (Heddle-Platform
workspace, session K, decision 3): any field change below needs a new
recorded decision first.
New cross-cutting needs ride the Middleware Lane instead.

### Adding a new optional body field

1. Add the field to the relevant body model in `heddle.core.messages`
   with a default value.
2. Regenerate the schemas (`tools/export_schemas.py`) and add or update
   fixtures in `heddle/schemas/v1/fixtures/` (and `manifest.json`).
3. Run `python tools/sync_schemas.py --update --upstream ../heddle` from
   `heddle-sdk` to vendor the new schemas and fixtures.
4. Add the field to the .NET, Swift, and JVM bodies and codecs. Every SDK
   must pass every fixture, including frames that omit the field.
5. Update `docs/foreign-actors.md` in heddle if the field is observable
   to processor workers.
6. Run `/heddle-contract-sync` and `/heddle-preflight` in both repos.

### Adding a required body field, or changing a body's meaning — new `payload_type`

Within v1, bodies grow only by optional fields with defaults (see
`heddle/schemas/v1/fixtures/README.md`). A new required field, a removed
field, or a changed meaning is breaking: old receivers reject messages
from new producers. Define a new `payload_type` (for example
`core.TaskMessageV2`) instead of editing the existing body.

### Changing the frame

Adding, renaming or removing a frame field is a v2 conversation
(`schemas/v2/`): every SDK's frame codec changes. Open an ADR in
`warp-design` or a discussion before implementing.

### Adding a new subject

1. Decide the name following existing patterns. The convention is
   `heddle.<topic>.<sub>`.
2. Add it to `heddle/docs/ARCHITECTURE.md` (NATS subjects table) and to
   `heddle-workspace/anchors/CONTRACT_MAP.md` (this file).
3. Add it to each SDK's `Subjects` helper, byte-identical.
4. If the subject carries a new body, register a new `payload_type`,
   export its schema and add fixtures before any SDK uses it.

## Verification

| Check | Command | Where |
|---|---|---|
| Schemas and fixtures exported, no drift | `uv run python tools/export_schemas.py --check` | `heddle/` |
| Python runtime vs fixtures (including the I-JSON text rules) | `uv run pytest tests/test_wire_fixtures.py` | `heddle/` |
| Lane convention lint | `uv run python tools/check_envelope_convention.py` | `heddle/` |
| Vendored schemas and fixtures match manifest | `python tools/sync_schemas.py --check` | `heddle-sdk/` |
| Vendored copy matches upstream checkout | `python tools/sync_schemas.py --check-upstream --upstream ../heddle` | `heddle-sdk/` |
| .NET contract + fixture tests | `dotnet test dotnet/tests/Heddle.Sdk.Tests/Heddle.Sdk.Tests.csproj` | `heddle-sdk/` |
| Swift contract + fixture tests | `swift test --package-path swift` | `heddle-sdk/` |
| JVM contract + fixture tests | `./jvm/gradlew -p jvm test` | `heddle-sdk/` |
| Whole preflight | `/heddle-preflight` | anywhere |
