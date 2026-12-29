# Caddy Configuration Reconciliation

Implementation contract for Forgejo issue #207. This specification implements
ADR-0045 and excludes drift repair, ingress failover, external probes, and
operator rollback.

## Scope and invariants

- Each Node that hosts Ingress-bearing Services has its own Caddy Component.
  There is no fleet-wide Ingress Node selection or lock.
- Ingress does not affect scheduling. First Available assigns only Service
  Catalog Entries without a Node. Ordinary updates keep the existing Node,
  even when it is unavailable (#227). Moving a Service requires removing and
  deploying it anew; an update does not migrate it.
- The operator makes each Ingress Node publicly reachable and points its
  hostnames at it. Podmander does not enforce Node eligibility in the MVP.
  Nodes serve distinct public hostnames; there is no shared TLS state.
- Caddy routes come only from Service Catalog Entries on its own Node whose
  `current_version` deployed successfully. `target_version` never creates a
  route. A failed Service update leaves the current Version's route in place.
- A Caddy apply failure does not roll back Service deployment or placement.
- At most one Caddy Apply Attempt may be non-terminal (`Prepared` or `Sent`)
  across the fleet at a time. Versions, availability, and delivery safety are
  tracked independently for each Component.

## Persistent model

### Caddy Component

One row per Node with a Caddy Component. It stores the Node identity, the
latest desired Version, and the last confirmed active Version. Availability and
delivery safety are separate states: availability is `Available` or
`Unavailable`; delivery safety is `Ready` or `Frozen`.

Availability becomes `Unavailable` when no registered Agent serves the
Component's Node. `Frozen` means an Attempt is `Unknown` or `Rollback_Failed`,
or that a predecessor mismatch exposed unexpected active bytes. A returning
Agent changes availability only; it never clears `Frozen`.

Deleting a Node referenced by a Caddy Component tombstones the Node record. The
Component retains its identity and history and becomes unavailable. Ordinary
Agent registration cannot revive a tombstoned Node. Deleting one Node does not
reassign Services or change other Components.

### Caddy Configuration Version

An immutable Infra Version scoped to one Caddy Component. It stores a monotonic
Version number, canonical Caddyfile bytes, SHA-256 lowercase-hex content hash,
source (`reconcile`), and lineage to the prior successful Version. It has no
mutable apply outcome.

The controller creates a Version when canonical bytes differ from the latest
Version, regardless of that Version's previous Attempt outcome. A changed
Version after a normal failure is a new desired state, not a retry.

### Caddy Apply Attempt

A durable delivery record with a database-generated monotonic Attempt ID.
It stores the Configuration Version, expected predecessor hash, send timestamp,
deadline, terminal outcome, active hash after the attempt when known, failure
stage, and diagnostic.

Attempt states are `Prepared`, `Sent`, `Applied`, `Failed`, `Unknown`, and
`Rollback_Failed`. `Prepared` and `Sent` are non-terminal. `Unknown` is
controller-generated; the Agent never emits it. `Not_Delivered` is not an
Attempt state: it is the Component's unavailable availability state before a
command exists.

| From | To | Controller transaction |
| ---- | -- | ---------------------- |
| `Prepared` | `Sent` | Send succeeds; persist the 30-second deadline. |
| `Prepared` | `Failed` | Initial send fails; record controller-only `Delivery` stage. |
| `Sent` | `Applied` | Matching result confirms candidate hash; set it as known active and keep safety `Ready`. |
| `Sent` | `Failed` | Matching result reports the expected predecessor hash; retain that Version as known active. |
| `Sent` | `Failed` | Matching result reports a trustworthy but unexpected active hash, including `Stale_Predecessor`; persist the observed hash and set safety `Frozen`. |
| `Sent` | `Rollback_Failed` | Matching result lacks a trustworthy active hash; set safety `Frozen`. |
| `Sent` | `Unknown` | Deadline expires; set safety `Frozen`. |
| `Unknown` | `Applied` | Matching late result confirms candidate hash; set it as known active and clear `Frozen`. |
| `Unknown` | `Failed` | Matching late result confirms the expected predecessor hash; retain it as known active and clear `Frozen`. |
| `Unknown` | `Failed` | Matching late result reports a trustworthy but unexpected active hash; persist the observed hash and keep safety `Frozen`. |
| `Unknown` | `Rollback_Failed` | Keep safety `Frozen`. |

A `Failed` result with an absent or unexpected active hash, including
`Stale_Predecessor`, sets safety `Frozen` rather than following the ordinary
`Failed` transition. The exception is a first-install `Failed` result with no
expected predecessor and no active hash: it confirms a known empty Caddy state,
leaves `known_active_version` null, and keeps safety `Ready`. An Agent that
cannot establish the active state must not report it as known empty.

### Persistence contract (#211)

- Opening a fresh database or upgrading a populated schema-16 database makes
  the Caddy repository usable. Upgrading preserves existing Node and Service
  Catalog data and does not create Caddy Components. Reopening does not reapply
  the migration or reset Caddy state.
- The repository can initialise and load one Caddy Component for an existing
  Node. Initialising it again returns the existing Component without resetting
  it. A new Component starts `Unavailable` and `Ready`, with no desired or
  confirmed active Version. Updating one of the four fields leaves the others
  unchanged. A Version reference must belong to that Component.
- Appending a Configuration Version allocates the next number for its
  Component, starting at 1, and preserves its content bytes, hash, source,
  and optional lineage. Existing Versions cannot be changed through the
  repository. The caller supplies the bytes, hash, and prior successful
  Version, if any; the repository does not select eligible routes or decide
  when bytes changed.
- Preparing an Apply Attempt assigns a database-generated ID greater than
  earlier Attempt IDs, including after a reopen. The repository can load the
  Attempt by ID and persist its send and result fields. Absent predecessor,
  timestamp, deadline, active hash, failure stage, and diagnostic values
  remain absent rather than being replaced with zero or empty text. An update
  does not change the Attempt's identity, Configuration Version, or expected
  predecessor.
- SQLite rejects a write that would leave more than one `Prepared` or `Sent`
  Attempt, even across different Components. Rejection leaves the
  existing Attempt intact. A terminal Attempt does not occupy that slot.

The repository owns durable state, not the decisions about placement, Node
liveness or deletion, rendering, delivery, deadlines, or result correlation.
Those are separate tickets. The repository must allow callers to combine its
writes within a Controller transaction.

Test repository behaviour through its public operations against real SQLite.
Use a file-backed database for upgrade and reopen scenarios. Test the SQLite
guard at the database seam as well: rejection through the repository alone
would not establish that SQLite enforces the rule.

#### Repository design

`Podmander.Controller.Caddy` defines the domain types.
`Podmander.Controller.Repository.Caddy` implements their persistence.
The caller binds a repository to its connection for the operation. The
repository does not own the connection, commit the caller's transaction, or
retain loaded objects. The three stored entities share ownership and integrity
rules, but loading one does not load its history.

| Domain noun | Identity and responsibility |
| --- | --- |
| Node | Existing Controller entity. Caddy references it; the repository does not create or select Nodes. |
| Caddy Component | Identified by its Node ID. Holds availability, delivery safety, and independent desired and known-active Version references. |
| Caddy Configuration Version | Identified by the Component's Node ID and a distinct positive Version number. Owns the immutable content, hash, source, and optional lineage. The same Version number on another Component identifies a different Version. |
| Caddy Apply Attempt | Identified by a distinct, database-generated Attempt ID. Refers to one Configuration Version and holds its expected predecessor and mutable delivery facts. It records an outcome without changing the Version. |

Represent availability, safety, and Attempt state as separate types. A missing
Version reference, hash, timestamp, failure stage, or diagnostic is explicit;
it is not encoded as a sentinel. Hashes, timestamps, and diagnostics are values,
not independent entities.

`Ensure_Component (Node_Id)` and `Load_Component (Node_Id)` on a bound
repository return a `Caddy_Component` snapshot. Its fields are `Node_Id`,
`Availability`, `Safety`, `Desired_Version`, and `Known_Active_Version`.
`Ensure_Component` is idempotent and accepts only an existing Node;
`Load_Component` does not write and reports `Not_Found` when absent, following
the Controller's `Database_Error` convention.

Extend the interface as each later test needs it:

- Set each Component field independently. To change several fields or also
  change an Attempt, the Controller groups writes in its own transaction.
- Append and load Versions; do not expose Version update or delete. A caller
  supplies lineage in the same Component's history. Appending does not move the
  desired or known-active reference.
- Prepare and load Attempts, record send timestamps and deadlines, and record
  outcomes and their evidence without overwriting previously recorded send
  facts. `Unknown` releases the non-terminal slot but remains correctable by
  a later correlated result. A free slot is not permission to deliver while
  the Component is `Frozen`. The Controller, not the repository, decides if
  a late result may change the Component's known-active reference.

For example, the Component may desire Version 3 while Version 1 is known active
and a failed Attempt for Version 2 remains on record. Updating any of those
facts must not implicitly rewrite the others.

## Route rendering

### Component initialization (#213)

After scheduling unassigned Catalog Entries, the Supervisor initializes a
Caddy Component for any assigned Node with Ingress in a target or current
Service Version. A Node does not need a registered Agent to get a Component.
Entries without an assigned Node or without Ingress do not create Components.
An existing Component is left unchanged, including when its last Ingress
route is removed. Initialization does not create a Configuration Version.

### Rendering (#215)

The Supervisor reconciles each Node independently whenever its eligible route
set changes: a current Service Version deploys, is removed, or is lost. Until
an Ingress-bearing Version deploys successfully, that Service contributes no
route. An assigned Catalog Entry's `current_version` is the record of its
last successful deployment even when the entry itself is `Pending`,
`In_Progress`, or `Failed`. Losing contact with the Agent does not remove that
Version or its routes.

The renderer accepts one Node's routes as normalized hostname and published host
port pairs. It sorts them by hostname in lexical order, independent of input
order. Output uses LF line endings, no global block, no blank lines between
sites, and a final LF. Each site block is:

```caddyfile
example.com {
    reverse_proxy 127.0.0.1:8080
}
```

The loopback port is the Ingress Named Port's published host port. With no
eligible routes, the canonical Caddyfile is:

```caddyfile
http:// {
}
```

This valid, no-route Caddyfile prevents removed routes from remaining active.

Compare the rendered bytes with the Component's latest Configuration Version,
not with the last confirmed active Version. With no existing Version, wait
until there is at least one eligible route. Otherwise, append a Version only
when the bytes change, including when removing the final route. Append the
Version and set it as desired in the same Controller transaction. The new
Version's predecessor is the last confirmed active Version, if any.
Reconciliation does not change the confirmed active reference or create an
Apply Attempt.

The Service Catalog supplies resolved routes from each Node's current Service
Versions. The Caddy generator owns serialization, not route eligibility. The
Controller reconciles existing Components, including Nodes with no routes, so
removing the last route can publish a no-route Version.

An invalid route snapshot or a failed Version write leaves the affected
Component's history and desired pointer unchanged. Other Components can
still reconcile.

## Reconciliation and delivery

1. Reconcile each affected Component's local route snapshot using the rendering
   and version rules above.
2. If a Component's Node has no registered Agent, set its availability to
   `Unavailable`; retain its desired Version and create no Attempt for it.
3. When that same Node registers, set availability to `Available`. A Component
   is eligible for delivery when it is `Available` and `Ready`, its desired
   Version has no Attempt, and the fleet-wide slot is free. This is first
   delivery, not a retry.
4. If any Attempt is `Prepared` or `Sent`, persist changed desired Versions on
   any Component but do not create or send another Attempt until it reaches a
   terminal outcome. Recovery resolves or first-sends the existing `Prepared`
   Attempt first.
5. Persist a `Prepared` Attempt before any ZeroMQ send. If the last confirmed
   active Version is available, carry its hash as `expected_previous_hash`. For
   the first apply, the predecessor is absent and the Agent requires no managed
   committed file.
6. After a successful send, move the Attempt to `Sent` and persist a deadline 30
   seconds later. An initial send failure becomes `Failed` at `Delivery`.
   Controller restart resends a recovered `Prepared` Attempt with the same
   Attempt ID. If that recovered resend fails, it becomes `Unknown` and freezes
   delivery because the earlier send may have reached the Agent. Expired `Sent`
   Attempts also become `Unknown`.
7. A `Failed` Attempt leaves the prior confirmed Version active. The same desired
   bytes do not create or deliver another Version. A later different Version may
   be delivered if the predecessor remains known.
8. An `Unknown` or `Rollback_Failed` Attempt sets safety to `Frozen`. A result
   with `Stale_Predecessor` also freezes delivery when its active hash differs
   from the last confirmed active hash. The controller may persist later desired
   Versions for that Component but sends none to it until remediation resolves
   its state. This freeze does not prevent delivery to other Nodes.

## Protocol contract

`Caddy_Config_Command` and `Caddy_Config_Result` are controller-to-Agent and
Agent-to-controller messages respectively. Reuse the existing ZeroMQ/CURVE
transport and JSON `kind` registry. Dispatch each type to its own handler
operation, not to a shared configuration-update handler. #212 ends at typed
dispatch; Agent apply (#216) and Controller delivery and confirmation (#217)
remain separate.

### Framing and values

- Each Caddy message has exactly one UTF-8 JSON object payload frame after the
  existing routing envelope. Reject extra payload frames for Caddy messages.
  Legacy message framing is unchanged. #212 adds no Caddyfile size limit.
- Property names and string literals are case-sensitive. Reject missing
  required properties, wrong types, and `null` for any known property.
  Omission is the only representation of absence; an empty string is not
  absence. Ignore unknown properties in otherwise valid JSON.
- Reject duplicate top-level `kind` keys before routing any message. Reject
  all duplicate top-level keys in Caddy messages, including unknown keys and
  names that become equal after JSON unescaping. Legacy handling of keys
  other than `kind` is unchanged.
- An ID is a JSON integer token in `1..2147483647`. Reject strings,
  fraction or exponent notation, and numbers outside that range. A hash is
  a JSON string of exactly 64 lowercase hexadecimal characters (`0-9a-f`),
  representing SHA-256.

A literal NUL is not valid in a JSON payload. To represent NUL in a JSON string,
send `\u0000`. #212 keeps `czmq_ada`'s text-frame reader and GNATCOLL's JSON
unescaper; it does not change how those libraries handle malformed input.

### Caddy_Config_Command

| Property | Wire value | Presence and meaning |
| --- | --- | --- |
| `kind` | String | Required: `caddy_config_command`. |
| `attempt_id` | ID | Required: monotonic Apply Attempt ID. |
| `configuration_version` | ID | Required: monotonic Caddy Configuration Version number for the Component. |
| `content` | String | Required: exact UTF-8 Caddyfile bytes after JSON decoding. |
| `candidate_hash` | Hash | Required: hash of `content` as supplied by the Controller. |
| `expected_previous_hash` | Hash | Required on replacement: last confirmed active hash. Omit for a first apply. |

The Controller produces the Caddyfile as valid UTF-8. The codec preserves
`content` without Unicode normalization, line-ending conversion, or Caddy
syntax validation. The Agent checks the content hash after dispatch so it
can return a correlated `hash_mismatch` Result. It also checks the predecessor
against its local state; the codec cannot determine whether a Command is a
first apply.

### Caddy_Config_Result

| Property | Wire value | Presence and meaning |
| --- | --- | --- |
| `kind` | String | Required: `caddy_config_result`. |
| `attempt_id` | ID | Required: copy from Command. |
| `configuration_version` | ID | Required: copy from Command. |
| `candidate_hash` | Hash | Required: copy from Command. |
| `outcome` | String | Required: `applied`, `failed`, or `rollback_failed`. |
| `active_hash` | Hash | Conditional: observed active hash after the attempt. |
| `failure_stage` | String | Conditional: `hash_mismatch`, `stale_predecessor`, `validation`, `replacement`, `activation`, `health_check`, or `rollback`. |
| `diagnostic` | String | Optional on failure: up to 4096 UTF-8 bytes after JSON decoding. |

| `outcome` | `active_hash` | `failure_stage` | `diagnostic` |
| --- | --- | --- | --- |
| `applied` | Required; equals `candidate_hash` | Omitted | Omitted |
| `failed` | Optional | Required; any listed stage except `rollback` | Optional |
| `rollback_failed` | Omitted | Required; exactly `rollback` | Optional |

`activation` covers both first start and later reload. The diagnostic can name
the action that failed. Retain the existing stored stage value for `Reload`;
no migration is needed. `Delivery` is Controller-only and has no wire value.

For `failed`, an omitted `active_hash` means the Agent verified that no
managed configuration is active. It does not mean the active state is unknown;
#216 and #217 own the handling of an observation the Agent cannot establish.
The codec checks the table, not the Attempt's state or expected predecessor.
The Controller checks that the IDs and candidate hash match persisted data and
that the authenticated sending Agent resolves to the Attempt's Component
Node. Duplicate terminal Results are no-ops. A matching late Result may resolve
only its `Unknown` Attempt and never replaces a newer Component active pointer.

The Agent supplies valid UTF-8 diagnostic text and truncates it to the longest
prefix of at most 4096 bytes that ends at a UTF-8 character boundary. It does
this before saving the terminal receipt so replays carry the same diagnostic.
The codec relies on the producers for valid UTF-8 and rejects over-limit
diagnostics without truncating them. An omitted diagnostic and a present
empty diagnostic are distinct on either failure outcome.

### Rejection and verification

The decoder reports malformed messages as `Decode_Error`. The receiving loop
logs and drops them without dispatching, sending a Caddy reply, or stopping.
Include the Agent receive-loop correction so the handler covers errors raised
while decoding, not just errors raised once dispatch begins.

The existing GNATCOLL object reader keeps the last value for duplicate keys.
Check uniqueness before that information is lost. Reuse shared parsing where
it can enforce these rules; revisit the scope before adding a second parser.

Test through public encode, decode, and dispatch with real CZMQ message
frames. Use representative fixtures for each invariant:

- Decode hand-written JSON and inspect encoded properties against the tables,
  independently of round-trip tests. Cover both message kinds, both
  predecessor forms, and all three outcomes. Verify exact UTF-8 Caddyfile
  bytes with multibyte and escaped characters and that each kind reaches
  only its dedicated handler.
- Reject invalid IDs, types, enum spellings, hashes, `null`, missing required
  fields, and inconsistent Result combinations. Accept an unknown property;
  reject duplicate `kind` before routing and duplicate Caddy properties,
  including escape-equivalent names. Reject an extra Caddy payload frame.
- Verify a valid 4096-byte diagnostic with multibyte text, rejection above
  the limit, and preservation of empty versus omitted diagnostics. Use a
  multibyte character crossing the limit to check truncation at the producer
  boundary when #216 adds production and replay.
- Verify the Agent drops malformed input and receives a subsequent valid
  message. A well-formed Command with a mismatching content hash still
  dispatches so the apply flow can report the mismatch.

## Agent apply transaction

The Agent manages `/etc/podmander/caddy/Caddyfile`, a retained prior committed
Caddyfile, and a durable apply journal. Journal and backup writes are fsynced
before replacement. A one-shot recovery step runs before
`podmander-caddy.service` starts and before the Agent handles another command.
An incomplete journal restores and reloads the prior committed Caddyfile. If no
prior committed file exists, recovery removes the candidate and stops Caddy.

The Agent also retains the latest terminal Apply Attempt receipt: Attempt ID,
Configuration Version, candidate hash, and exact Result. It fsyncs that receipt
before sending the Result. A duplicate matching command replays the receipt
without another validation, replacement, reload, or health check.

For a command, the Agent:

1. hashes received bytes and rejects a candidate-hash mismatch;
2. returns idempotent `Applied` if the committed file already has the candidate
   hash;
3. otherwise compares the committed file to `expected_previous_hash` and rejects
   a mismatch as `Stale_Predecessor` without mutation;
4. validates the candidate in a network-disabled ephemeral container using the
   same pinned Caddy image as the Quadlet;
5. fsyncs the candidate, journal, and their parent directories; every later
   rename or removal is followed by an fsync of its parent directory;
6. atomically replaces the managed Caddyfile, then starts
   `podmander-caddy.service` for the first apply or reloads it for later applies;
7. confirms that the systemd service remains active, fsyncs the committed journal
   state, and returns `Applied` with the candidate hash;
8. on replacement, start, reload, or health-check failure, restores and reloads
   prior committed file; successful restoration returns `Failed` with the prior
   active hash, while failed restoration returns `Rollback_Failed` without an
   active hash;
9. for a first-install failure with no prior committed file, removes the
   candidate, stops `podmander-caddy.service`, and returns `Failed` without an
   active hash only after both cleanup actions succeed; cleanup failure returns
   `Rollback_Failed` and leaves delivery frozen.

## Deferred behavior

The following remain outside #207: external serving probes, heartbeat hash
reporting, drift detection, automatic repair, operator rollback, retry policy
beyond first delivery after Node return, ingress Node eligibility labels,
cross-Node proxying, shared hostnames and certificates, and automatic Ingress
failover.
