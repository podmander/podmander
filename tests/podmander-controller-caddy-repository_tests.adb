--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Calendar.Formatting;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Exceptions;
with Ada.Finalization;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with AUnit.Simple_Test_Cases;
with GNAT.OS_Lib;
with Podmander.Controller.Repository.Caddy;
with Podmander.Controller.Repository.Node;
with Podmander.Database;
with Podmander.Types;

package body Podmander.Controller.Caddy.Repository_Tests is

   use AUnit.Assertions;
   use type Podmander.Types.Node_Id_Type;

   package Caddy_Repos renames Podmander.Controller.Repository.Caddy;
   package Node_Repo renames Podmander.Controller.Repository.Node;

   TEST_DIRECTORY : constant String :=
     Ada.Directories.Compose
       (Ada.Environment_Variables.Value ("TMPDIR", "/tmp"),
        "podmander-caddy-reopen-"
        & Ada.Strings.Fixed.Trim
            (GNAT.OS_Lib.Pid_To_Integer (GNAT.OS_Lib.Current_Process_Id)'Image,
             Ada.Strings.Both));

   type Temporary_Directory is new Ada.Finalization.Limited_Controlled
   with null record;

   overriding
   procedure Initialize (Directory : in out Temporary_Directory);
   overriding
   procedure Finalize (Directory : in out Temporary_Directory);

   overriding
   procedure Initialize (Directory : in out Temporary_Directory) is
      pragma Unreferenced (Directory);
   begin
      Ada.Directories.Create_Directory (TEST_DIRECTORY);
   end Initialize;

   overriding
   procedure Finalize (Directory : in out Temporary_Directory) is
      pragma Unreferenced (Directory);
   begin
      Ada.Directories.Delete_Tree (TEST_DIRECTORY);
   end Finalize;

   type Component_Defaults_Test is new AUnit.Simple_Test_Cases.Test_Case
   with null record;
   type Component_Defaults_Test_Access is access all Component_Defaults_Test;

   overriding
   function Name (Test : Component_Defaults_Test) return AUnit.Message_String;
   overriding
   procedure Run_Test (Test : in out Component_Defaults_Test);

   overriding
   function Name (Test : Component_Defaults_Test) return AUnit.Message_String
   is
      pragma Unreferenced (Test);
   begin
      return
        AUnit.Format
          ("Caddy repository: component defaults persist after database reopen");
   end Name;

   overriding
   procedure Run_Test (Test : in out Component_Defaults_Test) is
      pragma Unreferenced (Test);
      Directory : Temporary_Directory;
      pragma Unreferenced (Directory);
      PATH      : constant String :=
        Ada.Directories.Compose (TEST_DIRECTORY, "controller.db");
      Node_Id   : Podmander.Types.Node_Id_Type;
   begin
      declare
         DB           : aliased Database.DB_Handle := Database.Open (PATH);
         Repo         : constant Caddy_Repos.Caddy_Repository :=
           Caddy_Repos.Bind (DB);
         Nodes        : constant Node_Repo.Node_Repository :=
           Node_Repo.Bind (DB);
         Created_Node : constant Podmander.Types.Node_Id_Type :=
           Nodes.Create_Or_Get ("caddy-host");
         Ensured      : constant Caddy_Component :=
           Repo.Ensure_Component (Created_Node);
         pragma Unreferenced (Ensured);
      begin
         Node_Id := Created_Node;
      end;

      declare
         DB   : aliased Database.DB_Handle := Database.Open (PATH);
         Repo : constant Caddy_Repos.Caddy_Repository := Caddy_Repos.Bind (DB);
      begin
         declare
            Component : constant Caddy_Component :=
              Repo.Load_Component (Node_Id);
         begin
            Assert
              (Component.Node_Id = Node_Id,
               "Loaded component belongs to a different Node");
            Assert
              (Component.Availability = Unavailable,
               "Expected Unavailable after reopen");
            Assert (Component.Safety = Ready, "Expected Ready after reopen");
            Assert
              (not Component.Desired_Version.Present,
               "Expected no desired Version");
            Assert
              (not Component.Known_Active_Version.Present,
               "Expected no known-active Version");
         end;
      exception
         when Error : Database.Database_Error =>
            Assert
              (False,
               "Could not load Caddy Component for Node"
               & Node_Id'Image
               & " after reopen: "
               & Ada.Exceptions.Exception_Message (Error));
      end;
   end Run_Test;

   type Desired_Version_Test is new AUnit.Simple_Test_Cases.Test_Case
   with null record;
   type Desired_Version_Test_Access is access all Desired_Version_Test;

   overriding
   function Name (Test : Desired_Version_Test) return AUnit.Message_String;
   overriding
   procedure Run_Test (Test : in out Desired_Version_Test);

   overriding
   function Name (Test : Desired_Version_Test) return AUnit.Message_String is
      pragma Unreferenced (Test);
   begin
      return
        AUnit.Format
          ("Caddy repository: advancing desired Version preserves active state and scoped history");
   end Name;

   function Load_Existing_Component
     (Repo    : Caddy_Repos.Caddy_Repository;
      Node_Id : Podmander.Types.Node_Id_Type) return Caddy_Component is
   begin
      return Repo.Load_Component (Node_Id);
   exception
      when Error : Database.Database_Error =>
         Assert
           (False,
            "Could not load Caddy Component for Node"
            & Node_Id'Image
            & ": "
            & Ada.Exceptions.Exception_Message (Error));
         raise;
   end Load_Existing_Component;

   function Load_Existing_Version
     (Repo    : Caddy_Repos.Caddy_Repository;
      Node_Id : Podmander.Types.Node_Id_Type;
      Number  : Version_Number) return Configuration_Version is
   begin
      return Repo.Load_Version (Node_Id => Node_Id, Number => Number);
   exception
      when Error : Database.Database_Error =>
         Assert
           (False,
            "Could not load Caddy Version"
            & Number'Image
            & " for Node"
            & Node_Id'Image
            & ": "
            & Ada.Exceptions.Exception_Message (Error));
         raise;
   end Load_Existing_Version;

   overriding
   procedure Run_Test (Test : in out Desired_Version_Test) is
      pragma Unreferenced (Test);
      use Ada.Strings.Unbounded;

      ORIGINAL_CONTENT : constant String := "{""apps"":{}}" & ASCII.LF;
      NEXT_CONTENT     : constant String :=
        "{""apps"":{""http"":{""servers"":{}}}}" & ASCII.LF;
      OTHER_CONTENT    : constant String :=
        "{""apps"":{""tls"":{}}}" & ASCII.LF;
      ORIGINAL_HASH    : constant Content_Hash :=
        "193b397bc76f701fb7743b04aad9633a07193830bd02112d1daa2f3e55f3713d";
      NEXT_HASH        : constant Content_Hash :=
        "c9c643a1000bfffb5a2e3652ac36ee3230dbe2f904ee320750fb3791cbe5b995";
      OTHER_HASH       : constant Content_Hash :=
        "119edf9246b861d5faa6af1e4e4aecf9eeb55871079a07cc37223d77597e1bc9";
      NO_VERSION       : constant Configuration_Version_Option :=
        (Present => False);
      FIRST_VERSION    : constant Configuration_Version_Option :=
        (Present => True, Value => 1);
      SECOND_VERSION   : constant Configuration_Version_Option :=
        (Present => True, Value => 2);

      DB                  : aliased Database.DB_Handle :=
        Database.Open (":memory:");
      Repo                : constant Caddy_Repos.Caddy_Repository :=
        Caddy_Repos.Bind (DB);
      Nodes               : constant Node_Repo.Node_Repository :=
        Node_Repo.Bind (DB);
      PRIMARY_NODE        : constant Podmander.Types.Node_Id_Type :=
        Nodes.Create_Or_Get ("primary-caddy-host");
      SECONDARY_NODE      : constant Podmander.Types.Node_Id_Type :=
        Nodes.Create_Or_Get ("secondary-caddy-host");
      PRIMARY_COMPONENT   : constant Caddy_Component :=
        Repo.Ensure_Component (PRIMARY_NODE);
      SECONDARY_COMPONENT : constant Caddy_Component :=
        Repo.Ensure_Component (SECONDARY_NODE);
      pragma Unreferenced (PRIMARY_COMPONENT, SECONDARY_COMPONENT);

      ORIGINAL_STATE : constant Caddy_Component :=
        (Node_Id              => PRIMARY_NODE,
         Availability         => Available,
         Safety               => Frozen,
         Desired_Version      => FIRST_VERSION,
         Known_Active_Version => FIRST_VERSION);
      ADVANCED_STATE : constant Caddy_Component :=
        (ORIGINAL_STATE with delta Desired_Version => SECOND_VERSION);
   begin
      Assert
        (Repo.Append_Version
           (Node_Id => PRIMARY_NODE,
            Content => ORIGINAL_CONTENT,
            Hash    => ORIGINAL_HASH)
         = 1,
         "Expected the primary Component's first Version to be numbered 1");
      Repo.Set_Desired_Version
        (Node_Id => PRIMARY_NODE, Version => FIRST_VERSION);
      Repo.Set_Known_Active_Version
        (Node_Id => PRIMARY_NODE, Version => FIRST_VERSION);
      Repo.Set_Availability
        (Node_Id => PRIMARY_NODE, Availability => Available);
      Repo.Set_Safety (Node_Id => PRIMARY_NODE, Safety => Frozen);

      Assert
        (Repo.Append_Version
           (Node_Id          => PRIMARY_NODE,
            Content          => NEXT_CONTENT,
            Hash             => NEXT_HASH,
            Previous_Version => FIRST_VERSION)
         = 2,
         "Expected the primary Component's second Version to be numbered 2");
      Assert
        (Load_Existing_Component (Repo, PRIMARY_NODE) = ORIGINAL_STATE,
         "Appending Version 2 must preserve the Component state with both references at Version 1");

      Repo.Set_Desired_Version
        (Node_Id => PRIMARY_NODE, Version => SECOND_VERSION);
      Assert
        (Load_Existing_Component (Repo, PRIMARY_NODE) = ADVANCED_STATE,
         "Setting desired Version 2 must preserve Available/Frozen and known-active Version 1");
      Assert
        (Repo.Ensure_Component (PRIMARY_NODE) = ADVANCED_STATE,
         "Re-ensuring must return Available/Frozen with desired Version 2 and known-active Version 1");
      Assert
        (Load_Existing_Component (Repo, PRIMARY_NODE) = ADVANCED_STATE,
         "Expected Available/Frozen with desired Version 2 and known-active Version 1 after re-ensuring");

      Assert
        (Repo.Append_Version
           (Node_Id => SECONDARY_NODE,
            Content => OTHER_CONTENT,
            Hash    => OTHER_HASH)
         = 1,
         "Expected the secondary Component to start its own Version numbering at 1");

      Assert
        (Load_Existing_Version
           (Repo => Repo, Node_Id => PRIMARY_NODE, Number => 1)
         = (Node_Id          => PRIMARY_NODE,
            Number           => 1,
            Content          => To_Unbounded_String (ORIGINAL_CONTENT),
            Hash             => ORIGINAL_HASH,
            Source           => Reconcile,
            Previous_Version => NO_VERSION),
         "Expected the primary Component's original Version 1 snapshot to remain unchanged");
      Assert
        (Load_Existing_Version
           (Repo => Repo, Node_Id => PRIMARY_NODE, Number => 2)
         = (Node_Id          => PRIMARY_NODE,
            Number           => 2,
            Content          => To_Unbounded_String (NEXT_CONTENT),
            Hash             => NEXT_HASH,
            Source           => Reconcile,
            Previous_Version => FIRST_VERSION),
         "Expected Version 2 to retain its exact content, hash, Reconcile source, and Version 1 lineage");
      Assert
        (Load_Existing_Version
           (Repo => Repo, Node_Id => SECONDARY_NODE, Number => 1)
         = (Node_Id          => SECONDARY_NODE,
            Number           => 1,
            Content          => To_Unbounded_String (OTHER_CONTENT),
            Hash             => OTHER_HASH,
            Source           => Reconcile,
            Previous_Version => NO_VERSION),
         "Expected the secondary Component's Version 1 snapshot, not the primary Component's Version 1");
   end Run_Test;

   type Attempt_Resolution_Test is new AUnit.Simple_Test_Cases.Test_Case
   with null record;
   type Attempt_Resolution_Test_Access is access all Attempt_Resolution_Test;

   overriding
   function Name (Test : Attempt_Resolution_Test) return AUnit.Message_String;
   overriding
   procedure Run_Test (Test : in out Attempt_Resolution_Test);

   overriding
   function Name (Test : Attempt_Resolution_Test) return AUnit.Message_String
   is
      pragma Unreferenced (Test);
   begin
      return
        AUnit.Format
          ("Caddy repository: unknown Attempt can be resolved after reopen without losing send facts");
   end Name;

   function Load_Existing_Attempt
     (Repo : Caddy_Repos.Caddy_Repository; Id : Attempt_Id)
      return Caddy_Apply_Attempt is
   begin
      return Repo.Load_Attempt (Id);
   exception
      when Error : Database.Database_Error =>
         Assert
           (False,
            "Could not load Caddy Apply Attempt"
            & Id'Image
            & ": "
            & Ada.Exceptions.Exception_Message (Error));
         raise;
   end Load_Existing_Attempt;

   overriding
   procedure Run_Test (Test : in out Attempt_Resolution_Test) is
      pragma Unreferenced (Test);
      Directory        : Temporary_Directory;
      pragma Unreferenced (Directory);
      PATH             : constant String :=
        Ada.Directories.Compose (TEST_DIRECTORY, "attempts.db");
      SENT_AT          : constant Ada.Calendar.Time :=
        Ada.Calendar.Formatting.Time_Of
          (Year       => 2026,
           Month      => 1,
           Day        => 15,
           Hour       => 10,
           Minute     => 30,
           Second     => 5,
           Sub_Second => 0.125);
      DEADLINE         : constant Ada.Calendar.Time :=
        Ada.Calendar.Formatting.Time_Of
          (Year       => 2026,
           Month      => 1,
           Day        => 15,
           Hour       => 10,
           Minute     => 30,
           Second     => 35,
           Sub_Second => 0.875);
      PREDECESSOR      : constant Hash_Option :=
        (Present => True,
         Value   =>
           "c9c643a1000bfffb5a2e3652ac36ee3230dbe2f904ee320750fb3791cbe5b995");
      OBSERVED_ACTIVE  : constant Hash_Option :=
        (Present => True,
         Value   =>
           "119edf9246b861d5faa6af1e4e4aecf9eeb55871079a07cc37223d77597e1bc9");
      FAILURE          : constant Failure_Stage_Option :=
        (Present => True, Value => Stale_Predecessor);
      EVIDENCE         : constant Diagnostic_Option :=
        (Present => True,
         Value   =>
           Ada.Strings.Unbounded.To_Unbounded_String
             ("The expected predecessor was no longer active."));
      Expected_Attempt : Caddy_Apply_Attempt;
   begin
      declare
         DB        : aliased Database.DB_Handle := Database.Open (PATH);
         Repo      : constant Caddy_Repos.Caddy_Repository :=
           Caddy_Repos.Bind (DB);
         Nodes     : constant Node_Repo.Node_Repository := Node_Repo.Bind (DB);
         NODE_ID   : constant Podmander.Types.Node_Id_Type :=
           Nodes.Create_Or_Get ("attempt-caddy-host");
         COMPONENT : constant Caddy_Component :=
           Repo.Ensure_Component (NODE_ID);
         pragma Unreferenced (COMPONENT);
         VERSION   : constant Version_Number :=
           Repo.Append_Version
             (Node_Id => NODE_ID,
              Content => "{""apps"":{}}" & ASCII.LF,
              Hash    =>
                "193b397bc76f701fb7743b04aad9633a07193830bd02112d1daa2f3e55f3713d");
         ID        : constant Attempt_Id :=
           Repo.Prepare_Attempt
             (Node_Id                => NODE_ID,
              Version                => VERSION,
              Expected_Previous_Hash => PREDECESSOR);
      begin
         Expected_Attempt :=
           (Id                     => ID,
            Node_Id                => NODE_ID,
            Version                => VERSION,
            Expected_Previous_Hash => PREDECESSOR,
            State                  => Prepared,
            Sent_At                => (Present => False),
            Deadline               => (Present => False),
            Active_Hash            => (Present => False),
            Stage                  => (Present => False),
            Diagnostic             => (Present => False));
         Assert
           (Load_Existing_Attempt (Repo, ID) = Expected_Attempt,
            "Expected Prepared with its predecessor hash and no send or result fields");

         Repo.Record_Send (Id => ID, Sent_At => SENT_AT, Deadline => DEADLINE);
         Expected_Attempt.State := Sent;
         Expected_Attempt.Sent_At := (Present => True, Value => SENT_AT);
         Expected_Attempt.Deadline := (Present => True, Value => DEADLINE);
         Assert
           (Load_Existing_Attempt (Repo, ID) = Expected_Attempt,
            "Expected Sent with the supplied send time and deadline, including fractional seconds");

         Repo.Record_Outcome (Id => ID, Outcome => Unknown);
         Expected_Attempt.State := Unknown;
      end;

      declare
         DB   : aliased Database.DB_Handle := Database.Open (PATH);
         Repo : constant Caddy_Repos.Caddy_Repository := Caddy_Repos.Bind (DB);
         ID   : constant Attempt_Id := Expected_Attempt.Id;
      begin
         Assert
           (Load_Existing_Attempt (Repo, ID) = Expected_Attempt,
            "Expected Unknown with unchanged identity and send facts and no evidence after reopen");

         Repo.Record_Outcome
           (Id          => ID,
            Outcome     => Failed,
            Active_Hash => OBSERVED_ACTIVE,
            Stage       => FAILURE,
            Diagnostic  => EVIDENCE);
         Expected_Attempt.State := Failed;
         Expected_Attempt.Active_Hash := OBSERVED_ACTIVE;
         Expected_Attempt.Stage := FAILURE;
         Expected_Attempt.Diagnostic := EVIDENCE;
         Assert
           (Load_Existing_Attempt (Repo, ID) = Expected_Attempt,
            "Expected Failed with exact result evidence and preserved identity, predecessor, and send facts");

         declare
            LATER_ID : constant Attempt_Id :=
              Repo.Prepare_Attempt
                (Node_Id => Expected_Attempt.Node_Id,
                 Version => Expected_Attempt.Version);
         begin
            Assert
              (LATER_ID > ID,
               "Expected the later Attempt to have a strictly greater ID after reopen");
            Assert
              (not Load_Existing_Attempt (Repo, LATER_ID)
                     .Expected_Previous_Hash
                     .Present,
               "Expected no predecessor for the later Attempt");
         end;
      end;
   end Run_Test;

   type Attempt_Slot_Test is new AUnit.Simple_Test_Cases.Test_Case
   with null record;
   type Attempt_Slot_Test_Access is access all Attempt_Slot_Test;

   overriding
   function Name (Test : Attempt_Slot_Test) return AUnit.Message_String;
   overriding
   procedure Run_Test (Test : in out Attempt_Slot_Test);

   overriding
   function Name (Test : Attempt_Slot_Test) return AUnit.Message_String is
      pragma Unreferenced (Test);
   begin
      return
        AUnit.Format
          ("Caddy database: SQLite enforces one global Prepared or Sent Attempt");
   end Name;

   function Insert_Prepared
     (DB      : in out Database.DB_Handle;
      Node_Id : Podmander.Types.Node_Id_Type;
      Version : Version_Number) return Attempt_Id
   is
      Query : Database.Query_Handle :=
        Database.Prepare
          (DB,
           "INSERT INTO caddy_apply_attempts (node_id, version, state) "
           & "VALUES (?, ?, 0) RETURNING id");
   begin
      Database.Bind_Int (QH => Query, Index => 1, Value => Integer (Node_Id));
      Database.Bind_Int (QH => Query, Index => 2, Value => Integer (Version));
      Assert
        (Database.Step (Query),
         "Expected SQLite to return the inserted Attempt ID");
      declare
         ID : constant Attempt_Id :=
           Attempt_Id (Database.Column_Int (Query, 0));
      begin
         Assert
           (not Database.Step (Query), "Expected a single inserted Attempt");
         return ID;
      end;
   end Insert_Prepared;

   procedure Assert_Prepared_Insert_Rejected
     (DB             : in out Database.DB_Handle;
      Node_Id        : Podmander.Types.Node_Id_Type;
      Version        : Version_Number;
      Occupied_State : Attempt_State)
   is
      use type Database.Error_Kind;
   begin
      declare
         INSERTED_ID : constant Attempt_Id :=
           Insert_Prepared (DB => DB, Node_Id => Node_Id, Version => Version);
      begin
         Assert
           (False,
            "SQLite allowed Prepared Attempt"
            & INSERTED_ID'Image
            & " on another Component while the existing Attempt was "
            & Occupied_State'Image);
      end;
   exception
      when Error : Database.Database_Error =>
         if Database.Parse_Error (Error).Kind /= Database.Constraint_Violation
         then
            raise;
         end if;
   end Assert_Prepared_Insert_Rejected;

   overriding
   procedure Run_Test (Test : in out Attempt_Slot_Test) is
      pragma Unreferenced (Test);
      CONTENT_V1 : constant String := "{""apps"":{}}" & ASCII.LF;
      HASH_V1    : constant Content_Hash :=
        "193b397bc76f701fb7743b04aad9633a07193830bd02112d1daa2f3e55f3713d";
      CONTENT_V2 : constant String := "{""apps"":{""tls"":{}}}" & ASCII.LF;
      HASH_V2    : constant Content_Hash :=
        "119edf9246b861d5faa6af1e4e4aecf9eeb55871079a07cc37223d77597e1bc9";
      SENT_AT    : constant Ada.Calendar.Time :=
        Ada.Calendar.Formatting.Time_Of
          (Year   => 2026,
           Month  => 1,
           Day    => 15,
           Hour   => 10,
           Minute => 30,
           Second => 0);
      DEADLINE   : constant Ada.Calendar.Time :=
        Ada.Calendar.Formatting.Time_Of
          (Year   => 2026,
           Month  => 1,
           Day    => 15,
           Hour   => 10,
           Minute => 31,
           Second => 0);

      DB                : aliased Database.DB_Handle :=
        Database.Open (":memory:");
      Repo              : constant Caddy_Repos.Caddy_Repository :=
        Caddy_Repos.Bind (DB);
      Nodes             : constant Node_Repo.Node_Repository :=
        Node_Repo.Bind (DB);
      FIRST_NODE        : constant Podmander.Types.Node_Id_Type :=
        Nodes.Create_Or_Get ("first-slot-host");
      SECOND_NODE       : constant Podmander.Types.Node_Id_Type :=
        Nodes.Create_Or_Get ("second-slot-host");
      FIRST_COMPONENT   : constant Caddy_Component :=
        Repo.Ensure_Component (FIRST_NODE);
      SECOND_COMPONENT  : constant Caddy_Component :=
        Repo.Ensure_Component (SECOND_NODE);
      pragma Unreferenced (FIRST_COMPONENT, SECOND_COMPONENT);
      FIRST_VERSION     : constant Version_Number :=
        Repo.Append_Version
          (Node_Id => FIRST_NODE, Content => CONTENT_V1, Hash => HASH_V1);
      SECOND_NODE_V1    : constant Version_Number :=
        Repo.Append_Version
          (Node_Id => SECOND_NODE, Content => CONTENT_V1, Hash => HASH_V1);
      pragma Unreferenced (SECOND_NODE_V1);
      SECOND_VERSION    : constant Version_Number :=
        Repo.Append_Version
          (Node_Id => SECOND_NODE, Content => CONTENT_V2, Hash => HASH_V2);
      ID                : constant Attempt_Id :=
        Repo.Prepare_Attempt (Node_Id => FIRST_NODE, Version => FIRST_VERSION);
      EXPECTED_PREPARED : constant Caddy_Apply_Attempt :=
        (Id                     => ID,
         Node_Id                => FIRST_NODE,
         Version                => FIRST_VERSION,
         Expected_Previous_Hash => (Present => False),
         State                  => Prepared,
         Sent_At                => (Present => False),
         Deadline               => (Present => False),
         Active_Hash            => (Present => False),
         Stage                  => (Present => False),
         Diagnostic             => (Present => False));
      EXPECTED_SENT     : constant Caddy_Apply_Attempt :=
        (EXPECTED_PREPARED
         with delta
           State    => Sent,
           Sent_At  => (Present => True, Value => SENT_AT),
           Deadline => (Present => True, Value => DEADLINE));
   begin
      Assert
        (FIRST_NODE /= SECOND_NODE and then FIRST_VERSION /= SECOND_VERSION,
         "Expected contenders with distinct Nodes and Version numbers");
      Assert_Prepared_Insert_Rejected
        (DB             => DB,
         Node_Id        => SECOND_NODE,
         Version        => SECOND_VERSION,
         Occupied_State => Prepared);
      Assert
        (Load_Existing_Attempt (Repo, ID) = EXPECTED_PREPARED,
         "The rejected insert must leave the first Prepared Attempt intact");

      Repo.Record_Send (Id => ID, Sent_At => SENT_AT, Deadline => DEADLINE);
      Assert_Prepared_Insert_Rejected
        (DB             => DB,
         Node_Id        => SECOND_NODE,
         Version        => SECOND_VERSION,
         Occupied_State => Sent);
      Assert
        (Load_Existing_Attempt (Repo, ID) = EXPECTED_SENT,
         "The rejected insert must leave the first Sent Attempt and its send facts intact");

      Repo.Record_Outcome
        (Id          => ID,
         Outcome     => Applied,
         Active_Hash => (Present => True, Value => HASH_V1));
      Assert
        (Load_Existing_Attempt (Repo, ID).State = Applied,
         "Expected the first Attempt to reach Applied before retrying the direct insert");
      declare
         NEXT_ID      : constant Attempt_Id :=
           Insert_Prepared
             (DB => DB, Node_Id => SECOND_NODE, Version => SECOND_VERSION);
         NEXT_ATTEMPT : constant Caddy_Apply_Attempt :=
           Load_Existing_Attempt (Repo, NEXT_ID);
      begin
         Assert
           (NEXT_ATTEMPT.Id = NEXT_ID
            and then NEXT_ATTEMPT.Node_Id = SECOND_NODE
            and then NEXT_ATTEMPT.Version = SECOND_VERSION
            and then NEXT_ATTEMPT.State = Prepared,
            "Expected the direct insert to persist the second Component's Prepared Attempt after Applied");
      end;
   end Run_Test;

   type Version_Ownership_Test is new AUnit.Simple_Test_Cases.Test_Case
   with null record;
   type Version_Ownership_Test_Access is access all Version_Ownership_Test;

   overriding
   function Name (Test : Version_Ownership_Test) return AUnit.Message_String;
   overriding
   procedure Run_Test (Test : in out Version_Ownership_Test);

   overriding
   function Name (Test : Version_Ownership_Test) return AUnit.Message_String is
      pragma Unreferenced (Test);
   begin
      return
        AUnit.Format
          ("Caddy repository: references and Attempts reject another Component's Version");
   end Name;

   overriding
   procedure Run_Test (Test : in out Version_Ownership_Test) is
      pragma Unreferenced (Test);
      use type Database.Error_Kind;

      CONTENT_V1      : constant String := "{""apps"":{}}" & ASCII.LF;
      HASH_V1         : constant Content_Hash :=
        "193b397bc76f701fb7743b04aad9633a07193830bd02112d1daa2f3e55f3713d";
      CONTENT_V2      : constant String :=
        "{""apps"":{""tls"":{}}}" & ASCII.LF;
      HASH_V2         : constant Content_Hash :=
        "119edf9246b861d5faa6af1e4e4aecf9eeb55871079a07cc37223d77597e1bc9";
      LOCAL_VERSION   : constant Configuration_Version_Option :=
        (Present => True, Value => 1);
      FOREIGN_VERSION : constant Configuration_Version_Option :=
        (Present => True, Value => 2);

      DB               : aliased Database.DB_Handle :=
        Database.Open (":memory:");
      Repo             : constant Caddy_Repos.Caddy_Repository :=
        Caddy_Repos.Bind (DB);
      Nodes            : constant Node_Repo.Node_Repository :=
        Node_Repo.Bind (DB);
      NODE_A           : constant Podmander.Types.Node_Id_Type :=
        Nodes.Create_Or_Get ("version-owner-a");
      NODE_B           : constant Podmander.Types.Node_Id_Type :=
        Nodes.Create_Or_Get ("version-owner-b");
      COMPONENT_A      : constant Caddy_Component :=
        Repo.Ensure_Component (NODE_A);
      COMPONENT_B      : constant Caddy_Component :=
        Repo.Ensure_Component (NODE_B);
      pragma Unreferenced (COMPONENT_A, COMPONENT_B);
      A_VERSION        : constant Version_Number :=
        Repo.Append_Version
          (Node_Id => NODE_A, Content => CONTENT_V1, Hash => HASH_V1);
      B_FIRST_VERSION  : constant Version_Number :=
        Repo.Append_Version
          (Node_Id => NODE_B, Content => CONTENT_V1, Hash => HASH_V1);
      B_SECOND_VERSION : constant Version_Number :=
        Repo.Append_Version
          (Node_Id => NODE_B, Content => CONTENT_V2, Hash => HASH_V2);

      procedure Assert_Constraint_Violation
        (Operation : not null access procedure; Context : String) is
      begin
         Operation.all;
         Assert (False, Context & " succeeded; expected Constraint_Violation");
      exception
         when Error : Database.Database_Error =>
            Assert
              (Database.Parse_Error (Error).Kind
               = Database.Constraint_Violation,
               Context
               & ": expected Constraint_Violation, got "
               & Ada.Exceptions.Exception_Message (Error));
      end Assert_Constraint_Violation;

      procedure Set_Foreign_Desired is
      begin
         Repo.Set_Desired_Version
           (Node_Id => NODE_A, Version => FOREIGN_VERSION);
      end Set_Foreign_Desired;

      procedure Set_Foreign_Active is
      begin
         Repo.Set_Known_Active_Version
           (Node_Id => NODE_A, Version => FOREIGN_VERSION);
      end Set_Foreign_Active;

      procedure Prepare_Foreign_Attempt is
         ID : constant Attempt_Id :=
           Repo.Prepare_Attempt
             (Node_Id => NODE_A, Version => FOREIGN_VERSION.Value);
         pragma Unreferenced (ID);
      begin
         null;
      end Prepare_Foreign_Attempt;

      procedure Assert_Local_References (Context : String) is
         Snapshot : constant Caddy_Component :=
           Load_Existing_Component (Repo, NODE_A);
      begin
         Assert
           (Snapshot.Node_Id = NODE_A
            and then Snapshot.Desired_Version = LOCAL_VERSION
            and then Snapshot.Known_Active_Version = LOCAL_VERSION,
            Context
            & ": expected Component A's desired and known-active references to be Version 1");
      end Assert_Local_References;
   begin
      Assert
        (NODE_A /= NODE_B
         and then A_VERSION = 1
         and then B_FIRST_VERSION = 1
         and then B_SECOND_VERSION = 2,
         "Expected Version 1 on both Components and Version 2 only on Component B");
      Repo.Set_Desired_Version (Node_Id => NODE_A, Version => LOCAL_VERSION);
      Repo.Set_Known_Active_Version
        (Node_Id => NODE_A, Version => LOCAL_VERSION);
      Assert_Local_References ("Before trying foreign Versions");

      Assert_Constraint_Violation
        (Set_Foreign_Desired'Access, "Setting desired to B's Version 2");
      Assert_Local_References ("After rejected desired update");

      Assert_Constraint_Violation
        (Set_Foreign_Active'Access, "Setting known-active to B's Version 2");
      Assert_Local_References ("After rejected known-active update");

      Assert_Constraint_Violation
        (Prepare_Foreign_Attempt'Access,
         "Preparing an Attempt for B's Version 2 on A");
      Assert_Local_References ("After rejected Attempt preparation");

      declare
         ID      : constant Attempt_Id :=
           Repo.Prepare_Attempt
             (Node_Id => NODE_A, Version => LOCAL_VERSION.Value);
         ATTEMPT : constant Caddy_Apply_Attempt :=
           Load_Existing_Attempt (Repo, ID);
      begin
         Assert
           (ATTEMPT.Id = ID
            and then ATTEMPT.Node_Id = NODE_A
            and then ATTEMPT.Version = LOCAL_VERSION.Value
            and then ATTEMPT.State = Prepared,
            "Expected a Prepared Attempt for Component A's own Version 1");
      end;
   end Run_Test;

   type Diagnostic_Bytes_Test is new AUnit.Simple_Test_Cases.Test_Case
   with null record;

   overriding
   function Name (Test : Diagnostic_Bytes_Test) return AUnit.Message_String;
   overriding
   procedure Run_Test (Test : in out Diagnostic_Bytes_Test);

   overriding
   function Name (Test : Diagnostic_Bytes_Test) return AUnit.Message_String is
      pragma Unreferenced (Test);
   begin
      return
        AUnit.Format ("Caddy repository: NULL and empty diagnostics differ");
   end Name;

   overriding
   procedure Run_Test (Test : in out Diagnostic_Bytes_Test) is
      pragma Unreferenced (Test);
      DB               : aliased Database.DB_Handle :=
        Database.Open (":memory:");
      Repo             : constant Caddy_Repos.Caddy_Repository :=
        Caddy_Repos.Bind (DB);
      Nodes            : constant Node_Repo.Node_Repository :=
        Node_Repo.Bind (DB);
      Node_Id          : constant Podmander.Types.Node_Id_Type :=
        Nodes.Create_Or_Get ("diagnostic-host");
      Caddy            : constant Caddy_Component :=
        Repo.Ensure_Component (Node_Id);
      pragma Unreferenced (Caddy);
      Version          : constant Version_Number :=
        Repo.Append_Version
          (Node_Id => Node_Id,
           Content => "http:// {" & ASCII.LF & "}" & ASCII.LF,
           Hash    =>
             "907a78280e5ffc681334932551ce0ebdc54da6021ad102f00bb7b7b8acfaf81c");
      Id               : constant Attempt_Id :=
        Repo.Prepare_Attempt (Node_Id => Node_Id, Version => Version);
      Empty_Diagnostic : constant Diagnostic_Option :=
        (Present => True,
         Value   => Ada.Strings.Unbounded.Null_Unbounded_String);
   begin
      Assert
        (not Load_Existing_Attempt (Repo, Id).Diagnostic.Present,
         "A new Attempt has no diagnostic");
      Repo.Record_Outcome
        (Id         => Id,
         Outcome    => Failed,
         Stage      => (Present => True, Value => Delivery),
         Diagnostic => Empty_Diagnostic);
      Assert
        (Load_Existing_Attempt (Repo, Id).Diagnostic = Empty_Diagnostic,
         "A recorded empty diagnostic is present");
   end Run_Test;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      Result          : constant AUnit.Test_Suites.Access_Test_Suite :=
        new AUnit.Test_Suites.Test_Suite;
      Test            : constant Component_Defaults_Test_Access :=
        new Component_Defaults_Test;
      Desired_Test    : constant Desired_Version_Test_Access :=
        new Desired_Version_Test;
      Resolution_Test : constant Attempt_Resolution_Test_Access :=
        new Attempt_Resolution_Test;
      Slot_Test       : constant Attempt_Slot_Test_Access :=
        new Attempt_Slot_Test;
      Ownership_Test  : constant Version_Ownership_Test_Access :=
        new Version_Ownership_Test;
   begin
      AUnit.Test_Suites.Add_Test (Result, Test);
      AUnit.Test_Suites.Add_Test (Result, Desired_Test);
      AUnit.Test_Suites.Add_Test (Result, Resolution_Test);
      AUnit.Test_Suites.Add_Test (Result, Slot_Test);
      AUnit.Test_Suites.Add_Test (Result, Ownership_Test);
      AUnit.Test_Suites.Add_Test (Result, new Diagnostic_Bytes_Test);
      return Result;
   end Suite;

end Podmander.Controller.Caddy.Repository_Tests;
