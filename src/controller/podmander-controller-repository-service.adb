--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Podmander.Controller.Service.Json_Utils;
with Podmander.Database.Time_Utils;

package body Podmander.Controller.Repository.Service is

   use Ada.Strings.Unbounded;
   use Podmander.Database;
   use Podmander.Database.Time_Utils;
   use Podmander.Controller.Service.Json_Utils;

   function Bind
     (Connection : aliased in out Database.DB_Handle) return Service_Repository
   is
   begin
      return Bound : Service_Repository (Connection'Access);
   end Bind;

   --------------
   -- Query row
   --------------

   function Row_To_Service_Version
     (QH : in out Query_Handle) return Podmander.Controller.Service_Version
   is
      Result : Podmander.Controller.Service_Version;
   begin
      Result.Id := Column_Int (QH, 0);
      Result.Service_Id :=
        Podmander.Controller.Service_Id_Type (Column_Int (QH, 1));
      Result.Version :=
        Podmander.Controller.Service_Version_Type (Column_Int (QH, 2));
      Result.Image := To_Unbounded_String (Column_Text (QH, 3));
      Parse_Env_Array (Column_Text (QH, 4), Result.Env, Result.Env_Count);
      Parse_Port_Array (Column_Text (QH, 5), Result.Ports, Result.Ports_Count);
      Parse_Named_Port_Array
        (Column_Text (QH, 6), Result.Named_Ports, Result.Named_Ports_Count);
      Result.Ingress.Host := To_Unbounded_String (Column_Text (QH, 7));
      Result.Ingress.Port_Name := To_Unbounded_String (Column_Text (QH, 8));
      Parse_Volume_Array
        (Column_Text (QH, 9), Result.Volumes, Result.Volumes_Count);
      Result.Description := To_Unbounded_String (Column_Text (QH, 10));
      Result.Wanted_By := To_Unbounded_String (Column_Text (QH, 11));
      Result.Created_At := ISO8601_To_Time (Column_Text (QH, 12));
      return Result;
   exception
      when Constraint_Error =>
         raise Database_Error
           with
             Format_Error
               ((Kind    => Unknown,
                 Message =>
                   To_Unbounded_String ("Invalid version number in database"),
                 Code    => 0));
   end Row_To_Service_Version;

   ------------
   -- Create --
   ------------

   function Create
     (Self : Service_Repository; Name : String)
      return Podmander.Controller.Service.Service
   is
      QH  : Query_Handle :=
        Prepare (Self, "INSERT OR IGNORE INTO services (name) VALUES (?)");
      SEL : Query_Handle :=
        Prepare (Self, "SELECT id, name FROM services WHERE name = ?");
   begin
      Bind_Text (QH, 1, Name);
      while Step (QH) loop
         null;
      end loop;

      Bind_Text (SEL, 1, Name);
      if Step (SEL) then
         return
           (Id   => Podmander.Controller.Service_Id_Type (Column_Int (SEL, 0)),
            Name => To_Unbounded_String (Column_Text (SEL, 1)));
      else
         raise Database_Error
           with
             Format_Error
               ((Kind    => Unknown,
                 Message =>
                   To_Unbounded_String
                     ("Failed to retrieve service after insert: " & Name),
                 Code    => 0));
      end if;
   end Create;

   -----------------
   -- Get_By_Name --
   -----------------

   function Get_By_Name
     (Self : Service_Repository; Name : String)
      return Podmander.Controller.Service.Service
   is
      QH : Query_Handle :=
        Prepare (Self, "SELECT id, name FROM services WHERE name = ?");
   begin
      Bind_Text (QH, 1, Name);
      if Step (QH) then
         return
           (Id   => Podmander.Controller.Service_Id_Type (Column_Int (QH, 0)),
            Name => To_Unbounded_String (Column_Text (QH, 1)));
      else
         raise Database_Error
           with
             Format_Error
               ((Kind    => Not_Found,
                 Message => To_Unbounded_String ("Service not found: " & Name),
                 Code    => 0));
      end if;
   end Get_By_Name;

   ---------------
   -- Get_By_Id --
   ---------------

   function Get_By_Id
     (Self : Service_Repository; Id : Podmander.Controller.Service_Id_Type)
      return Podmander.Controller.Service.Service
   is
      QH : Query_Handle :=
        Prepare (Self, "SELECT id, name FROM services WHERE id = ?");
   begin
      Bind_Int (QH, 1, Integer (Id));
      if Step (QH) then
         return
           (Id   => Podmander.Controller.Service_Id_Type (Column_Int (QH, 0)),
            Name => To_Unbounded_String (Column_Text (QH, 1)));
      else
         raise Database_Error
           with
             Format_Error
               ((Kind    => Not_Found,
                 Message =>
                   To_Unbounded_String
                     ("Service not found by id: "
                      & Ada.Strings.Fixed.Trim (Id'Image, Ada.Strings.Left)),
                 Code    => 0));
      end if;
   end Get_By_Id;

   --------------------
   -- Create_Version --
   --------------------

   procedure Create_Version
     (Self    : Service_Repository;
      Version : Podmander.Controller.Service_Version)
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "INSERT INTO service_versions "
           & "(service_id, version, image, env, ports, named_ports, "
           & "ingress_host, ingress_port_name, volumes, description, "
           & "wanted_by, created_at) "
           & "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
   begin
      Bind_Int (QH, 1, Integer (Version.Service_Id));
      Bind_Int (QH, 2, Integer (Version.Version));
      Bind_Text (QH, 3, To_String (Version.Image));
      Bind_Text (QH, 4, Env_Array_To_JSON (Version.Env, Version.Env_Count));
      Bind_Text
        (QH, 5, Port_Array_To_JSON (Version.Ports, Version.Ports_Count));
      Bind_Text
        (QH,
         6,
         Named_Port_Array_To_JSON
           (Version.Named_Ports, Version.Named_Ports_Count));
      Bind_Text (QH, 7, To_String (Version.Ingress.Host));
      Bind_Text (QH, 8, To_String (Version.Ingress.Port_Name));
      Bind_Text
        (QH, 9, Volume_Array_To_JSON (Version.Volumes, Version.Volumes_Count));
      Bind_Text (QH, 10, To_String (Version.Description));
      Bind_Text (QH, 11, To_String (Version.Wanted_By));
      Bind_Text (QH, 12, Time_To_ISO8601 (Version.Created_At));
      while Step (QH) loop
         null;
      end loop;
   end Create_Version;

   -----------------
   -- Get_Version --
   -----------------

   function Get_Version
     (Self       : Service_Repository;
      Service_Id : Podmander.Controller.Service_Id_Type;
      Version    : Podmander.Controller.Service_Version_Type)
      return Podmander.Controller.Service_Version
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "SELECT id, service_id, version, image, env, ports, named_ports, "
           & "ingress_host, ingress_port_name, volumes, description, "
           & "wanted_by, created_at "
           & "FROM service_versions "
           & "WHERE service_id = ? AND version = ?");
   begin
      Bind_Int (QH, 1, Integer (Service_Id));
      Bind_Int (QH, 2, Integer (Version));
      if Step (QH) then
         return Row_To_Service_Version (QH);
      else
         raise Database_Error
           with
             Format_Error
               ((Kind    => Not_Found,
                 Message =>
                   To_Unbounded_String
                     ("Service version not found: service_id "
                      & Ada.Strings.Fixed.Trim
                          (Service_Id'Image, Ada.Strings.Left)
                      & " v"
                      & Ada.Strings.Fixed.Trim
                          (Version'Image, Ada.Strings.Left)),
                 Code    => 0));
      end if;
   end Get_Version;

   ------------------------
   -- Get_Latest_Version --
   ------------------------

   function Get_Latest_Version
     (Self       : Service_Repository;
      Service_Id : Podmander.Controller.Service_Id_Type)
      return Podmander.Controller.Service_Version
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "SELECT id, service_id, version, image, env, ports, named_ports, "
           & "ingress_host, ingress_port_name, volumes, description, "
           & "wanted_by, created_at "
           & "FROM service_versions "
           & "WHERE service_id = ? "
           & "ORDER BY version DESC LIMIT 1");
   begin
      Bind_Int (QH, 1, Integer (Service_Id));
      if Step (QH) then
         return Row_To_Service_Version (QH);
      else
         raise Database_Error
           with
             Format_Error
               ((Kind    => Not_Found,
                 Message =>
                   To_Unbounded_String
                     ("No versions found for service_id: "
                      & Ada.Strings.Fixed.Trim
                          (Service_Id'Image, Ada.Strings.Left)),
                 Code    => 0));
      end if;
   end Get_Latest_Version;

end Podmander.Controller.Repository.Service;
