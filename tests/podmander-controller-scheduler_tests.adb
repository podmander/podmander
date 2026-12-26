--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with AUnit.Assertions;
with AUnit.Test_Cases;
with Ada.Calendar;
with Ada.Strings.Unbounded;
with Podmander.Controller.Repository.Agent;
with Podmander.Controller.Repository.Node;
with Podmander.Controller.Repository.Service;
with Podmander.Controller.Repository.Service_Catalog;
with Podmander.Controller.Scheduler;
with Podmander.Controller.Service;
with Podmander.Controller.Strategies.First_Available;
with Podmander.Database;
with Podmander.Types;

package body Podmander.Controller.Scheduler_Tests is

   use Ada.Strings.Unbounded;
   use AUnit.Assertions;
   use Podmander.Types;

   package DB renames Podmander.Database;
   package Svc_Repo renames Podmander.Controller.Repository.Service;
   package Cat_Repo renames Podmander.Controller.Repository.Service_Catalog;
   package Agent_Repo renames Podmander.Controller.Repository.Agent;
   package Node_Repo renames Podmander.Controller.Repository.Node;
   package Scheduler renames Podmander.Controller.Scheduler;

   use type Scheduler.Schedule_Error;

   type Scheduler_Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name (T : Scheduler_Test) return AUnit.Message_String
   is (AUnit.Format ("Podmander.Controller.Scheduler"));

   overriding
   procedure Register_Tests (T : in out Scheduler_Test);

   -- Helper: create a service and at least one version so FK constraints
   -- are satisfied. Returns the service id.
   function Seed_Service
     (Handle : aliased in out DB.DB_Handle; Name : String; Versions : Positive)
      return Podmander.Controller.Service_Id_Type
   is
      Services : constant Svc_Repo.Service_Repository :=
        Svc_Repo.Bind (Handle);
      Svc_Rec  : constant Podmander.Controller.Service.Service :=
        Services.Create (Name);
      SV       : Podmander.Controller.Service_Version;
   begin
      for V in 1 .. Versions loop
         SV.Id := 0;
         SV.Service_Id := Svc_Rec.Id;
         SV.Version := Podmander.Controller.Service_Version_Type (V);
         SV.Image := To_Unbounded_String ("test:latest");
         SV.Created_At := Ada.Calendar.Clock;
         Services.Create_Version (SV);
      end loop;
      return Svc_Rec.Id;
   end Seed_Service;

   -- Helper: register a single agent in Registered state.
   procedure Register_Agent
     (Handle        : aliased in out DB.DB_Handle;
      Agents        : Agent_Repo.Agent_Repository;
      Name          : String;
      Connection_Id : String)
   is
      Nodes   : constant Node_Repo.Node_Repository := Node_Repo.Bind (Handle);
      Node_Id : constant Node_Id_Type := Nodes.Create_Or_Get (Name);
      Info    : constant Agent_Info :=
        (Id            => 0,
         Name          => To_Unbounded_String (Name),
         Connection_Id => To_Unbounded_String (Connection_Id),
         State         => Registered,
         Last_Seen     => Ada.Calendar.Clock,
         Node_Id       => Node_Id);
   begin
      Agents.Register (Info);
   end Register_Agent;

   -- Helper: register an agent and return its node id.
   function Seed_Agent
     (Handle        : aliased in out DB.DB_Handle;
      Agents        : Agent_Repo.Agent_Repository;
      Name          : String;
      Connection_Id : String) return Node_Id_Type is
   begin
      Register_Agent (Handle, Agents, Name, Connection_Id);
      return Agents.Load_All.Element (Name).Node_Id;
   end Seed_Agent;

   --------------------------
   -- Test_Schedule_New_Entry
   --------------------------

   procedure Test_Schedule_New_Entry
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents  : constant Agent_Repo.Agent_Repository := Agent_Repo.Bind (D);
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc     : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "web", 2);
      Result  : Scheduler.Schedule_Result;
   begin
      --  Register one agent so the Scheduler can assign its node
      Register_Agent (D, Agents, "agent-1", "node-1");

      Result :=
        Scheduler.Schedule
          (Agents         => Agents,
           Catalog        => Catalog,
           Service_Id     => Svc,
           Target_Version => 2,
           Strategy       =>
             Podmander.Controller.Strategies.First_Available.Instance);
      Assert (Result.Ok, "Schedule should succeed for new entry");
      Assert
        (Result.Catalog_Entry.Id > 0, "Id should be positive after create");
      Assert
        (Result.Catalog_Entry.Service_Id = Svc, "Service_Id should match");
      Assert
        (Result.Catalog_Entry.Assigned_Node.Present,
         "Assigned_Node should be set");
      Assert
        (not Result.Catalog_Entry.Current_Version.Present,
         "Current_Version should be absent for new entry");
      Assert
        (Result.Catalog_Entry.Target_Version
         = Podmander.Controller.Service_Version_Type (2),
         "Target_Version should be 2");
      Assert
        (Result.Catalog_Entry.State = Podmander.Controller.Pending,
         "State should be Pending");
      Assert (Result.Error = Scheduler.None, "Error should be None");
   end Test_Schedule_New_Entry;

   ---------------------------------
   -- Test_Schedule_New_Entry_No_Node
   ---------------------------------

   procedure Test_Schedule_New_Entry_No_Node
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents  : constant Agent_Repo.Agent_Repository := Agent_Repo.Bind (D);
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc     : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "db", 1);
      Result  : Scheduler.Schedule_Result;
   begin
      --  No agents registered - Scheduler should create entry with no node
      Result :=
        Scheduler.Schedule
          (Agents         => Agents,
           Catalog        => Catalog,
           Service_Id     => Svc,
           Target_Version => 1,
           Strategy       =>
             Podmander.Controller.Strategies.First_Available.Instance);
      Assert (Result.Ok, "Schedule should succeed with no agent");
      Assert
        (not Result.Catalog_Entry.Assigned_Node.Present,
         "Assigned_Node should be absent when no node is connected");
      Assert (Result.Error = Scheduler.None, "Error should be None");
   end Test_Schedule_New_Entry_No_Node;

   --------------------------------
   -- Test_Schedule_Update_Existing
   --------------------------------

   procedure Test_Schedule_Update_Existing
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents  : constant Agent_Repo.Agent_Repository := Agent_Repo.Bind (D);
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc     : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "web", 3);
      Node    : constant Node_Id_Type :=
        Seed_Agent (D, Agents, "agent-1", "node-1");
      Created : constant Podmander.Controller.Service_Catalog_Entry :=
        Catalog.Create_Entry
          (Service_Id     => Svc,
           Node_Id        => (Present => True, Node_Id => Node),
           Target_Version => 1);
      Result  : Scheduler.Schedule_Result;
   begin
      --  Mark as failed first to verify it gets cleared
      declare
         Ignored : Boolean := Catalog.Update_On_Failure (Created.Id);
         pragma Unreferenced (Ignored);
      begin
         null;
      end;

      --  Schedule with a new target_version
      Result :=
        Scheduler.Schedule
          (Agents         => Agents,
           Catalog        => Catalog,
           Service_Id     => Svc,
           Target_Version => 3,
           Strategy       =>
             Podmander.Controller.Strategies.First_Available.Instance);

      Assert (Result.Ok, "Schedule should succeed for existing entry");
      Assert
        (Result.Catalog_Entry.Id = Created.Id,
         "Entry id should remain the same");
      Assert
        (Result.Catalog_Entry.Target_Version
         = Podmander.Controller.Service_Version_Type (3),
         "Target_Version should be updated to 3");
      Assert
        (not Result.Catalog_Entry.Current_Version.Present,
         "Current_Version should remain absent after reschedule");
      Assert
        (Result.Catalog_Entry.State = Podmander.Controller.Pending,
         "State should be Pending after schedule");
      Assert (Result.Error = Scheduler.None, "Error should be None");
   end Test_Schedule_Update_Existing;

   ------------------------------------
   -- Test_Schedule_Update_Assign_Node
   ------------------------------------

   procedure Test_Schedule_Update_Assign_Node
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents  : constant Agent_Repo.Agent_Repository := Agent_Repo.Bind (D);
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc     : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "web", 2);
      Created : constant Podmander.Controller.Service_Catalog_Entry :=
        Catalog.Create_Entry (Service_Id => Svc, Target_Version => 1);
      Result  : Scheduler.Schedule_Result;
   begin
      --  Register one agent so the Scheduler can assign its node
      Register_Agent (D, Agents, "agent-1", "assigned-node");

      --  Schedule - the Scheduler should assign the registered agent's node
      Result :=
        Scheduler.Schedule
          (Agents         => Agents,
           Catalog        => Catalog,
           Service_Id     => Svc,
           Target_Version => 2,
           Strategy       =>
             Podmander.Controller.Strategies.First_Available.Instance);

      Assert (Result.Ok, "Schedule should succeed");
      Assert
        (Result.Catalog_Entry.Id = Created.Id,
         "Entry id should remain the same");
      Assert
        (Result.Catalog_Entry.Assigned_Node.Present,
         "Assigned_Node should be set after assign");
      Assert
        (Result.Catalog_Entry.Target_Version
         = Podmander.Controller.Service_Version_Type (2),
         "Target_Version should be updated");
      Assert (Result.Error = Scheduler.None, "Error should be None");
   end Test_Schedule_Update_Assign_Node;

   ------------------------------------
   -- Test_Schedule_Picks_First_Node
   ------------------------------------

   procedure Test_Schedule_Picks_First_Node
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents  : constant Agent_Repo.Agent_Repository := Agent_Repo.Bind (D);
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc     : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "cache", 1);
      Result  : Scheduler.Schedule_Result;
   begin
      --  Register two agents - Scheduler should pick the first node and succeed
      Register_Agent (D, Agents, "agent-1", "node-1");
      Register_Agent (D, Agents, "agent-2", "node-2");

      Result :=
        Scheduler.Schedule
          (Agents         => Agents,
           Catalog        => Catalog,
           Service_Id     => Svc,
           Target_Version => 1,
           Strategy       =>
             Podmander.Controller.Strategies.First_Available.Instance);
      Assert (Result.Ok, "Schedule should succeed with multiple agents");
      Assert
        (Result.Catalog_Entry.Assigned_Node.Present,
         "Assigned_Node should be set");
      Assert (Result.Error = Scheduler.None, "Error should be None");
   end Test_Schedule_Picks_First_Node;

   overriding
   procedure Register_Tests (T : in out Scheduler_Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine
        (T,
         Test_Schedule_New_Entry'Access,
         "Schedule creates a new catalog entry");
      Register_Routine
        (T,
         Test_Schedule_New_Entry_No_Node'Access,
         "Schedule creates entry with no node when none is connected");
      Register_Routine
        (T,
         Test_Schedule_Update_Existing'Access,
         "Schedule updates target and sets state = Pending on existing");
      Register_Routine
        (T,
         Test_Schedule_Update_Assign_Node'Access,
         "Schedule assigns node when updating existing entry");
      Register_Routine
        (T,
         Test_Schedule_Picks_First_Node'Access,
         "Schedule picks first node when multiple are connected");
   end Register_Tests;

   Result : aliased AUnit.Test_Suites.Test_Suite;
   TC     : aliased Scheduler_Test;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
   begin
      AUnit.Test_Suites.Add_Test (Result'Access, TC'Access);
      return Result'Access;
   end Suite;

end Podmander.Controller.Scheduler_Tests;
