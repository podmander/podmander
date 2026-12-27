# ADR-0046: Bound Controller repositories

**Date**: 2026-12-26

## Context

Controller repositories hide SQL, but passing a SQLite handle to every
operation still makes callers deal with the connection while working with
domain objects. The connection matters when writes must succeed or fail
together. For example, Stack Submission registers a Service and updates the
Service Catalog in one transaction on the same connection.

## Decision

Use one bound interface for each Controller repository. The caller binds a
short-lived repository to an existing connection, then uses its domain
operations without passing the handle again.

Each concrete repository lives in a child of `Podmander.Controller.Repository`
and extends its abstract limited tagged type.
The base holds a non-null reference to the borrowed connection and provides
query preparation and change counts to its children. Each child owns its SQL
and row mapping.

The Controller owns the connection. When an operation needs a transaction
across repositories, the caller binds them to the same connection and controls
the transaction.

## Consequences

### Positive

- Domain logic can receive a repository without receiving the database handle.
- The base type enforces the same borrowing rule for every concrete repository.

### Negative

- Binding requires an aliased handle. The repository must not outlive it.

### Neutral

- `Podmander.Database` handles connection lifecycle, migrations, and the
  transaction operations used by callers. Repositories do not start, commit,
  or roll back transactions.

## Alternatives Considered

- **Bound generic package:** Keeps the borrow local without an aliased handle,
  but callers must instantiate a package to select a connection. A repository
  object can be passed directly to code that needs it.
- **Unbound package:** Keeps the connection visible at every call and offers
  no shared repository type.

## References

- [ADR-0035: Database layer design](0035-database-layer-design.md)
- [ADR-0037: Database-only state access](0037-database-only-state-access.md)
- [Controller codemap](../../src/controller/codemap.md)
