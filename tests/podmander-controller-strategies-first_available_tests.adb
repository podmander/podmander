--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with AUnit.Assertions;
with AUnit.Test_Cases;
with Ada.Calendar;
with Ada.Strings.Unbounded;
with Podmander.Controller.Repository.Agent;
with Podmander.Controller.Repository.Node;
with Podmander.Controller.Strategies.First_Available;
with Podmander.Database;
with Podmander.Types;

package body Podmander.Controller.Strategies.First_Available_Tests is

   use Ada.Calendar;
   use Ada.Strings.Unbounded;
   use AUnit.Assertions;
   use Podmander.Types;

   package DB renames Podmander.Database;
   package Agent_Repo renames Podmander.Controller.Repository.Agent;
   package Node_Repo renames Podmander.Controller.Repository.Node;
   package FA renames Podmander.Controller.Strategies.First_Available;

   type Strategy_Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name (T : Strategy_Test) return AUnit.Message_String
   is (AUnit.Format ("Podmander.Controller.Strategies.First_Available"));

   overriding
   procedure Register_Tests (T : in out Strategy_Test);

   --  Register an agent; if State differs from Registered, update it after
   --  registration so the DB row has the requested state.
   procedure Seed_Agent
     (Handle : aliased in out DB.DB_Handle;
      Agents : Agent_Repo.Agent_Repository;
      Name   : String;
      State  : Agent_State := Registered)
   is
      Nodes   : constant Node_Repo.Node_Repository := Node_Repo.Bind (Handle);
      Node_Id : constant Node_Id_Type := Nodes.Create_Or_Get (Name);
      Info    : constant Agent_Info :=
        (Id            => 0,
         Name          => To_Unbounded_String (Name),
         Connection_Id => To_Unbounded_String ("node-" & Name),
         State         => Registered,
         Last_Seen     => Clock,
         Node_Id       => Node_Id);
   begin
      Agents.Register (Info);
      if State /= Registered then
         declare
            All_Agents : constant Agent_Maps.Map := Agents.Load_All;
            Modified   : Agent_Info := All_Agents.Element (Name);
         begin
            Modified.State := State;
            Agents.Set_State (Modified);
         end;
      end if;
   end Seed_Agent;

   ------------------------------------
   -- Test_No_Agents_Returns_No_Node
   ------------------------------------

   procedure Test_No_Agents_Returns_No_Node
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D      : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents : constant Agent_Repo.Agent_Repository := Agent_Repo.Bind (D);
      Result : Podmander.Controller.Node_Option;
   begin
      Result :=
        FA.Instance.Select_Node
          (Agents         => Agents,
           Service_Id     => Podmander.Controller.Service_Id_Type'First,
           Target_Version => Podmander.Controller.Service_Version_Type'First);
      Assert (not Result.Present, "No agents should return Present => False");
   end Test_No_Agents_Returns_No_Node;

   ------------------------------------------
   -- Test_One_Registered_Agent_Returns_Node
   ------------------------------------------

   procedure Test_One_Registered_Agent_Returns_Node
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D      : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents : constant Agent_Repo.Agent_Repository := Agent_Repo.Bind (D);
      Result : Podmander.Controller.Node_Option;
   begin
      Seed_Agent (D, Agents, "agent-1");
      Result :=
        FA.Instance.Select_Node
          (Agents         => Agents,
           Service_Id     => Podmander.Controller.Service_Id_Type'First,
           Target_Version => Podmander.Controller.Service_Version_Type'First);
      Assert
        (Result.Present, "One registered agent should return Present => True");
      Assert (Result.Node_Id > 0, "Node_Id should be positive");
   end Test_One_Registered_Agent_Returns_Node;

   -------------------------------------------
   -- Test_Multiple_Agents_Returns_A_Node
   -------------------------------------------

   procedure Test_Multiple_Agents_Returns_A_Node
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D      : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents : constant Agent_Repo.Agent_Repository := Agent_Repo.Bind (D);
      Result : Podmander.Controller.Node_Option;
   begin
      Seed_Agent (D, Agents, "agent-1");
      Seed_Agent (D, Agents, "agent-2");
      Result :=
        FA.Instance.Select_Node
          (Agents         => Agents,
           Service_Id     => Podmander.Controller.Service_Id_Type'First,
           Target_Version => Podmander.Controller.Service_Version_Type'First);
      Assert
        (Result.Present,
         "Multiple registered agents should return Present => True");
      Assert (Result.Node_Id > 0, "Node_Id should be assigned");
   end Test_Multiple_Agents_Returns_A_Node;

   ----------------------------------------
   -- Test_Unresponsive_Agent_Is_Skipped
   ----------------------------------------

   procedure Test_Unresponsive_Agent_Is_Skipped
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D      : aliased DB.DB_Handle := DB.Open (":memory:");
      Agents : constant Agent_Repo.Agent_Repository := Agent_Repo.Bind (D);
      Result : Podmander.Controller.Node_Option;
   begin
      Seed_Agent (D, Agents, "agent-1", Podmander.Types.Unresponsive);
      Result :=
        FA.Instance.Select_Node
          (Agents         => Agents,
           Service_Id     => Podmander.Controller.Service_Id_Type'First,
           Target_Version => Podmander.Controller.Service_Version_Type'First);
      Assert
        (not Result.Present,
         "Non-Registered agent should be skipped (Present => False)");
   end Test_Unresponsive_Agent_Is_Skipped;

   overriding
   procedure Register_Tests (T : in out Strategy_Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine
        (T,
         Test_No_Agents_Returns_No_Node'Access,
         "No agents returns Present => False");
      Register_Routine
        (T,
         Test_One_Registered_Agent_Returns_Node'Access,
         "One registered agent returns that node");
      Register_Routine
        (T,
         Test_Multiple_Agents_Returns_A_Node'Access,
         "Multiple agents returns a node");
      Register_Routine
        (T,
         Test_Unresponsive_Agent_Is_Skipped'Access,
         "Non-Registered agent is skipped");
   end Register_Tests;

   Result : aliased AUnit.Test_Suites.Test_Suite;
   TC     : aliased Strategy_Test;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
   begin
      AUnit.Test_Suites.Add_Test (Result'Access, TC'Access);
      return Result'Access;
   end Suite;

end Podmander.Controller.Strategies.First_Available_Tests;
