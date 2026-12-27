--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

--  The Scheduler creates or updates service_catalog entries to schedule
--  a service for deployment. Node selection is delegated to the injected
--  Scheduling Strategy; the Scheduler owns only persistence.

with Podmander.Controller.Repository.Agent;
with Podmander.Controller.Repository.Service_Catalog;
with Podmander.Controller.Strategies;

package Podmander.Controller.Scheduler is

   type Schedule_Error is (None, Database_Error);

   type Schedule_Result is record
      Ok            : Boolean := False;
      Catalog_Entry : Podmander.Controller.Service_Catalog_Entry;
      Error         : Schedule_Error := None;
   end record;

   function Schedule
     (Agents         : Repository.Agent.Agent_Repository;
      Catalog        : Repository.Service_Catalog.Service_Catalog_Repository;
      Service_Id     : Podmander.Controller.Service_Id_Type;
      Target_Version : Podmander.Controller.Service_Version_Type;
      Strategy       : Podmander.Controller.Strategies.Strategy_Type'Class)
      return Schedule_Result;
   --  Create or update a catalog entry for the given service.
   --  Update the target version and set the state to Pending without changing
   --  the current version or any existing Node assignment.
   --  For new and unassigned entries, use the provided Scheduling Strategy.
   --  Leave the entry unassigned if the strategy finds no eligible Node.

end Podmander.Controller.Scheduler;
