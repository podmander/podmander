--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with AUnit.Assertions;
with AUnit.Test_Cases;
with Ada.Calendar;
with Ada.Strings.Unbounded;
with Podmander.Controller.Repository.Agent;
with Podmander.Controller.Repository.Node;
with Podmander.Database;
with Podmander.Database.Time_Utils;
with Podmander.Types;

package body Podmander.Controller.Agent.Repository_Tests is

   use Ada.Calendar;
   use Ada.Strings.Unbounded;
   use AUnit.Assertions;
   use Podmander.Types;

   package DB renames Podmander.Database;
   package Repo renames Podmander.Controller.Repository.Agent;
   package Node_Repo renames Podmander.Controller.Repository.Node;

   use type DB.Error_Kind;

   type Repository_Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name (T : Repository_Test) return AUnit.Message_String
   is (AUnit.Format ("Podmander.Controller.Agent.Repository"));

   overriding
   procedure Register_Tests (T : in out Repository_Test);

   --  Helper: create a node with the given machine name and return its id.
   --  Every agent must reference a valid node (FK constraint).
   function Seed_Node
     (D : aliased in out DB.DB_Handle; Machine_Name : String)
      return Node_Id_Type
   is
      Nodes : constant Node_Repo.Node_Repository := Node_Repo.Bind (D);
   begin
      return Nodes.Create_Or_Get (Machine_Name);
   end Seed_Node;

   function Format_Time (T : Ada.Calendar.Time) return String
   renames Podmander.Database.Time_Utils.Time_To_ISO8601;

   ---------
   -- Register + Load_All
   ---------

   procedure Test_Register_And_Load_All
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents  : constant Repo.Agent_Repository := Repo.Bind (D);
      Node_Id : constant Node_Id_Type := Seed_Node (D, "test-agent");
      Now     : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Info    : constant Agent_Info :=
        (Id            => 0,
         Name          => To_Unbounded_String ("test-agent"),
         Connection_Id => To_Unbounded_String ("node-001"),
         State         => Registered,
         Last_Seen     => Now,
         Node_Id       => Node_Id);
      Map     : Podmander.Types.Agent_Maps.Map;
      Cur     : Podmander.Types.Agent_Maps.Cursor;
      Loaded  : Agent_Info;
   begin
      Agents.Register (Info);
      Map := Agents.Load_All;
      Assert
        (Natural (Map.Length) = 1, "Should have one agent after register");
      Cur := Map.Find ("test-agent");
      Assert
        (Podmander.Types.Agent_Maps.Has_Element (Cur),
         "Registered agent should be in map");
      Loaded := Podmander.Types.Agent_Maps.Element (Cur);
      Assert
        (To_String (Loaded.Name) = "test-agent", "Agent name should match");
      Assert
        (To_String (Loaded.Connection_Id) = "node-001",
         "Connection ID should match");
      Assert (Loaded.State = Registered, "Agent state should be Registered");
      Assert (Loaded.Node_Id = Node_Id, "Agent node_id should match");
      Assert
        (Format_Time (Loaded.Last_Seen) = Format_Time (Now),
         "Last_Seen should match");
   end Test_Register_And_Load_All;

   ---------
   -- Register duplicate
   ---------

   procedure Test_Register_Duplicate_Raises
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D         : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents    : constant Repo.Agent_Repository := Repo.Bind (D);
      Node_Id   : constant Node_Id_Type := Seed_Node (D, "dup-agent");
      Now       : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Info      : constant Agent_Info :=
        (Id            => 0,
         Name          => To_Unbounded_String ("dup-agent"),
         Connection_Id => To_Unbounded_String ("node-001"),
         State         => Registered,
         Last_Seen     => Now,
         Node_Id       => Node_Id);
      Got_Error : Boolean := False;
   begin
      Agents.Register (Info);
      begin
         Agents.Register (Info);
      exception
         when E : DB.Database_Error =>
            declare
               Err : constant DB.Error_Info := DB.Parse_Error (E);
            begin
               Assert
                 (Err.Kind = DB.Constraint_Violation,
                  "Duplicate should raise Constraint_Violation");
               Got_Error := True;
            end;
      end;
      Assert
        (Got_Error, "Duplicate register should have raised Database_Error");
   end Test_Register_Duplicate_Raises;

   ---------
   -- Touch updates last_seen
   ---------

   procedure Test_Touch_Updates_Last_Seen
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents  : constant Repo.Agent_Repository := Repo.Bind (D);
      Node_Id : constant Node_Id_Type := Seed_Node (D, "touch-agent");
      Now     : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Later   : constant Ada.Calendar.Time := Now + 60.0;
      Info    : constant Agent_Info :=
        (Id            => 0,
         Name          => To_Unbounded_String ("touch-agent"),
         Connection_Id => To_Unbounded_String ("node-001"),
         State         => Registered,
         Last_Seen     => Now,
         Node_Id       => Node_Id);
      Map     : Podmander.Types.Agent_Maps.Map;
      Cur     : Podmander.Types.Agent_Maps.Cursor;
      Loaded  : Agent_Info;
   begin
      Agents.Register (Info);
      Agents.Touch
        ((Id            => 0,
          Name          => To_Unbounded_String ("touch-agent"),
          Connection_Id => To_Unbounded_String ("node-001"),
          State         => Registered,
          Last_Seen     => Later,
          Node_Id       => Node_Id));
      Map := Agents.Load_All;
      Cur := Map.Find ("touch-agent");
      Assert
        (Podmander.Types.Agent_Maps.Has_Element (Cur),
         "Agent should be in map after touch");
      Loaded := Podmander.Types.Agent_Maps.Element (Cur);
      Assert
        (Format_Time (Loaded.Last_Seen) = Format_Time (Later),
         "Last_Seen should be updated to later time");
   end Test_Touch_Updates_Last_Seen;

   ---------
   -- Touch not found
   ---------

   procedure Test_Touch_Not_Found_Raises
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D         : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents    : constant Repo.Agent_Repository := Repo.Bind (D);
      Now       : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Got_Error : Boolean := False;
   begin
      begin
         Agents.Touch
           ((Id            => 0,
             Name          => To_Unbounded_String ("nonexistent"),
             Connection_Id => To_Unbounded_String (""),
             State         => Registered,
             Last_Seen     => Now,
             Node_Id       => 0));
      exception
         when E : DB.Database_Error =>
            declare
               Err : constant DB.Error_Info := DB.Parse_Error (E);
            begin
               Assert
                 (Err.Kind = DB.Not_Found,
                  "Touch of unknown agent should raise Not_Found");
               Got_Error := True;
            end;
      end;
      Assert
        (Got_Error,
         "Touch of unknown agent should have raised Database_Error");
   end Test_Touch_Not_Found_Raises;

   ---------
   -- Set_State updates state
   ---------

   procedure Test_Set_State_Updates_State
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents  : constant Repo.Agent_Repository := Repo.Bind (D);
      Node_Id : constant Node_Id_Type := Seed_Node (D, "state-agent");
      Now     : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Info    : constant Agent_Info :=
        (Id            => 0,
         Name          => To_Unbounded_String ("state-agent"),
         Connection_Id => To_Unbounded_String ("node-001"),
         State         => Registered,
         Last_Seen     => Now,
         Node_Id       => Node_Id);
      Map     : Podmander.Types.Agent_Maps.Map;
      Cur     : Podmander.Types.Agent_Maps.Cursor;
      Loaded  : Agent_Info;
   begin
      Agents.Register (Info);
      Agents.Set_State
        ((Id            => 0,
          Name          => To_Unbounded_String ("state-agent"),
          Connection_Id => To_Unbounded_String ("node-001"),
          State         => Unresponsive,
          Last_Seen     => Now,
          Node_Id       => Node_Id));
      Map := Agents.Load_All;
      Cur := Map.Find ("state-agent");
      Assert
        (Podmander.Types.Agent_Maps.Has_Element (Cur),
         "Agent should be in map after set_state");
      Loaded := Podmander.Types.Agent_Maps.Element (Cur);
      Assert
        (Loaded.State = Unresponsive, "Agent state should be Unresponsive");
   end Test_Set_State_Updates_State;

   ---------
   -- Set_State not found
   ---------

   procedure Test_Set_State_Not_Found_Raises
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D         : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents    : constant Repo.Agent_Repository := Repo.Bind (D);
      Now       : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Got_Error : Boolean := False;
   begin
      begin
         Agents.Set_State
           ((Id            => 0,
             Name          => To_Unbounded_String ("nonexistent"),
             Connection_Id => To_Unbounded_String (""),
             State         => Lost,
             Last_Seen     => Now,
             Node_Id       => 0));
      exception
         when E : DB.Database_Error =>
            declare
               Err : constant DB.Error_Info := DB.Parse_Error (E);
            begin
               Assert
                 (Err.Kind = DB.Not_Found,
                  "Set_State on unknown agent should raise Not_Found");
               Got_Error := True;
            end;
      end;
      Assert
        (Got_Error,
         "Set_State on unknown agent should have raised Database_Error");
   end Test_Set_State_Not_Found_Raises;

   ---------
   -- Remove deletes agent
   ---------

   procedure Test_Remove_Deletes_Agent
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents  : constant Repo.Agent_Repository := Repo.Bind (D);
      Node_Id : constant Node_Id_Type := Seed_Node (D, "remove-agent");
      Now     : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Info    : constant Agent_Info :=
        (Id            => 0,
         Name          => To_Unbounded_String ("remove-agent"),
         Connection_Id => To_Unbounded_String ("node-001"),
         State         => Registered,
         Last_Seen     => Now,
         Node_Id       => Node_Id);
      Map     : Podmander.Types.Agent_Maps.Map;
   begin
      Agents.Register (Info);
      Agents.Remove
        ((Id            => 0,
          Name          => To_Unbounded_String ("remove-agent"),
          Connection_Id => To_Unbounded_String ("node-001"),
          State         => Registered,
          Last_Seen     => Now,
          Node_Id       => Node_Id));
      Map := Agents.Load_All;
      Assert (Natural (Map.Length) = 0, "All agents should be removed");
   end Test_Remove_Deletes_Agent;

   ---------
   -- Remove not found is no-op
   ---------

   procedure Test_Remove_Not_Found_Noop
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents  : constant Repo.Agent_Repository := Repo.Bind (D);
      Node_Id : constant Node_Id_Type := Seed_Node (D, "keep-agent");
      Now     : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Info    : constant Agent_Info :=
        (Id            => 0,
         Name          => To_Unbounded_String ("keep-agent"),
         Connection_Id => To_Unbounded_String ("node-001"),
         State         => Registered,
         Last_Seen     => Now,
         Node_Id       => Node_Id);
      Map     : Podmander.Types.Agent_Maps.Map;
   begin
      Agents.Register (Info);
      --  Remove a different (non-existent) agent
      Agents.Remove
        ((Id            => 0,
          Name          => To_Unbounded_String ("nonexistent"),
          Connection_Id => To_Unbounded_String (""),
          State         => Registered,
          Last_Seen     => Now,
          Node_Id       => 0));
      Map := Agents.Load_All;
      Assert
        (Natural (Map.Length) = 1,
         "Original agent should still exist after removing unknown agent");
   end Test_Remove_Not_Found_Noop;

   ---------
   -- Register tests
   ---------

   overriding
   procedure Register_Tests (T : in out Repository_Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine
        (T,
         Test_Register_And_Load_All'Access,
         "Register an agent and verify it appears in Load_All");
      Register_Routine
        (T,
         Test_Register_Duplicate_Raises'Access,
         "Register duplicate agent raises Constraint_Violation");
      Register_Routine
        (T,
         Test_Touch_Updates_Last_Seen'Access,
         "Touch updates an agent's last_seen timestamp");
      Register_Routine
        (T,
         Test_Touch_Not_Found_Raises'Access,
         "Touch on unknown agent raises Not_Found");
      Register_Routine
        (T,
         Test_Set_State_Updates_State'Access,
         "Set_State updates an agent's state");
      Register_Routine
        (T,
         Test_Set_State_Not_Found_Raises'Access,
         "Set_State on unknown agent raises Not_Found");
      Register_Routine
        (T,
         Test_Remove_Deletes_Agent'Access,
         "Remove deletes an agent from the database");
      Register_Routine
        (T,
         Test_Remove_Not_Found_Noop'Access,
         "Remove on unknown agent is a no-op");
   end Register_Tests;

   Result : aliased AUnit.Test_Suites.Test_Suite;
   TC     : aliased Repository_Test;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
   begin
      AUnit.Test_Suites.Add_Test (Result'Access, TC'Access);
      return Result'Access;
   end Suite;

end Podmander.Controller.Agent.Repository_Tests;
