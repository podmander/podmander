--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Strings.Unbounded;
with Podmander.Database.Time_Utils;

package body Podmander.Controller.Repository.Caddy is

   use Ada.Strings.Unbounded;
   use Podmander.Controller.Caddy;
   use Podmander.Database;
   use Podmander.Database.Time_Utils;
   use Podmander.Types;
   use type Ada.Calendar.Time;

   function Bind
     (Connection : aliased in out Database.DB_Handle) return Caddy_Repository
   is
   begin
      return Bound : Caddy_Repository (Connection'Access);
   end Bind;

   procedure Raise_Component_Not_Found (Node_Id : Node_Id_Type) is
   begin
      raise Database_Error
        with
          Format_Error
            ((Kind    => Not_Found,
              Message =>
                To_Unbounded_String
                  ("Caddy Component not found for Node" & Node_Id'Image),
              Code    => 0));
   end Raise_Component_Not_Found;

   procedure Bind_Version
     (QH      : in out Query_Handle;
      Index   : Positive;
      Version : Configuration_Version_Option) is
   begin
      if Version.Present then
         Bind_Int (QH => QH, Index => Index, Value => Integer (Version.Value));
      else
         Bind_Null (QH, Index);
      end if;
   end Bind_Version;

   function Read_Version
     (QH : Query_Handle; Index : Natural) return Configuration_Version_Option
   is
   begin
      if Column_Is_Null (QH, Index) then
         return (Present => False);
      end if;

      return
        (Present => True, Value => Version_Number (Column_Int (QH, Index)));
   end Read_Version;

   procedure Finish_Component_Update
     (Self    : Caddy_Repository;
      QH      : in out Query_Handle;
      Node_Id : Node_Id_Type) is
   begin
      Bind_Int (QH => QH, Index => 2, Value => Integer (Node_Id));
      while Step (QH) loop
         null;
      end loop;
      if Changes (Self) = 0 then
         Raise_Component_Not_Found (Node_Id);
      end if;
   end Finish_Component_Update;

   function Ensure_Component
     (Self : Caddy_Repository; Node_Id : Node_Id_Type) return Caddy_Component
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "INSERT INTO caddy_components (node_id) VALUES (?) "
           & "ON CONFLICT (node_id) DO NOTHING");
   begin
      Bind_Int (QH => QH, Index => 1, Value => Integer (Node_Id));
      while Step (QH) loop
         null;
      end loop;

      return Self.Load_Component (Node_Id);
   end Ensure_Component;

   procedure Ensure_Ingress_Components (Self : Caddy_Repository) is
      QH : Query_Handle :=
        Prepare
          (Self,
           "INSERT INTO caddy_components (node_id) "
           & "SELECT DISTINCT c.node_id FROM service_catalog AS c "
           & "JOIN service_versions AS v ON v.service_id = c.service_id "
           & "AND v.version IN (c.current_version, c.target_version) "
           & "WHERE c.node_id IS NOT NULL AND v.ingress_host <> '' "
           & "ON CONFLICT (node_id) DO NOTHING");
   begin
      while Step (QH) loop
         null;
      end loop;
   end Ensure_Ingress_Components;

   function Component_Nodes
     (Self : Caddy_Repository) return Node_Id_Vectors.Vector
   is
      QH     : Query_Handle :=
        Prepare
          (Self, "SELECT node_id FROM caddy_components ORDER BY node_id");
      Result : Node_Id_Vectors.Vector;
   begin
      while Step (QH) loop
         Result.Append (Node_Id_Type (Column_Int (QH, 0)));
      end loop;
      return Result;
   end Component_Nodes;

   function Load_Component
     (Self : Caddy_Repository; Node_Id : Node_Id_Type) return Caddy_Component
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "SELECT availability, safety, desired_version, known_active_version "
           & "FROM caddy_components WHERE node_id = ?");
   begin
      Bind_Int (QH => QH, Index => 1, Value => Integer (Node_Id));
      if not Step (QH) then
         Raise_Component_Not_Found (Node_Id);
      end if;

      return
        (Node_Id              => Node_Id,
         Availability         =>
           Component_Availability'Val (Column_Int (QH, 0)),
         Safety               => Delivery_Safety'Val (Column_Int (QH, 1)),
         Desired_Version      => Read_Version (QH, 2),
         Known_Active_Version => Read_Version (QH, 3));
   end Load_Component;

   function Append_Version
     (Self             : Caddy_Repository;
      Node_Id          : Node_Id_Type;
      Content          : String;
      Hash             : Content_Hash;
      Previous_Version : Configuration_Version_Option := (Present => False))
      return Version_Number
   is
      QH     : Query_Handle :=
        Prepare
          (Self,
           "INSERT INTO caddy_configuration_versions (node_id, number, content, hash, source, previous_version) "
           & "VALUES (?1, (SELECT COALESCE(MAX(number), 0) + 1 "
           & "FROM caddy_configuration_versions WHERE node_id = ?1), CAST(?2 AS BLOB), ?3, ?4, ?5) "
           & "RETURNING number");
      Number : Version_Number;
   begin
      Bind_Int (QH => QH, Index => 1, Value => Integer (Node_Id));
      Bind_Text (QH => QH, Index => 2, Value => Content);
      Bind_Text (QH => QH, Index => 3, Value => Hash);
      Bind_Int
        (QH => QH, Index => 4, Value => Configuration_Source'Pos (Reconcile));
      Bind_Version (QH => QH, Index => 5, Version => Previous_Version);

      if not Step (QH) then
         raise Database_Error
           with
             Format_Error
               ((Kind    => Unknown,
                 Message =>
                   To_Unbounded_String
                     ("Caddy Version insert did not return a number"),
                 Code    => 0));
      end if;
      Number := Version_Number (Column_Int (QH, 0));
      while Step (QH) loop
         null;
      end loop;
      return Number;
   end Append_Version;

   function Load_Version
     (Self : Caddy_Repository; Node_Id : Node_Id_Type; Number : Version_Number)
      return Configuration_Version
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "SELECT content, hash, source, previous_version "
           & "FROM caddy_configuration_versions WHERE node_id = ? AND number = ?");
   begin
      Bind_Int (QH => QH, Index => 1, Value => Integer (Node_Id));
      Bind_Int (QH => QH, Index => 2, Value => Integer (Number));
      if not Step (QH) then
         raise Database_Error
           with
             Format_Error
               ((Kind    => Not_Found,
                 Message =>
                   To_Unbounded_String
                     ("Caddy Version"
                      & Number'Image
                      & " not found for Node"
                      & Node_Id'Image),
                 Code    => 0));
      end if;

      return
        (Node_Id          => Node_Id,
         Number           => Number,
         Content          => To_Unbounded_String (Column_Bytes (QH, 0)),
         Hash             => Column_Text (QH, 1),
         Source           => Configuration_Source'Val (Column_Int (QH, 2)),
         Previous_Version => Read_Version (QH, 3));
   end Load_Version;

   function Latest_Version
     (Self : Caddy_Repository; Node_Id : Node_Id_Type)
      return Configuration_Version_Option
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "SELECT number FROM caddy_configuration_versions WHERE node_id = ? "
           & "ORDER BY number DESC LIMIT 1");
   begin
      Bind_Int (QH => QH, Index => 1, Value => Integer (Node_Id));
      if Step (QH) then
         return Read_Version (QH, 0);
      end if;
      return (Present => False);
   end Latest_Version;

   procedure Set_Availability
     (Self         : Caddy_Repository;
      Node_Id      : Node_Id_Type;
      Availability : Component_Availability)
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "UPDATE caddy_components SET availability = ? WHERE node_id = ?");
   begin
      Bind_Int
        (QH    => QH,
         Index => 1,
         Value => Component_Availability'Pos (Availability));
      Finish_Component_Update (Self => Self, QH => QH, Node_Id => Node_Id);
   end Set_Availability;

   procedure Set_Safety
     (Self    : Caddy_Repository;
      Node_Id : Node_Id_Type;
      Safety  : Delivery_Safety)
   is
      QH : Query_Handle :=
        Prepare
          (Self, "UPDATE caddy_components SET safety = ? WHERE node_id = ?");
   begin
      Bind_Int (QH => QH, Index => 1, Value => Delivery_Safety'Pos (Safety));
      Finish_Component_Update (Self => Self, QH => QH, Node_Id => Node_Id);
   end Set_Safety;

   procedure Set_Desired_Version
     (Self    : Caddy_Repository;
      Node_Id : Node_Id_Type;
      Version : Configuration_Version_Option)
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "UPDATE caddy_components SET desired_version = ? WHERE node_id = ?");
   begin
      Bind_Version (QH => QH, Index => 1, Version => Version);
      Finish_Component_Update (Self => Self, QH => QH, Node_Id => Node_Id);
   end Set_Desired_Version;

   procedure Set_Known_Active_Version
     (Self    : Caddy_Repository;
      Node_Id : Node_Id_Type;
      Version : Configuration_Version_Option)
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "UPDATE caddy_components SET known_active_version = ? WHERE node_id = ?");
   begin
      Bind_Version (QH => QH, Index => 1, Version => Version);
      Finish_Component_Update (Self => Self, QH => QH, Node_Id => Node_Id);
   end Set_Known_Active_Version;

   procedure Bind_Hash
     (QH : in out Query_Handle; Index : Positive; Hash : Hash_Option) is
   begin
      if Hash.Present then
         Bind_Text (QH => QH, Index => Index, Value => Hash.Value);
      else
         Bind_Null (QH, Index);
      end if;
   end Bind_Hash;

   function Read_Hash (QH : Query_Handle; Index : Natural) return Hash_Option
   is (if Column_Is_Null (QH, Index)
       then (Present => False)
       else (Present => True, Value => Column_Text (QH, Index)));

   function Read_Time (QH : Query_Handle; Index : Natural) return Time_Option
   is
   begin
      if Column_Is_Null (QH, Index) then
         return (Present => False);
      end if;

      return
        (Present => True,
         Value   => Precise_Text_To_Time (Column_Text (QH, Index)));
   end Read_Time;

   function Read_Stage
     (QH : Query_Handle; Index : Natural) return Failure_Stage_Option
   is (if Column_Is_Null (QH, Index)
       then (Present => False)
       else
         (Present => True,
          Value   => Failure_Stage'Val (Column_Int (QH, Index))));

   function Read_Diagnostic
     (QH : Query_Handle; Index : Natural) return Diagnostic_Option
   is (if Column_Is_Null (QH, Index)
       then (Present => False)
       else
         (Present => True,
          Value   => To_Unbounded_String (Column_Bytes (QH, Index))));

   procedure Raise_Attempt_Not_Found (Id : Attempt_Id) is
   begin
      raise Database_Error
        with
          Format_Error
            ((Kind    => Not_Found,
              Message =>
                To_Unbounded_String
                  ("Caddy Apply Attempt not found:" & Id'Image),
              Code    => 0));
   end Raise_Attempt_Not_Found;

   procedure Finish_Attempt_Update
     (Self : Caddy_Repository; QH : in out Query_Handle; Id : Attempt_Id) is
   begin
      Bind_Int (QH => QH, Index => 1, Value => Integer (Id));
      while Step (QH) loop
         null;
      end loop;
      if Changes (Self) = 0 then
         Raise_Attempt_Not_Found (Id);
      end if;
   end Finish_Attempt_Update;

   function Prepare_Attempt
     (Self                   : Caddy_Repository;
      Node_Id                : Node_Id_Type;
      Version                : Version_Number;
      Expected_Previous_Hash : Hash_Option := (Present => False))
      return Attempt_Id
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "INSERT INTO caddy_apply_attempts (node_id, version, expected_previous_hash) "
           & "VALUES (?, ?, ?) RETURNING id");
      Id : Attempt_Id;
   begin
      Bind_Int (QH => QH, Index => 1, Value => Integer (Node_Id));
      Bind_Int (QH => QH, Index => 2, Value => Integer (Version));
      Bind_Hash (QH => QH, Index => 3, Hash => Expected_Previous_Hash);
      if not Step (QH) then
         raise Database_Error
           with
             Format_Error
               ((Kind    => Unknown,
                 Message =>
                   To_Unbounded_String
                     ("Caddy Apply Attempt insert did not return an ID"),
                 Code    => 0));
      end if;
      Id := Attempt_Id (Column_Int (QH, 0));
      while Step (QH) loop
         null;
      end loop;
      return Id;
   end Prepare_Attempt;

   function Load_Attempt
     (Self : Caddy_Repository; Id : Attempt_Id) return Caddy_Apply_Attempt
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "SELECT node_id, version, expected_previous_hash, state, sent_at, deadline, active_hash, failure_stage, "
           & "diagnostic "
           & "FROM caddy_apply_attempts WHERE id = ?");
   begin
      Bind_Int (QH => QH, Index => 1, Value => Integer (Id));
      if not Step (QH) then
         Raise_Attempt_Not_Found (Id);
      end if;

      return
        (Id                     => Id,
         Node_Id                => Node_Id_Type (Column_Int (QH, 0)),
         Version                => Version_Number (Column_Int (QH, 1)),
         Expected_Previous_Hash => Read_Hash (QH, 2),
         State                  => Attempt_State'Val (Column_Int (QH, 3)),
         Sent_At                => Read_Time (QH, 4),
         Deadline               => Read_Time (QH, 5),
         Active_Hash            => Read_Hash (QH, 6),
         Stage                  => Read_Stage (QH, 7),
         Diagnostic             => Read_Diagnostic (QH, 8));
   end Load_Attempt;

   procedure Record_Send
     (Self     : Caddy_Repository;
      Id       : Attempt_Id;
      Sent_At  : Ada.Calendar.Time;
      Deadline : Ada.Calendar.Time)
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "UPDATE caddy_apply_attempts SET state = ?2, sent_at = ?3, deadline = ?4 WHERE id = ?1");
   begin
      Bind_Int (QH => QH, Index => 2, Value => Attempt_State'Pos (Sent));
      Bind_Text
        (QH => QH, Index => 3, Value => Time_To_Precise_Text (Sent_At));
      Bind_Text
        (QH => QH, Index => 4, Value => Time_To_Precise_Text (Deadline));
      Finish_Attempt_Update (Self => Self, QH => QH, Id => Id);
   end Record_Send;

   procedure Record_Outcome
     (Self        : Caddy_Repository;
      Id          : Attempt_Id;
      Outcome     : Attempt_Outcome;
      Active_Hash : Hash_Option := (Present => False);
      Stage       : Failure_Stage_Option := (Present => False);
      Diagnostic  : Diagnostic_Option := (Present => False))
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "UPDATE caddy_apply_attempts SET state = ?2, active_hash = ?3, failure_stage = ?4, diagnostic = ?5 "
           & "WHERE id = ?1");
   begin
      Bind_Int (QH => QH, Index => 2, Value => Attempt_State'Pos (Outcome));
      Bind_Hash (QH => QH, Index => 3, Hash => Active_Hash);
      if Stage.Present then
         Bind_Int
           (QH => QH, Index => 4, Value => Failure_Stage'Pos (Stage.Value));
      else
         Bind_Null (QH, 4);
      end if;
      if Diagnostic.Present then
         Bind_Text
           (QH => QH, Index => 5, Value => To_String (Diagnostic.Value));
      else
         Bind_Null (QH, 5);
      end if;
      Finish_Attempt_Update (Self => Self, QH => QH, Id => Id);
   end Record_Outcome;

end Podmander.Controller.Repository.Caddy;
