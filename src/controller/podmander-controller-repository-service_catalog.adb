--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Calendar;
with Ada.Containers.Indefinite_Ordered_Sets;
with Ada.Exceptions;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Podmander.Config.Ingress;
with Podmander.Controller.Service.Json_Utils;
with Podmander.Database.Time_Utils;

package body Podmander.Controller.Repository.Service_Catalog is

   use Ada.Strings.Unbounded;
   use Podmander.Database;
   use Podmander.Database.Time_Utils;
   use Podmander.Types;

   function Bind
     (Connection : aliased in out Database.DB_Handle)
      return Service_Catalog_Repository is
   begin
      return Bound : Service_Catalog_Repository (Connection'Access);
   end Bind;

   ---------------
   -- Row to entry
   ---------------

   function Row_To_Entry
     (QH : in out Query_Handle)
      return Podmander.Controller.Service_Catalog_Entry is
   begin
      return
        (Id              => Column_Int (QH, 0),
         Service_Id      =>
           Podmander.Controller.Service_Id_Type (Column_Int (QH, 1)),
         Assigned_Node   =>
           (if Column_Is_Null (QH, 2)
            then (Present => False)
            else
              (Present => True, Node_Id => Node_Id_Type (Column_Int (QH, 2)))),
         Current_Version =>
           (if Column_Is_Null (QH, 3)
            then (Present => False)
            else
              (Present => True,
               Version =>
                 Podmander.Controller.Service_Version_Type
                   (Column_Int (QH, 3)))),
         Target_Version  =>
           Podmander.Controller.Service_Version_Type (Column_Int (QH, 4)),
         State           => Catalog_Entry_State'Val (Column_Int (QH, 5)),
         Updated_At      => ISO8601_To_Time (Column_Text (QH, 6)));
   exception
      when Constraint_Error =>
         raise Database_Error
           with
             Format_Error
               ((Kind    => Unknown,
                 Message =>
                   To_Unbounded_String
                     ("Invalid target_version in service_catalog"),
                 Code    => 0));
   end Row_To_Entry;

   -----------------
   -- Create_Entry
   -----------------

   function Create_Entry
     (Self           : Service_Catalog_Repository;
      Service_Id     : Podmander.Controller.Service_Id_Type;
      Node_Id        : Podmander.Controller.Node_Option := (Present => False);
      Target_Version : Podmander.Controller.Service_Version_Type)
      return Podmander.Controller.Service_Catalog_Entry
   is
      Now_Str : constant String := Time_To_ISO8601 (Ada.Calendar.Clock);
      QH      : Query_Handle :=
        Prepare
          (Self,
           "INSERT INTO service_catalog "
           & "(service_id, node_id, target_version, updated_at) "
           & "VALUES (?, ?, ?, ?)");
      SEL     : Query_Handle :=
        Prepare
          (Self,
           "SELECT id, service_id, node_id, current_version, "
           & "target_version, state, updated_at "
           & "FROM service_catalog WHERE id = last_insert_rowid()");
   begin
      Bind_Int (QH, 1, Integer (Service_Id));
      if Node_Id.Present then
         Bind_Int (QH, 2, Integer (Node_Id.Node_Id));
      else
         Bind_Null (QH, 2);
      end if;
      Bind_Int (QH, 3, Integer (Target_Version));
      Bind_Text (QH, 4, Now_Str);
      while Step (QH) loop
         null;
      end loop;

      if Step (SEL) then
         return Row_To_Entry (SEL);
      else
         raise Database_Error
           with
             Format_Error
               ((Kind    => Unknown,
                 Message =>
                   To_Unbounded_String
                     ("Failed to retrieve service_catalog entry after insert"),
                 Code    => 0));
      end if;
   end Create_Entry;

   ---------------
   -- Get_By_Id
   ---------------

   function Get_By_Id
     (Self : Service_Catalog_Repository;
      Id   : Podmander.Controller.Service_Catalog_Row_Id)
      return Podmander.Controller.Service_Catalog_Entry
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "SELECT id, service_id, node_id, current_version, "
           & "target_version, state, updated_at "
           & "FROM service_catalog WHERE id = ?");
   begin
      Bind_Int (QH, 1, Id);
      if Step (QH) then
         return Row_To_Entry (QH);
      else
         raise Database_Error
           with
             Format_Error
               ((Kind    => Not_Found,
                 Message =>
                   To_Unbounded_String
                     ("Service catalog entry not found: "
                      & Ada.Strings.Fixed.Trim (Id'Image, Ada.Strings.Left)),
                 Code    => 0));
      end if;
   end Get_By_Id;

   -----------------------
   -- Get_By_Service_Id
   -----------------------

   function Get_By_Service_Id
     (Self       : Service_Catalog_Repository;
      Service_Id : Podmander.Controller.Service_Id_Type)
      return Podmander.Controller.Service_Catalog_Entry
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "SELECT id, service_id, node_id, current_version, "
           & "target_version, state, updated_at "
           & "FROM service_catalog WHERE service_id = ? LIMIT 1");
   begin
      Bind_Int (QH, 1, Integer (Service_Id));
      if Step (QH) then
         return Row_To_Entry (QH);
      else
         raise Database_Error
           with
             Format_Error
               ((Kind    => Not_Found,
                 Message =>
                   To_Unbounded_String
                     ("Service catalog entry not found for service_id: "
                      & Ada.Strings.Fixed.Trim
                          (Service_Id'Image, Ada.Strings.Left)),
                 Code    => 0));
      end if;
   end Get_By_Service_Id;

   --------------------
   -- Get_Unscheduled
   --------------------

   function Get_Unscheduled
     (Self : Service_Catalog_Repository)
      return Podmander.Controller.Catalog_Entry_Vectors.Vector
   is
      QH     : Query_Handle :=
        Prepare
          (Self,
           "SELECT id, service_id, node_id, current_version, "
           & "target_version, state, updated_at "
           & "FROM service_catalog WHERE node_id IS NULL");
      Result : Podmander.Controller.Catalog_Entry_Vectors.Vector;
   begin
      while Step (QH) loop
         Result.Append (Row_To_Entry (QH));
      end loop;
      return Result;
   end Get_Unscheduled;

   ---------------
   -- Get_Pending
   ---------------

   function Get_Pending
     (Self : Service_Catalog_Repository)
      return Podmander.Controller.Catalog_Entry_Vectors.Vector
   is
      QH     : Query_Handle :=
        Prepare
          (Self,
           "SELECT id, service_id, node_id, current_version, "
           & "target_version, state, updated_at "
           & "FROM service_catalog "
           & "WHERE state = 0");
      Result : Podmander.Controller.Catalog_Entry_Vectors.Vector;
   begin
      while Step (QH) loop
         Result.Append (Row_To_Entry (QH));
      end loop;
      return Result;
   end Get_Pending;

   function Resolve_Ingress_Route
     (Host : String; Port_Name : String; Named_Ports_JSON : String)
      return Ingress_Route
   is
      use Podmander.Controller.Service.Json_Utils;

      Normalized  : String (Host'Range);
      Ports       : Named_Port_Array (1 .. MAX_NAMED_PORTS_ENTRIES);
      Ports_Count : Natural;
      Port_Index  : Natural := 0;
   begin
      if not Config.Ingress.Normalize_Host (Host, Normalized)
        or else Host /= Normalized
      then
         raise Invalid_Ingress_Route with "invalid or non-normalized hostname";
      end if;
      if Port_Name = "" then
         raise Invalid_Ingress_Route with "missing Ingress port name";
      end if;

      Parse_Named_Port_Array (Named_Ports_JSON, Ports, Ports_Count);
      for I in 1 .. Ports_Count loop
         if Ports (I).Name = Port_Name then
            if Port_Index /= 0 then
               raise Invalid_Ingress_Route with "ambiguous Ingress Named Port";
            end if;
            Port_Index := I;
         end if;
      end loop;
      if Port_Index = 0 then
         raise Invalid_Ingress_Route with "Ingress Named Port not found";
      end if;

      return
        (Host => To_Unbounded_String (Host), Port => Ports (Port_Index).Host);
   exception
      when E : Podmander.Controller.Service.Json_Utils.Parse_Error =>
         raise Invalid_Ingress_Route with Ada.Exceptions.Exception_Message (E);
   end Resolve_Ingress_Route;

   function Current_Ingress_Routes
     (Self : Service_Catalog_Repository; Node_Id : Node_Id_Type)
      return Ingress_Route_Vectors.Vector
   is
      package Host_Sets is new
        Ada.Containers.Indefinite_Ordered_Sets (Element_Type => String);

      QH     : Query_Handle :=
        Prepare
          (Self,
           "SELECT v.ingress_host, v.ingress_port_name, v.named_ports "
           & "FROM service_catalog AS c "
           & "JOIN service_versions AS v ON v.service_id = c.service_id "
           & "AND v.version = c.current_version "
           & "WHERE c.node_id = ? AND (v.ingress_host <> '' OR v.ingress_port_name <> '')");
      Hosts  : Host_Sets.Set;
      Result : Ingress_Route_Vectors.Vector;
   begin
      Bind_Int (QH => QH, Index => 1, Value => Integer (Node_Id));
      while Step (QH) loop
         declare
            Host  : constant String := Column_Bytes (QH, 0);
            Route : constant Ingress_Route :=
              Resolve_Ingress_Route
                (Host             => Host,
                 Port_Name        => Column_Bytes (QH, 1),
                 Named_Ports_JSON => Column_Bytes (QH, 2));
         begin
            if Hosts.Contains (Host) then
               raise Invalid_Ingress_Route with "duplicate Ingress hostname";
            end if;
            Hosts.Insert (Host);
            Result.Append (Route);
         end;
      end loop;
      return Result;
   end Current_Ingress_Routes;

   ----------------------
   -- Update_On_Success
   ----------------------

   function Update_On_Success
     (Self            : Service_Catalog_Repository;
      Id              : Podmander.Controller.Service_Catalog_Row_Id;
      Current_Version : Podmander.Controller.Service_Version_Type)
      return Boolean
   is
      Now_Str : constant String := Time_To_ISO8601 (Ada.Calendar.Clock);
      QH      : Query_Handle :=
        Prepare
          (Self,
           "UPDATE service_catalog "
           & "SET current_version = ?, state = 3, updated_at = ? "
           & "WHERE id = ?");
   begin
      Bind_Int (QH, 1, Integer (Current_Version));
      Bind_Text (QH, 2, Now_Str);
      Bind_Int (QH, 3, Id);
      while Step (QH) loop
         null;
      end loop;
      return Changes (Self) > 0;
   end Update_On_Success;

   ----------------------
   -- Update_On_Failure
   ----------------------

   function Update_On_Failure
     (Self : Service_Catalog_Repository;
      Id   : Podmander.Controller.Service_Catalog_Row_Id) return Boolean
   is
      Now_Str : constant String := Time_To_ISO8601 (Ada.Calendar.Clock);
      QH      : Query_Handle :=
        Prepare
          (Self,
           "UPDATE service_catalog "
           & "SET state = 2, updated_at = ? "
           & "WHERE id = ?");
   begin
      Bind_Text (QH, 1, Now_Str);
      Bind_Int (QH, 2, Id);
      while Step (QH) loop
         null;
      end loop;
      return Changes (Self) > 0;
   end Update_On_Failure;

   -----------------
   -- Assign_Node
   -----------------

   function Assign_Node
     (Self    : Service_Catalog_Repository;
      Id      : Podmander.Controller.Service_Catalog_Row_Id;
      Node_Id : Node_Id_Type) return Boolean
   is
      Now_Str : constant String := Time_To_ISO8601 (Ada.Calendar.Clock);
      QH      : Query_Handle :=
        Prepare
          (Self,
           "UPDATE service_catalog "
           & "SET node_id = ?, updated_at = ? "
           & "WHERE id = ?");
   begin
      Bind_Int (QH, 1, Integer (Node_Id));
      Bind_Text (QH, 2, Now_Str);
      Bind_Int (QH, 3, Id);
      while Step (QH) loop
         null;
      end loop;
      return Changes (Self) > 0;
   end Assign_Node;

   ----------------
   -- Set_State --
   ----------------

   function Set_State
     (Self  : Service_Catalog_Repository;
      Id    : Podmander.Controller.Service_Catalog_Row_Id;
      State : Catalog_Entry_State) return Boolean
   is
      Now_Str : constant String := Time_To_ISO8601 (Ada.Calendar.Clock);
      QH      : Query_Handle :=
        Prepare
          (Self,
           "UPDATE service_catalog "
           & "SET state = ?, updated_at = ? "
           & "WHERE id = ?");
   begin
      Bind_Int (QH, 1, Catalog_Entry_State'Pos (State));
      Bind_Text (QH, 2, Now_Str);
      Bind_Int (QH, 3, Id);
      while Step (QH) loop
         null;
      end loop;
      return Changes (Self) > 0;
   end Set_State;

   --------------------------------
   -- Reset_In_Progress_For_Node --
   --------------------------------

   procedure Reset_In_Progress_For_Node
     (Self : Service_Catalog_Repository; Node_Id : Node_Id_Type)
   is
      Now_Str : constant String := Time_To_ISO8601 (Ada.Calendar.Clock);
      QH      : Query_Handle :=
        Prepare
          (Self,
           "UPDATE service_catalog "
           & "SET state = 0, updated_at = ? "
           & "WHERE node_id = ? AND state = 1");
   begin
      Bind_Text (QH, 1, Now_Str);
      Bind_Int (QH, 2, Integer (Node_Id));
      while Step (QH) loop
         null;
      end loop;
   end Reset_In_Progress_For_Node;

   -------------------------
   -- Reset_In_Progress --
   -------------------------

   procedure Reset_In_Progress (Self : Service_Catalog_Repository) is
      Now_Str : constant String := Time_To_ISO8601 (Ada.Calendar.Clock);
      QH      : Query_Handle :=
        Prepare
          (Self,
           "UPDATE service_catalog "
           & "SET state = 0, updated_at = ? "
           & "WHERE state = 1");
   begin
      Bind_Text (QH, 1, Now_Str);
      while Step (QH) loop
         null;
      end loop;
   end Reset_In_Progress;

   ---------------
   -- Set_Target
   ---------------

   function Set_Target
     (Self           : Service_Catalog_Repository;
      Id             : Podmander.Controller.Service_Catalog_Row_Id;
      Target_Version : Podmander.Controller.Service_Version_Type)
      return Boolean
   is
      Now_Str : constant String := Time_To_ISO8601 (Ada.Calendar.Clock);
      QH      : Query_Handle :=
        Prepare
          (Self,
           "UPDATE service_catalog "
           & "SET target_version = ?, state = 0, updated_at = ? "
           & "WHERE id = ?");
   begin
      Bind_Int (QH, 1, Integer (Target_Version));
      Bind_Text (QH, 2, Now_Str);
      Bind_Int (QH, 3, Id);
      while Step (QH) loop
         null;
      end loop;
      return Changes (Self) > 0;
   end Set_Target;

end Podmander.Controller.Repository.Service_Catalog;
