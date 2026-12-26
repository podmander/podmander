--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Podmander.Types;

package Podmander.Controller.Repository.Agent is

   type Agent_Repository (<>) is new Repository with private;

   function Bind
     (Connection : aliased in out Database.DB_Handle) return Agent_Repository;
   --  The connection must outlive the repository.

   procedure Register
     (Self : Agent_Repository; Agent : Podmander.Types.Agent_Info);
   -- Persist a newly enrolled agent. Raises Database_Error with
   -- Constraint_Violation if an agent with the same name already exists.

   procedure Touch
     (Self : Agent_Repository; Agent : Podmander.Types.Agent_Info);
   -- Update an agent's last_seen timestamp. Called on each heartbeat.
   -- Raises Database_Error with Not_Found if the agent does not exist.

   procedure Set_State
     (Self : Agent_Repository; Agent : Podmander.Types.Agent_Info);
   -- Update an agent's connection state.
   -- Raises Database_Error with Not_Found if the agent does not exist.

   function Load_All
     (Self : Agent_Repository) return Podmander.Types.Agent_Maps.Map;
   -- Return all persisted agents as an in-memory map.

   procedure Remove
     (Self : Agent_Repository; Agent : Podmander.Types.Agent_Info);
   -- Remove an agent from the database. No-op if the agent does not exist.

private

   type Agent_Repository (Connection : not null access Database.DB_Handle) is
     new Repository (Connection)
   with null record;

end Podmander.Controller.Repository.Agent;
