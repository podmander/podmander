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
with Ada.Text_IO;
with CZMQ.Certificates;
with CZMQ.Messages;
with CZMQ.Sockets;
with Podmander.Controller.Caddy;
with Podmander.Controller.Repository.Agent;
with Podmander.Controller.Repository.Caddy;
with Podmander.Control_Channel;
with Podmander.Controller.Repository.Node;
with Podmander.Controller.Repository.Service;
with Podmander.Controller.Service;
with Podmander.Controller.Repository.Service_Catalog;
with Podmander.Controller.Stack_Submission;
with Podmander.Controller.Supervisor;
with Podmander.Database;
with Podmander.Logging;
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

   procedure Test_Tick_Initializes_Caddy_Without_Registered_Agent
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use type Caddy.Component_Availability;
      use type Caddy.Delivery_Safety;
      use type DB.Error_Kind;

      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog  : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Services : constant Svc_Repo.Service_Repository := Svc_Repo.Bind (D);
      Caddies  : constant Repository.Caddy.Caddy_Repository :=
        Repository.Caddy.Bind (D);
      Node     : constant Node_Id_Type := Seed_Node (D, "node-1");
      Chan     : Podmander.Control_Channel.Channel;
      Result   : constant Stack_Submission.Submission_Result :=
        Stack_Submission.Submit
          (D,
           "[service.web]"
           & ASCII.LF
           & "image = ""nginx:latest"""
           & ASCII.LF
           & "ports = { http = { host = 8080, container = 80 } }"
           & ASCII.LF
           & "[service.web.ingress]"
           & ASCII.LF
           & "host = ""example.com"""
           & ASCII.LF
           & "port = ""http"""
           & ASCII.LF);
   begin
      Assert (Result.Ok, "Ingress fixture: " & To_String (Result.Message));
      declare
         Cat : constant Service_Catalog_Entry :=
           Catalog.Get_By_Service_Id (Services.Get_By_Name ("web").Id);
      begin
         --  Record placement without registering an Agent on the Node.
         Assert
           (Catalog.Assign_Node (Cat.Id, Node),
            "Fixture must assign the Ingress Service to the Node");
         declare
            Component : Caddy.Caddy_Component;
            pragma Unreferenced (Component);
         begin
            Component := Caddies.Load_Component (Node);
            Assert (False, "Fixture must have no Caddy Component before Tick");
         exception
            when E : DB.Database_Error =>
               if DB.Parse_Error (E).Kind /= DB.Not_Found then
                  raise;
               end if;
         end;

         Supervisor.Tick (D, Chan);

         declare
            Updated : constant Service_Catalog_Entry :=
              Catalog.Get_By_Id (Cat.Id);
         begin
            Assert
              (Updated.Assigned_Node = (Present => True, Node_Id => Node),
               "Tick must preserve the assigned Node");
            Assert
              (Updated.State = Pending
               and then not Updated.Current_Version.Present
               and then Updated.Target_Version = Cat.Target_Version,
               "Tick must leave the target pending without a current Version");
         end;
      end;

      declare
         Component : Caddy.Caddy_Component;
      begin
         Component := Caddies.Load_Component (Node);
         Assert (Component.Node_Id = Node, "Component must use the same Node");
         Assert
           (Component.Availability = Caddy.Unavailable
            and then Component.Safety = Caddy.Ready,
            "New Caddy Component must be Unavailable and Ready");
         Assert
           (not Component.Desired_Version.Present
            and then not Component.Known_Active_Version.Present,
            "New Caddy Component must have neither Version reference");
      exception
         when E : DB.Database_Error =>
            if DB.Parse_Error (E).Kind /= DB.Not_Found then
               raise;
            end if;
            Assert
              (False,
               "Tick must initialize Caddy for the assigned Ingress Service");
      end;
   end Test_Tick_Initializes_Caddy_Without_Registered_Agent;

   procedure Test_Tick_Adds_Caddy_When_Assigned_Service_Gains_Ingress
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use type Caddy.Caddy_Component;
      use type Caddy.Delivery_Safety;
      use type DB.Error_Kind;

      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog  : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Services : constant Svc_Repo.Service_Repository := Svc_Repo.Bind (D);
      Caddies  : constant Repository.Caddy.Caddy_Repository :=
        Repository.Caddy.Bind (D);
      Node_A   : constant Node_Id_Type := Seed_Node (D, "node-a");
      Node_B   : constant Node_Id_Type := Seed_Node (D, "node-b");
      Node_C   : constant Node_Id_Type := Seed_Node (D, "node-c");
      Chan     : Podmander.Control_Channel.Channel;
      LF       : constant Character := ASCII.LF;

      function Submit_Service
        (Name, Host_Port : String; Host : String := "")
         return Service_Catalog_Entry
      is
         Service_Config : constant String :=
           "[service."
           & Name
           & "]"
           & LF
           & "image = ""nginx:latest"""
           & LF
           & "ports = { http = { host = "
           & Host_Port
           & ", container = 80 } }"
           & LF;
         Ingress_Config : constant String :=
           (if Host = ""
            then ""
            else
              "[service."
              & Name
              & ".ingress]"
              & LF
              & "host = """
              & Host
              & """"
              & LF
              & "port = ""http"""
              & LF);
         Result         : constant Stack_Submission.Submission_Result :=
           Stack_Submission.Submit (D, Service_Config & Ingress_Config);
      begin
         Assert
           (Result.Ok, Name & " submission: " & To_String (Result.Message));
         return Catalog.Get_By_Service_Id (Services.Get_By_Name (Name).Id);
      end Submit_Service;

      function Submit_And_Assign
        (Name, Host_Port : String; Node : Node_Id_Type; Host : String := "")
         return Service_Catalog_Entry
      is
         Placement : constant Service_Catalog_Entry :=
           Submit_Service (Name, Host_Port, Host);
      begin
         Assert (Catalog.Assign_Node (Placement.Id, Node), "Assign " & Name);
         return Placement;
      end Submit_And_Assign;

      procedure Assert_No_Component (Node : Node_Id_Type; Message : String) is
         Component : Caddy.Caddy_Component;
         pragma Unreferenced (Component);
      begin
         Component := Caddies.Load_Component (Node);
         Assert (False, Message);
      exception
         when E : DB.Database_Error =>
            if DB.Parse_Error (E).Kind /= DB.Not_Found then
               raise;
            end if;
      end Assert_No_Component;

      Web       : constant Service_Catalog_Entry :=
        Submit_And_Assign ("web", "8080", Node_A, "www.example.com");
      Reports   : constant Service_Catalog_Entry :=
        Submit_And_Assign ("reports", "8081", Node_B);
      Metrics   : constant Service_Catalog_Entry :=
        Submit_And_Assign ("metrics", "9100", Node_C);
      Initial_A : constant Caddy.Caddy_Component :=
        Caddies.Ensure_Component (Node_A);
      pragma Unreferenced (Web, Metrics, Initial_A);
   begin
      Assert
        (Catalog.Update_On_Success (Reports.Id, Reports.Target_Version),
         "Record the existing non-Ingress deployment on Node B");
      Caddies.Set_Safety (Node_A, Caddy.Frozen);

      declare
         Before_A : constant Caddy.Caddy_Component :=
           Caddies.Load_Component (Node_A);
         API      : constant Service_Catalog_Entry :=
           Submit_And_Assign ("api", "8082", Node_A, "api.example.com");
         Update_B : constant Service_Catalog_Entry :=
           Submit_Service ("reports", "8081", "reports.example.com");
         pragma Unreferenced (API);
      begin
         Assert (Before_A.Safety = Caddy.Frozen, "Node A starts Frozen");
         Assert
           (Update_B.Id = Reports.Id
            and then Update_B.Target_Version > Reports.Target_Version,
            "Ingress submission must update the existing deployment target");
         Assert_No_Component
           (Node_B,
            "Node B must have no Caddy Component before reconciliation");

         Supervisor.Tick (D, Chan);

         Assert
           (Catalog.Get_By_Id (Reports.Id).Assigned_Node
            = (Present => True, Node_Id => Node_B),
            "Adding Ingress must preserve the Service assignment to Node B");
         Assert
           (Caddies.Load_Component (Node_A) = Before_A,
            "Adding another Ingress Service on Node A must preserve its Caddy state");
         declare
            Component : Caddy.Caddy_Component;
         begin
            Component := Caddies.Load_Component (Node_B);
            Assert
              (Component
               = (Node_Id              => Node_B,
                  Availability         => Caddy.Unavailable,
                  Safety               => Caddy.Ready,
                  Desired_Version      => (Present => False),
                  Known_Active_Version => (Present => False)),
               "Node B must get its own Caddy Component with default state");
         exception
            when E : DB.Database_Error =>
               if DB.Parse_Error (E).Kind /= DB.Not_Found then
                  raise;
               end if;
               Assert (False, "Tick must create a Caddy Component on Node B");
         end;
         Assert_No_Component
           (Node_C,
            "Node C has no Ingress and must not get a Caddy Component");
      end;
   end Test_Tick_Adds_Caddy_When_Assigned_Service_Gains_Ingress;

   procedure Test_Tick_Persists_First_Desired_Caddy_Version
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use type Caddy.Configuration_Version;
      use type Caddy.Version_Number;

      LF               : constant Character := ASCII.LF;
      Expected_Content : constant String :=
        "www.example.com {"
        & LF
        & "    reverse_proxy 127.0.0.1:8080"
        & LF
        & "}"
        & LF;
      --  SHA-256 of the literal Caddyfile above, computed with sha256sum.
      Expected_Hash    : constant Caddy.Content_Hash :=
        "b438351413b0a4a98ff3d12ab1fb18aa42cfb300fb32bc2a68998804db21735d";
      D                : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog          : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Services         : constant Svc_Repo.Service_Repository :=
        Svc_Repo.Bind (D);
      Caddies          : constant Repository.Caddy.Caddy_Repository :=
        Repository.Caddy.Bind (D);
      Node             : constant Node_Id_Type := Seed_Node (D, "node-1");
      Chan             : Podmander.Control_Channel.Channel;
      Result           : constant Stack_Submission.Submission_Result :=
        Stack_Submission.Submit
          (D,
           "[service.web]"
           & LF
           & "image = ""nginx:latest"""
           & LF
           & "ports = { http = { host = 8080, container = 80 } }"
           & LF
           & "[service.web.ingress]"
           & LF
           & "host = ""WWW.Example.COM"""
           & LF
           & "port = ""http"""
           & LF);
   begin
      Assert (Result.Ok, "Ingress fixture: " & To_String (Result.Message));
      declare
         Cat : constant Service_Catalog_Entry :=
           Catalog.Get_By_Service_Id (Services.Get_By_Name ("web").Id);
      begin
         Assert
           (Catalog.Assign_Node (Cat.Id, Node),
            "Fixture must assign the Ingress Service to the Node");
         Assert
           (Catalog.Update_On_Success (Cat.Id, Cat.Target_Version),
            "Fixture must record the successful Service deployment");
      end;

      Supervisor.Tick (D, Chan);

      declare
         Component : constant Caddy.Caddy_Component :=
           Caddies.Load_Component (Node);
      begin
         Assert
           (Component.Node_Id = Node, "Component must use the assigned Node");
         Assert
           (Component.Desired_Version.Present
            and then Component.Desired_Version.Value = 1,
            "Tick must persist desired Caddy Configuration Version 1 without a registered Agent");
         Assert
           (not Component.Known_Active_Version.Present,
            "Tick must not mark the desired Version as known active");

         declare
            Version : constant Caddy.Configuration_Version :=
              Caddies.Load_Version (Node, Component.Desired_Version.Value);
         begin
            Assert
              (Version
               = (Node_Id          => Node,
                  Number           => 1,
                  Content          => To_Unbounded_String (Expected_Content),
                  Hash             => Expected_Hash,
                  Source           => Caddy.Reconcile,
                  Previous_Version => (Present => False)),
               "Version 1 must store the canonical Caddyfile, its SHA-256, Reconcile source, and no predecessor");
         end;
      end;
   end Test_Tick_Persists_First_Desired_Caddy_Version;

   procedure Test_Tick_Versions_Caddy_From_Current_Ingress_Per_Node
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use type Caddy.Configuration_Version_Option;
      use type DB.Error_Kind;

      LF              : constant Character := ASCII.LF;
      Initial_A       : constant String :=
        "web.example.com {"
        & LF
        & "    reverse_proxy 127.0.0.1:8080"
        & LF
        & "}"
        & LF;
      Initial_B       : constant String :=
        "api.example.com {"
        & LF
        & "    reverse_proxy 127.0.0.1:8081"
        & LF
        & "}"
        & LF;
      Changed_A       : constant String :=
        "new.example.com {"
        & LF
        & "    reverse_proxy 127.0.0.1:8082"
        & LF
        & "}"
        & LF;
      Empty_Caddyfile : constant String := "http:// {" & LF & "}" & LF;
      First_Version   : constant Caddy.Configuration_Version_Option :=
        (Present => True, Value => 1);
      D               : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog         : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Services        : constant Svc_Repo.Service_Repository :=
        Svc_Repo.Bind (D);
      Caddies         : constant Repository.Caddy.Caddy_Repository :=
        Repository.Caddy.Bind (D);
      Node_A          : constant Node_Id_Type := Seed_Node (D, "node-a");
      Node_B          : constant Node_Id_Type := Seed_Node (D, "node-b");
      Chan            : Podmander.Control_Channel.Channel;

      function Submit_Service
        (Name, Host_Port : String; Host : String := "")
         return Service_Catalog_Entry
      is
         Service_Config : constant String :=
           "[service."
           & Name
           & "]"
           & LF
           & "image = ""nginx:latest"""
           & LF
           & "ports = { http = { host = "
           & Host_Port
           & ", container = 80 } }"
           & LF;
         Ingress_Config : constant String :=
           (if Host = ""
            then ""
            else
              "[service."
              & Name
              & ".ingress]"
              & LF
              & "host = """
              & Host
              & """"
              & LF
              & "port = ""http"""
              & LF);
         Result         : constant Stack_Submission.Submission_Result :=
           Stack_Submission.Submit (D, Service_Config & Ingress_Config);
      begin
         Assert
           (Result.Ok, Name & " submission: " & To_String (Result.Message));
         return Catalog.Get_By_Service_Id (Services.Get_By_Name (Name).Id);
      end Submit_Service;

      procedure Record_Deployment (Entry_Snapshot : Service_Catalog_Entry) is
      begin
         Assert
           (Catalog.Update_On_Success
              (Entry_Snapshot.Id, Entry_Snapshot.Target_Version),
            "Fixture must record the successful Service deployment");
      end Record_Deployment;

      procedure Assert_Desired
        (Node     : Node_Id_Type;
         Number   : Caddy.Version_Number;
         Content  : String;
         Context  : String;
         Previous : Caddy.Configuration_Version_Option := (Present => False))
      is
         Component : constant Caddy.Caddy_Component :=
           Caddies.Load_Component (Node);
      begin
         Assert
           (Component.Desired_Version = (Present => True, Value => Number),
            Context & ": wrong desired Version number");
         declare
            Version : constant Caddy.Configuration_Version :=
              Caddies.Load_Version (Node, Number);
         begin
            Assert
              (To_String (Version.Content) = Content,
               Context & ": wrong canonical Caddyfile bytes");
            Assert
              (Version.Previous_Version = Previous,
               Context & ": wrong predecessor");
         end;
      end Assert_Desired;

      procedure Assert_A_Still_At_Baseline (Context : String) is
         Unexpected : Caddy.Configuration_Version;
         pragma Unreferenced (Unexpected);
      begin
         Assert_Desired (Node_A, 1, Initial_A, Context);
         begin
            Unexpected := Caddies.Load_Version (Node_A, 2);
            Assert (False, Context & ": must not append a hidden Version 2");
         exception
            when E : DB.Database_Error =>
               if DB.Parse_Error (E).Kind /= DB.Not_Found then
                  raise;
               end if;
         end;
      end Assert_A_Still_At_Baseline;

      Web : constant Service_Catalog_Entry :=
        Submit_Service ("web", "8080", "web.example.com");
      API : constant Service_Catalog_Entry :=
        Submit_Service ("api", "8081", "api.example.com");
   begin
      Assert (Catalog.Assign_Node (Web.Id, Node_A), "Assign web to Node A");
      Assert (Catalog.Assign_Node (API.Id, Node_B), "Assign api to Node B");
      Record_Deployment (Web);
      Record_Deployment (API);
      Supervisor.Tick (D, Chan);
      Assert_Desired (Node_A, 1, Initial_A, "Node A baseline");
      Assert_Desired (Node_B, 1, Initial_B, "Node B baseline");
      --  Supply a confirmed predecessor without exercising Caddy delivery.
      Caddies.Set_Known_Active_Version (Node_A, First_Version);

      declare
         Change : constant Service_Catalog_Entry :=
           Submit_Service ("web", "8082", "new.example.com");
      begin
         Assert
           (Change.Id = Web.Id
            and then Change.Target_Version > Web.Target_Version
            and then Change.State = Pending
            and then Change.Assigned_Node
                     = (Present => True, Node_Id => Node_A),
            "Fixture must submit a pending update to the Service on Node A");
         Supervisor.Tick (D, Chan);
         Assert_A_Still_At_Baseline ("Pending Service update");

         Assert
           (Catalog.Update_On_Failure (Change.Id),
            "Fixture must record the failed Service deployment");
         Supervisor.Tick (D, Chan);
         Assert_A_Still_At_Baseline ("Failed Service update");
         Supervisor.Tick (D, Chan);
         Assert_A_Still_At_Baseline ("Repeated Tick after failure");

         Record_Deployment (Change);
      end;
      Supervisor.Tick (D, Chan);
      Assert_Desired (Node_A, 2, Changed_A, "Deployed update", First_Version);
      Assert
        (Caddies.Load_Component (Node_A).Known_Active_Version = First_Version,
         "Rendering Version 2 must not move Node A's known-active reference");

      Record_Deployment (Submit_Service ("web", "8082"));
      Supervisor.Tick (D, Chan);
      Assert_Desired
        (Node_A, 3, Empty_Caddyfile, "Removed last Ingress", First_Version);
      Assert
        (Caddies.Load_Component (Node_A).Known_Active_Version = First_Version,
         "Removing the last Ingress must not move Node A's known-active reference");
      Assert_Desired (Node_B, 1, Initial_B, "Node B after changes on Node A");
   end Test_Tick_Versions_Caddy_From_Current_Ingress_Per_Node;

   procedure Test_Tick_Rolls_Back_Caddy_When_Desired_Write_Fails
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use type Caddy.Configuration_Version_Option;
      package IO renames Ada.Text_IO;

      Diagnostic : constant String := "fixture rejected Node A Caddy desired";
      First      : constant Caddy.Configuration_Version_Option :=
        (Present => True, Value => 1);
      LF         : constant Character := ASCII.LF;
      D          : aliased DB.DB_Handle := DB.Open (":memory:");
      Catalog    : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (D);
      Services   : constant Svc_Repo.Service_Repository := Svc_Repo.Bind (D);
      Caddies    : constant Repository.Caddy.Caddy_Repository :=
        Repository.Caddy.Bind (D);
      Node_A     : constant Node_Id_Type := Seed_Node (D, "node-a");
      Node_B     : constant Node_Id_Type := Seed_Node (D, "node-b");
      Chan       : Podmander.Control_Channel.Channel;

      procedure Seed_Deployed_Ingress
        (Name, Host_Port : String; Node : Node_Id_Type)
      is
         Result    : constant Stack_Submission.Submission_Result :=
           Stack_Submission.Submit
             (D,
              "[service."
              & Name
              & "]"
              & LF
              & "image = ""nginx:latest"""
              & LF
              & "ports = { http = { host = "
              & Host_Port
              & ", container = 80 } }"
              & LF
              & "[service."
              & Name
              & ".ingress]"
              & LF
              & "host = """
              & Name
              & ".example.com"""
              & LF
              & "port = ""http"""
              & LF);
         Placement : Service_Catalog_Entry;
         Component : Caddy.Caddy_Component;
      begin
         Assert
           (Result.Ok, Name & " submission: " & To_String (Result.Message));
         Placement :=
           Catalog.Get_By_Service_Id (Services.Get_By_Name (Name).Id);
         Assert (Catalog.Assign_Node (Placement.Id, Node), "Assign " & Name);
         Assert
           (Catalog.Update_On_Success (Placement.Id, Placement.Target_Version),
            "Record successful deployment of " & Name);
         Component := Caddies.Ensure_Component (Node);
         Assert
           (not Component.Desired_Version.Present
            and then not Caddies.Latest_Version (Node).Present,
            "Fixture must start without Caddy Versions for " & Name);
      end Seed_Deployed_Ingress;

      function Tick_With_Captured_Log return Unbounded_String is
         Prior_Output  : constant IO.File_Type := IO.Current_Output;
         Prior_Level   : constant Logging.Log_Level := Logging.Get_Level;
         Prior_Enabled : constant Boolean := Logging.Output_Enabled;
         Sink          : IO.File_Type;
         Captured      : Unbounded_String;

         procedure Restore_Logging is
         begin
            Logging.Set_Output_Enabled (Prior_Enabled);
            Logging.Set_Level (Prior_Level);
            IO.Set_Output (Prior_Output);
         end Restore_Logging;
      begin
         IO.Create (Sink);
         IO.Set_Output (Sink);
         Logging.Set_Level (Logging.Warning);
         Logging.Set_Output_Enabled (True);
         Supervisor.Tick (D, Chan);
         Restore_Logging;

         IO.Reset (Sink, IO.In_File);
         while not IO.End_Of_File (Sink) loop
            Append (Captured, IO.Get_Line (Sink) & LF);
         end loop;
         IO.Close (Sink);
         return Captured;
      exception
         when others =>
            Restore_Logging;
            if IO.Is_Open (Sink) then
               IO.Close (Sink);
            end if;
            raise;
      end Tick_With_Captured_Log;
   begin
      Seed_Deployed_Ingress ("web", "8080", Node_A);
      Seed_Deployed_Ingress ("api", "8081", Node_B);
      DB.Execute
        (D,
         "CREATE TEMP TRIGGER reject_node_a_desired "
         & "BEFORE UPDATE OF desired_version ON caddy_components "
         & "WHEN NEW.node_id = "
         & Node_A'Image
         & " AND NEW.desired_version IS NOT NULL "
         & "BEGIN SELECT RAISE(ABORT, '"
         & Diagnostic
         & "'); END;");

      declare
         Captured : constant Unbounded_String := Tick_With_Captured_Log;
      begin
         Assert
           (Index (Captured, "CONSTRAINT") /= 0
            and then Count (Captured, [LF]) = 1,
            "Tick must log only the injected SQLite constraint error: "
            & To_String (Captured));
      end;
      Assert
        (not Caddies.Load_Component (Node_A).Desired_Version.Present,
         "Node A must not get a desired pointer after the rejected write");
      Assert
        (not Caddies.Latest_Version (Node_A).Present,
         "Node A's Version 1 must roll back with the rejected pointer write");
      Assert
        (Caddies.Load_Component (Node_B).Desired_Version = First
         and then Caddies.Latest_Version (Node_B) = First,
         "Node B must still persist its desired Version 1");

      DB.Execute (D, "DROP TRIGGER reject_node_a_desired");
      Supervisor.Tick (D, Chan);
      Assert
        (Caddies.Load_Component (Node_A).Desired_Version = First
         and then Caddies.Latest_Version (Node_A) = First,
         "Node A must persist desired Version 1 once SQLite accepts the write");
   end Test_Tick_Rolls_Back_Caddy_When_Desired_Write_Fails;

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
         Test_Tick_Initializes_Caddy_Without_Registered_Agent'Access,
         "Tick initializes Caddy for assigned Ingress without an Agent");
      Register_Routine
        (T,
         Test_Tick_Adds_Caddy_When_Assigned_Service_Gains_Ingress'Access,
         "Tick initializes Caddy independently when a Service gains Ingress");
      Register_Routine
        (T,
         Test_Tick_Persists_First_Desired_Caddy_Version'Access,
         "Tick persists the first desired Caddy Version without an Agent");
      Register_Routine
        (T,
         Test_Tick_Versions_Caddy_From_Current_Ingress_Per_Node'Access,
         "Tick versions Caddy independently from each Node's current Ingress");
      Register_Routine
        (T,
         Test_Tick_Rolls_Back_Caddy_When_Desired_Write_Fails'Access,
         "Tick rolls back the Caddy Version when saving desired fails");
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
