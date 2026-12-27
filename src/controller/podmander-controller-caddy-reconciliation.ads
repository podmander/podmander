--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Podmander.Database;

package Podmander.Controller.Caddy.Reconciliation is

   procedure Reconcile (DB : aliased in out Database.DB_Handle);
   --  Ensure Components for Ingress Nodes and reconcile each Component's
   --  desired Configuration Version in a separate per-Node transaction.

end Podmander.Controller.Caddy.Reconciliation;
