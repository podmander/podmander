--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

--  Behavioral tests for Podmander.Controller.Supervisor.
--  Uses an in-process :memory: DB. Tests without a live route show that
--  scheduling can assign a node while deployment remains Pending; the final
--  test drives the successful path through a real CURVE-protected route.

with AUnit.Assertions;
with AUnit.Test_Cases;
with Ada.Calendar;
with Ada.Strings.Unbounded;
with CZMQ.Certificates;
with CZMQ.Messages;
with CZMQ.Sockets;
with Podmander.Controller.Repository.Agent;
with Podmander.Control_Channel;
with Podmander.Controller.Repository.Node;
with Podmander.Controller.Repository.Service;
with Podmander.Controller.Service;
with Podmander.Controller.Repository.Service_Catalog;
with Podmander.Controller.Supervisor;
with Podmander.Database;
with Podmander.Messages;
with Podmander.Messages.All_Kinds;
pragma Unreferenced (Podmander.Messages.All_Kinds);
with Podmander.Messages.Deployment_Commands;
with Podmander.Messages.Heartbeats;
with Podmander.Types;

package body Podmander.Controller.Supervisor_Tests is

   use Ada.Calendar;
   use Ada.Strings.Unbounded;
   use AUnit.Assertions;
   use Podmander.Types;
   use type CZMQ.Messages.Receive_Status;
   use type Podmander.Control_Channel.Receive_Outcome;

   package DB renames Podmander.Database;
   package Agent_Repo renames Podmander.Controller.Repository.Agent;
   package Node_Repo renames Podmander.Controller.Repository.Node;
   package Svc_Repo renames Podmander.Controller.Repository.Service;
   package Cat_Repo renames Podmander.Controller.Repository.Service_Catalog;
   package Supervisor renames Podmander.Controller.Supervisor;

   type Supervisor_Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name (T : Supervisor_Test) return AUnit.Message_String
   is (AUnit.Format ("Podmander.Controller.Supervisor"));

   overriding
   procedure Register_Tests (T : in out Supervisor_Test);

   --  Seed a service with version 1 and return its service id.
   function Seed_Service
     (Handle : aliased in out DB.DB_Handle; Name : String)
      return Podmander.Controller.Service_Id_Type
   is
      Services : constant Svc_Repo.Service_Repository :=
        Svc_Repo.Bind (Handle);
      Svc_Rec  : constant Podmander.Controller.Service.Service :=
        Services.Create (Name);
      SV       : Podmander.Controller.Service_Version;
   begin
      SV.Id := 0;
      SV.Service_Id := Svc_Rec.Id;
      SV.Version := 1;
      SV.Image := To_Unbounded_String ("test:latest");
      SV.Created_At := Clock;
      Services.Create_Version (SV);
      return Svc_Rec.Id;
   end Seed_Service;

   --  Seed a node and return its node id.
   function Seed_Node
     (Handle : aliased in out DB.DB_Handle; Name : String) return Node_Id_Type
   is
      Nodes : constant Node_Repo.Node_Repository := Node_Repo.Bind (Handle);
   begin
      return Nodes.Create_Or_Get (Name);
   end Seed_Node;

   --  Seed a Registered agent linked to the given node, with the given
   --  connection identity.
   procedure Seed_Agent
     (Handle        : aliased in out DB.DB_Handle;
      Name          : String;
      Node_Id       : Node_Id_Type;
      Connection_Id : String)
   is
      Agents : constant Agent_Repo.Agent_Repository :=
        Agent_Repo.Bind (Handle);
      Info   : constant Agent_Info :=
        (Id            => 0,
         Name          => To_Unbounded_String (Name),
         Connection_Id => To_Unbounded_String (Connection_Id),
         State         => Registered,
         Last_Seen     => Clock,
         Node_Id       => Node_Id);
   begin
      Agents.Register (Info);
   end Seed_Agent;

   -----------------------------------------------
   --  Test 1: Recover resets In_Progress -> Pending
   -----------------------------------------------

   procedure Test_Recover_Resets_In_Progress
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc     : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "app");
      Cat     : Podmander.Controller.Service_Catalog_Entry :=
        Catalog.Create_Entry (Service_Id => Svc, Target_Version => 1);
      Ok      : Boolean;
      pragma Unreferenced (Ok);
   begin
      --  Force entry to In_Progress as if a previous controller crashed.
      Ok := Catalog.Set_State (Cat.Id, Podmander.Controller.In_Progress);

      Supervisor.Recover (D);

      Cat := Catalog.Get_By_Id (Cat.Id);
      Assert
        (Cat.State = Podmander.Controller.Pending,
         "Recover must reset In_Progress entries to Pending");
   end Test_Recover_Resets_In_Progress;

   -----------------------------------------------
   --  Test 2: Recover leaves Deployed entry untouched
   -----------------------------------------------

   procedure Test_Recover_Leaves_Deployed_Untouched
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc     : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "svc");
      Cat     : Podmander.Controller.Service_Catalog_Entry :=
        Catalog.Create_Entry (Service_Id => Svc, Target_Version => 1);
      Ok      : Boolean;
      pragma Unreferenced (Ok);
   begin
      Ok := Catalog.Update_On_Success (Cat.Id, 1);

      Supervisor.Recover (D);

      Cat := Catalog.Get_By_Id (Cat.Id);
      Assert
        (Cat.State = Podmander.Controller.Deployed,
         "Recover must not touch Deployed entries");
   end Test_Recover_Leaves_Deployed_Untouched;

   -----------------------------------------------
   --  Test 3: Tick schedules an unscheduled entry but leaves it Pending
   -----------------------------------------------

   procedure Test_Tick_Schedules_Unscheduled_Entry_Leaves_Pending
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc     : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "svc");
      Node    : constant Node_Id_Type := Seed_Node (D, "node-1");
      Cat     : Podmander.Controller.Service_Catalog_Entry :=
        Catalog.Create_Entry
          (Service_Id     => Svc,
           Node_Id        => (Present => False),
           Target_Version => 1);
      Chan    : Podmander.Control_Channel.Channel;
   begin
      --  First_Available selects a node only when a Registered agent exists.
      --  Seed one so the scheduling step can assign a node.
      Seed_Agent (D, "agent-1", Node, "conn-abc");

      Supervisor.Tick (D, Chan);

      Cat := Catalog.Get_By_Id (Cat.Id);
      Assert
        (Cat.Assigned_Node.Present,
         "Tick must assign a node to an unscheduled entry when a Registered agent exists");
      Assert
        (Cat.State = Podmander.Controller.Pending,
         "Tick must leave the entry Pending when the Channel is unavailable");

   end Test_Tick_Schedules_Unscheduled_Entry_Leaves_Pending;

   -----------------------------------------------
   --  Test 4: Tick leaves a pending entry Pending when the Channel is unavailable
   -----------------------------------------------

   procedure Test_Tick_Pending_Entry_Stays_Pending
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc     : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "svc");
      Node    : constant Node_Id_Type := Seed_Node (D, "node-1");
      Cat     : Podmander.Controller.Service_Catalog_Entry :=
        Catalog.Create_Entry
          (Service_Id     => Svc,
           Node_Id        => (Present => True, Node_Id => Node),
           Target_Version => 1);
      Chan    : Podmander.Control_Channel.Channel;
   begin
      --  Register a Registered agent on this node.
      Seed_Agent (D, "agent-1", Node, "conn-abc");

      Supervisor.Tick (D, Chan);

      Cat := Catalog.Get_By_Id (Cat.Id);
      Assert
        (Cat.State = Podmander.Controller.Pending,
         "Tick must leave a Pending entry unchanged when the Channel is unavailable");

   end Test_Tick_Pending_Entry_Stays_Pending;

   -----------------------------------------------
   --  Test 5: Tick leaves Pending when node has no registered agent
   -----------------------------------------------

   procedure Test_Tick_No_Agent_Leaves_Pending
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D       : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc     : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "svc");
      Node    : constant Node_Id_Type := Seed_Node (D, "node-1");
      Cat     : Podmander.Controller.Service_Catalog_Entry :=
        Catalog.Create_Entry
          (Service_Id     => Svc,
           Node_Id        => (Present => True, Node_Id => Node),
           Target_Version => 1);
      Chan    : Podmander.Control_Channel.Channel;
   begin
      --  No agent seeded: node exists but has no Registered agent.
      Supervisor.Tick (D, Chan);

      Cat := Catalog.Get_By_Id (Cat.Id);
      Assert
        (Cat.State = Podmander.Controller.Pending,
         "Tick must leave entry Pending when no registered agent serves its node");

   end Test_Tick_No_Agent_Leaves_Pending;

   -----------------------------------------------
   --  Test 6: Tick on empty catalog is a no-op and does not crash
   -----------------------------------------------

   procedure Test_Tick_Empty_Catalog_Is_Noop
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D    : aliased DB.DB_Handle := DB.Open (":memory:");
      Chan : Podmander.Control_Channel.Channel;
   begin
      Supervisor.Tick (D, Chan);
   --  No assert needed; reaching this point without an exception is the test.
   end Test_Tick_Empty_Catalog_Is_Noop;

   -----------------------------------------------
   --  Test 7: Tick deploys over a real CURVE route
   -----------------------------------------------

   procedure Test_Tick_Deploys_Over_Real_Route
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Endpoint       : constant String := "inproc://supervisor-real-route";
      Cert           : CZMQ.Certificates.Certificate;
      Client_Cert    : CZMQ.Certificates.Certificate;
      Dealer         : CZMQ.Sockets.Socket;
      Chan           : Podmander.Control_Channel.Channel;
      D              : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog        : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Svc            : constant Podmander.Controller.Service_Id_Type :=
        Seed_Service (D, "svc");
      Node           : constant Node_Id_Type := Seed_Node (D, "node-1");
      Cat            : constant Podmander.Controller.Service_Catalog_Entry :=
        Catalog.Create_Entry
          (Service_Id     => Svc,
           Node_Id        => (Present => True, Node_Id => Node),
           Target_Version => 1);
      Identity       : Unbounded_String;
      Holder         : Podmander.Control_Channel.Message_Holders.Holder;
      Receive_Result : Podmander.Control_Channel.Receive_Outcome;
   begin
      Seed_Agent (D, "agent-1", Node, "conn-abc");

      Cert.Generate;
      Chan.Listen (Endpoint, Cert);
      Client_Cert.Generate;
      CZMQ.Sockets.Open_Dealer (Dealer);
      Client_Cert.Apply (Dealer);
      Dealer.Set_Curve_Serverkey (Cert.Public_Key);
      Dealer.Set_Identity ("conn-abc");
      Dealer.Set_Receive_Timeout (1000);
      Dealer.Connect (Endpoint);

      declare
         Heartbeat :
           constant Podmander.Messages.Heartbeats.Heartbeat_Message :=
             (Connection_Id => To_Unbounded_String ("conn-abc"),
              Timestamp     => Clock);
         Msg       : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
      begin
         Heartbeat.Encode (Msg);
         Msg.Send (Dealer);
      end;

      Chan.Receive (Identity, Holder, Receive_Result);
      Assert
        (Receive_Result = Podmander.Control_Channel.Message_Received,
         "DEALER priming message must reach the ROUTER");
      Assert
        (To_String (Identity) = "conn-abc",
         "ROUTER must learn the Registered Agent identity");

      Supervisor.Tick (D, Chan);

      declare
         Updated : constant Podmander.Controller.Service_Catalog_Entry :=
           Catalog.Get_By_Id (Cat.Id);
      begin
         Assert
           (Updated.State = Podmander.Controller.In_Progress,
            "Tick must mark an enqueued deployment In_Progress");
      end;

      declare
         Reply  : CZMQ.Messages.Message;
         Status : CZMQ.Messages.Receive_Status;
      begin
         CZMQ.Messages.Receive (Dealer, Reply, Status);
         Assert
           (Status = CZMQ.Messages.Success,
            "DEALER must receive the deployment command");
         declare
            Decoded : constant Podmander.Messages.Protocol_Message'Class :=
              Podmander.Messages.Decode (Reply);
         begin
            Assert
              (Decoded in Podmander.Messages.Deployment_Command_Type'Class,
               "DEALER must receive a Deployment_Command");
            Assert
              (Podmander.Messages.Deployment_Commands.Deployment_Command
                 (Decoded)
                 .Catalog_Id
               = Cat.Id,
               "Deployment command must identify the catalog entry");
         end;
      end;
      Chan.Close;
   end Test_Tick_Deploys_Over_Real_Route;

   overriding
   procedure Register_Tests (T : in out Supervisor_Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine
        (T,
         Test_Recover_Resets_In_Progress'Access,
         "Recover resets In_Progress entries to Pending");
      Register_Routine
        (T,
         Test_Recover_Leaves_Deployed_Untouched'Access,
         "Recover leaves Deployed entries untouched");
      Register_Routine
        (T,
         Test_Tick_Schedules_Unscheduled_Entry_Leaves_Pending'Access,
         "Tick schedules an unscheduled entry and leaves it Pending when the Channel is unavailable");
      Register_Routine
        (T,
         Test_Tick_Pending_Entry_Stays_Pending'Access,
         "Tick leaves a Pending entry Pending when the Channel is unavailable");
      Register_Routine
        (T,
         Test_Tick_No_Agent_Leaves_Pending'Access,
         "Tick leaves entry Pending when no registered agent serves its node");
      Register_Routine
        (T,
         Test_Tick_Empty_Catalog_Is_Noop'Access,
         "Tick on empty catalog is a no-op");
      Register_Routine
        (T,
         Test_Tick_Deploys_Over_Real_Route'Access,
         "Tick deploys over a real CURVE route");
   end Register_Tests;

   Result : aliased AUnit.Test_Suites.Test_Suite;
   TC     : aliased Supervisor_Test;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
   begin
      AUnit.Test_Suites.Add_Test (Result'Access, TC'Access);
      return Result'Access;
   end Suite;

end Podmander.Controller.Supervisor_Tests;
