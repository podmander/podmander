--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

--  The Supervisor reconciles Service Catalog placement and deployment and
--  derives desired Caddy Configuration Versions for Ingress Nodes.

with Podmander.Control_Channel;
with Podmander.Database;

package Podmander.Controller.Supervisor is

   procedure Tick
     (DB   : aliased in out Podmander.Database.DB_Handle;
      Chan : in out Podmander.Control_Channel.Channel);
   --  Schedule unscheduled Catalog Entries (First_Available strategy), ensure
   --  Caddy Components for Nodes assigned Ingress Services and reconcile their
   --  desired Caddyfiles, then deploy pending entries via Chan.

   procedure Recover (DB : aliased in out Podmander.Database.DB_Handle);
   --  Startup convergence: reset catalog entries left In_Progress by a
   --  previous crashed controller back to Pending so they are redeployed.
   --  Call once before the poll loop begins.

end Podmander.Controller.Supervisor;
