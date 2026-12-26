--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with AUnit.Assertions;
with AUnit.Test_Cases;
with Ada.Calendar;
with Ada.Calendar.Formatting;
with Ada.Strings.Unbounded;
with Podmander.Controller.Repository.Service;
with Podmander.Controller.Service.Json_Utils;
with Podmander.Database;

package body Podmander.Controller.Service.Repository_Tests is

   use Ada.Strings.Unbounded;
   use AUnit.Assertions;

   package DB renames Podmander.Database;
   package Repo renames Podmander.Controller.Repository.Service;
   package Json renames Podmander.Controller.Service.Json_Utils;

   use type DB.Error_Kind;
   --  Forgejo #205 persistence regressions are registered below.

   type Repository_Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name (T : Repository_Test) return AUnit.Message_String
   is (AUnit.Format ("Podmander.Controller.Service.Repository"));

   overriding
   procedure Register_Tests (T : in out Repository_Test);

   My_Service : constant String := "web-app";
   My_Image   : constant String := "nginx:1.25";
   My_Desc    : constant String := "Web server";
   My_Wanted  : constant String := "multi-user.target";

   -- Helper: build a Service_Version with the given version number and service_id
   function Make_Version
     (V          : Podmander.Controller.Service_Version_Type;
      Service_Id : Podmander.Controller.Service_Id_Type)
      return Podmander.Controller.Service_Version
   is
      Result : Podmander.Controller.Service_Version;
   begin
      Result.Id := 0;
      Result.Service_Id := Service_Id;
      Result.Version := V;
      Result.Image := To_Unbounded_String (My_Image);
      Result.Description := To_Unbounded_String (My_Desc);
      Result.Wanted_By := To_Unbounded_String (My_Wanted);
      Result.Created_At := Ada.Calendar.Clock;
      -- Add one env var
      Result.Env (1) :=
        (Key   => To_Unbounded_String ("FOO"),
         Value => To_Unbounded_String ("bar"));
      Result.Env_Count := 1;
      -- Add one port mapping
      Result.Ports (1) := (Host => 8080, Container => 80);
      Result.Ports_Count := 1;
      -- Add one volume mapping
      Result.Volumes (1) :=
        (Host      => To_Unbounded_String ("/host/data"),
         Container => To_Unbounded_String ("/container/data"));
      Result.Volumes_Count := 1;
      return Result;
   end Make_Version;

   -- Format time as ISO 8601 for string comparison
   function Format_Time (T : Ada.Calendar.Time) return String is
      Raw : constant String := Ada.Calendar.Formatting.Image (T);
   begin
      return Raw (1 .. 10) & "T" & Raw (12 .. 19) & "Z";
   end Format_Time;

   procedure Test_Create_Version (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Services : constant Repo.Service_Repository := Repo.Bind (D);
      Svc      : constant Podmander.Controller.Service.Service :=
        Services.Create (My_Service);
      SV       : constant Podmander.Controller.Service_Version :=
        Make_Version (1, Svc.Id);
      Loaded   : Podmander.Controller.Service_Version;
   begin
      Services.Create_Version (SV);
      Loaded :=
        Services.Get_Version
          (Svc.Id, Podmander.Controller.Service_Version_Type (1));
      Assert (Loaded.Id > 0, "Id should be positive after insert");
      Assert (Loaded.Service_Id = Svc.Id, "Service_Id should match");
      Assert (To_String (Loaded.Image) = My_Image, "Image should match");
      Assert
        (Loaded.Version = Podmander.Controller.Service_Version_Type (1),
         "Version should be 1");
      Assert
        (To_String (Loaded.Description) = My_Desc, "Description should match");
      Assert
        (To_String (Loaded.Wanted_By) = My_Wanted, "Wanted_By should match");
      Assert (Loaded.Env_Count = 1, "Should have 1 env var");
      Assert (To_String (Loaded.Env (1).Key) = "FOO", "Env key should match");
      Assert
        (To_String (Loaded.Env (1).Value) = "bar", "Env value should match");
      Assert (Loaded.Ports_Count = 1, "Should have 1 port mapping");
      Assert (Loaded.Ports (1).Host = 8080, "Port host should match");
      Assert (Loaded.Ports (1).Container = 80, "Port container should match");
      Assert (Loaded.Volumes_Count = 1, "Should have 1 volume mapping");
      Assert
        (To_String (Loaded.Volumes (1).Host) = "/host/data",
         "Volume host should match");
      Assert
        (To_String (Loaded.Volumes (1).Container) = "/container/data",
         "Volume container should match");
      Assert
        (Format_Time (Loaded.Created_At) = Format_Time (SV.Created_At),
         "Created_At should match");
   end Test_Create_Version;

   procedure Test_Create_Version_Duplicate_Raises
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D         : aliased DB.DB_Handle := DB.Open (":memory:");
      Services  : constant Repo.Service_Repository := Repo.Bind (D);
      Svc       : constant Podmander.Controller.Service.Service :=
        Services.Create (My_Service);
      SV        : constant Podmander.Controller.Service_Version :=
        Make_Version (1, Svc.Id);
      Got_Error : Boolean := False;
   begin
      Services.Create_Version (SV);
      begin
         Services.Create_Version (SV);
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
        (Got_Error, "Duplicate version should have raised Database_Error");
   end Test_Create_Version_Duplicate_Raises;

   procedure Test_Get_Version_Not_Found
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D         : aliased DB.DB_Handle := DB.Open (":memory:");
      Services  : constant Repo.Service_Repository := Repo.Bind (D);
      Got_Error : Boolean := False;
   begin
      begin
         declare
            Ignored : Podmander.Controller.Service_Version :=
              Services.Get_Version
                (Podmander.Controller.Service_Id_Type (999),
                 Podmander.Controller.Service_Version_Type (1));
         begin
            null;
            pragma Unreferenced (Ignored);
         end;
      exception
         when E : DB.Database_Error =>
            declare
               Err : constant DB.Error_Info := DB.Parse_Error (E);
            begin
               Assert
                 (Err.Kind = DB.Not_Found,
                  "Get_Version on unknown should raise Not_Found");
               Got_Error := True;
            end;
      end;
      Assert
        (Got_Error,
         "Get_Version on unknown should have raised Database_Error");
   end Test_Get_Version_Not_Found;

   procedure Test_Get_Latest_Version
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Services : constant Repo.Service_Repository := Repo.Bind (D);
      Svc      : constant Podmander.Controller.Service.Service :=
        Services.Create (My_Service);
      SV1      : constant Podmander.Controller.Service_Version :=
        Make_Version (1, Svc.Id);
      SV2      : Podmander.Controller.Service_Version :=
        Make_Version (2, Svc.Id);
      SV3      : Podmander.Controller.Service_Version :=
        Make_Version (3, Svc.Id);
      Latest   : Podmander.Controller.Service_Version;
   begin
      SV2.Image := To_Unbounded_String ("nginx:1.26");
      SV3.Image := To_Unbounded_String ("nginx:1.27");

      Services.Create_Version (SV1);
      Services.Create_Version (SV2);
      Services.Create_Version (SV3);

      Latest := Services.Get_Latest_Version (Svc.Id);
      Assert
        (Latest.Version = Podmander.Controller.Service_Version_Type (3),
         "Latest version should be 3");
      Assert
        (To_String (Latest.Image) = "nginx:1.27",
         "Latest image should match version 3");
   end Test_Get_Latest_Version;

   procedure Test_Get_Latest_Version_Not_Found
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D         : aliased DB.DB_Handle := DB.Open (":memory:");
      Services  : constant Repo.Service_Repository := Repo.Bind (D);
      Got_Error : Boolean := False;
   begin
      begin
         declare
            Ignored : Podmander.Controller.Service_Version :=
              Services.Get_Latest_Version
                (Podmander.Controller.Service_Id_Type (999));
         begin
            null;
            pragma Unreferenced (Ignored);
         end;
      exception
         when E : DB.Database_Error =>
            declare
               Err : constant DB.Error_Info := DB.Parse_Error (E);
            begin
               Assert
                 (Err.Kind = DB.Not_Found,
                  "Get_Latest_Version on unknown should raise Not_Found");
               Got_Error := True;
            end;
      end;
      Assert
        (Got_Error,
         "Get_Latest_Version on unknown should have raised Database_Error");
   end Test_Get_Latest_Version_Not_Found;

   procedure Test_Create_Version_With_Empty_Arrays
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Services : constant Repo.Service_Repository := Repo.Bind (D);
      Svc      : constant Podmander.Controller.Service.Service :=
        Services.Create (My_Service);
      SV       : Podmander.Controller.Service_Version :=
        Make_Version (1, Svc.Id);
      Loaded   : Podmander.Controller.Service_Version;
   begin
      SV.Env_Count := 0;
      SV.Ports_Count := 0;
      SV.Volumes_Count := 0;

      Services.Create_Version (SV);
      Loaded :=
        Services.Get_Version
          (Svc.Id, Podmander.Controller.Service_Version_Type (1));
      Assert (Loaded.Env_Count = 0, "Env_Count should be 0");
      Assert (Loaded.Ports_Count = 0, "Ports_Count should be 0");
      Assert (Loaded.Volumes_Count = 0, "Volumes_Count should be 0");
   end Test_Create_Version_With_Empty_Arrays;

   ------------------------------------
   -- Service table repository tests --
   ------------------------------------

   My_Service_Name : constant String := "my-service";

   procedure Test_Service_Create (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Services : constant Repo.Service_Repository := Repo.Bind (D);
      Created  : Podmander.Controller.Service.Service;
   begin
      Created := Services.Create (My_Service_Name);
      Assert
        (To_String (Services.Get_By_Id (Created.Id).Name) = My_Service_Name,
         "Created service should be retrievable by its id");
      Assert
        (To_String (Created.Name) = My_Service_Name,
         "Service name should match");
   end Test_Service_Create;

   procedure Test_Service_Create_Idempotent
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Services : constant Repo.Service_Repository := Repo.Bind (D);
      First    : Podmander.Controller.Service.Service;
      Second   : Podmander.Controller.Service.Service;
   begin
      First := Services.Create (My_Service_Name);
      Second := Services.Create (My_Service_Name);
      Assert (First.Id = Second.Id, "Same name should return same id");
      Assert
        (To_String (Second.Name) = My_Service_Name,
         "Service name should match on second create");
   end Test_Service_Create_Idempotent;

   procedure Test_Service_Get_By_Name
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Services : constant Repo.Service_Repository := Repo.Bind (D);
      Created  : Podmander.Controller.Service.Service;
      Found    : Podmander.Controller.Service.Service;
   begin
      Created := Services.Create (My_Service_Name);
      Found := Services.Get_By_Name (My_Service_Name);
      Assert (Found.Id = Created.Id, "Get_By_Name should return same id");
      Assert
        (To_String (Found.Name) = My_Service_Name,
         "Get_By_Name should return same name");
   end Test_Service_Get_By_Name;

   procedure Test_Service_Get_By_Name_Not_Found
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D         : aliased DB.DB_Handle := DB.Open (":memory:");
      Services  : constant Repo.Service_Repository := Repo.Bind (D);
      Got_Error : Boolean := False;
   begin
      begin
         declare
            Ignored : Podmander.Controller.Service.Service :=
              Services.Get_By_Name ("nonexistent");
         begin
            null;
            pragma Unreferenced (Ignored);
         end;
      exception
         when E : DB.Database_Error =>
            declare
               Err : constant DB.Error_Info := DB.Parse_Error (E);
            begin
               Assert
                 (Err.Kind = DB.Not_Found,
                  "Get_By_Name on unknown should raise Not_Found");
               Got_Error := True;
            end;
      end;
      Assert
        (Got_Error,
         "Get_By_Name on unknown should have raised Database_Error");
   end Test_Service_Get_By_Name_Not_Found;

   procedure Test_Service_Get_By_Id
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Services : constant Repo.Service_Repository := Repo.Bind (D);
      Created  : Podmander.Controller.Service.Service;
      Found    : Podmander.Controller.Service.Service;
   begin
      Created := Services.Create (My_Service_Name);
      Found := Services.Get_By_Id (Created.Id);
      Assert (Found.Id = Created.Id, "Get_By_Id should return same id");
      Assert
        (To_String (Found.Name) = My_Service_Name,
         "Get_By_Id should return same name");
   end Test_Service_Get_By_Id;

   procedure Test_Service_Get_By_Id_Not_Found
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D         : aliased DB.DB_Handle := DB.Open (":memory:");
      Services  : constant Repo.Service_Repository := Repo.Bind (D);
      Got_Error : Boolean := False;
   begin
      begin
         declare
            Ignored : Podmander.Controller.Service.Service :=
              Services.Get_By_Id (Podmander.Controller.Service_Id_Type (999));
         begin
            null;
            pragma Unreferenced (Ignored);
         end;
      exception
         when E : DB.Database_Error =>
            declare
               Err : constant DB.Error_Info := DB.Parse_Error (E);
            begin
               Assert
                 (Err.Kind = DB.Not_Found,
                  "Get_By_Id on unknown should raise Not_Found");
               Got_Error := True;
            end;
      end;
      Assert
        (Got_Error, "Get_By_Id on unknown should have raised Database_Error");
   end Test_Service_Get_By_Id_Not_Found;

   procedure Test_Named_Port_And_Ingress_Persistence_Defaults
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Services : constant Repo.Service_Repository := Repo.Bind (D);
      Svc      : constant Podmander.Controller.Service.Service :=
        Services.Create (My_Service);
      SV       : Podmander.Controller.Service_Version :=
        Make_Version (1, Svc.Id);
      Loaded   : Podmander.Controller.Service_Version;
   begin
      SV.Named_Ports_Count := 0;
      SV.Ingress :=
        (Host => Null_Unbounded_String, Port_Name => Null_Unbounded_String);
      Services.Create_Version (SV);
      Loaded := Services.Get_Version (Svc.Id, 1);
      Assert (Loaded.Named_Ports_Count = 0, "named ports default empty");
      Assert (Length (Loaded.Ingress.Host) = 0, "ingress host defaults empty");
      Assert
        (Length (Loaded.Ingress.Port_Name) = 0, "ingress port defaults empty");
   end Test_Named_Port_And_Ingress_Persistence_Defaults;

   procedure Test_Malformed_Active_Port_JSON_Fails_Closed
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      D        : aliased DB.DB_Handle := DB.Open (":memory:");
      Services : constant Repo.Service_Repository := Repo.Bind (D);
      Svc      : constant Podmander.Controller.Service.Service :=
        Services.Create ("malformed");
      SV       : constant Podmander.Controller.Service_Version :=
        Make_Version (1, Svc.Id);
      Raised   : Boolean := False;
   begin
      Services.Create_Version (SV);
      DB.Execute
        (D,
         "UPDATE service_versions SET ports = 'not-json'"
         & " WHERE service_id = "
         & Svc.Id'Image
         & " AND version = 1");
      begin
         declare
            Ignored : constant Podmander.Controller.Service_Version :=
              Services.Get_Version (Svc.Id, 1);
         begin
            pragma Unreferenced (Ignored);
         end;
      exception
         when Json.Parse_Error =>
            Raised := True;
      end;
      Assert (Raised, "malformed active port JSON must fail closed");
   end Test_Malformed_Active_Port_JSON_Fails_Closed;

   procedure Test_Scoped_Registration_Rolls_Back
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use type Podmander.Controller.Service_Id_Type;
      use type Podmander.Controller.Service_Version_Type;
      D : aliased DB.DB_Handle := DB.Open (":memory:");
   begin
      DB.Execute (D, "BEGIN");
      declare
         Services : constant Repo.Service_Repository := Repo.Bind (D);
         Svc      : constant Podmander.Controller.Service.Service :=
           Services.Create (My_Service);
      begin
         Services.Create_Version (Make_Version (1, Svc.Id));
         begin
            declare
               Observer : constant Repo.Service_Repository := Repo.Bind (D);
               Loaded   : constant Podmander.Controller.Service_Version :=
                 Services.Get_Latest_Version (Svc.Id);
               Seen     : constant Podmander.Controller.Service.Service :=
                 Observer.Get_By_Name (My_Service);
            begin
               Assert
                 (Loaded.Service_Id = Seen.Id and then Loaded.Version = 1,
                  "The scoped view must use the caller's transaction");
            end;
         exception
            when E : DB.Database_Error =>
               if DB.Parse_Error (E).Kind /= DB.Not_Found then
                  raise;
               end if;
               Assert (False, "The scoped view did not persist the version");
         end;
      end;
      DB.Execute (D, "ROLLBACK");
      begin
         declare
            Services : constant Repo.Service_Repository := Repo.Bind (D);
            Svc      : constant Podmander.Controller.Service.Service :=
              Services.Get_By_Name (My_Service);
            pragma Unreferenced (Svc);
         begin
            Assert (False, "Caller rollback must remove the service");
         end;
      exception
         when E : DB.Database_Error =>
            Assert
              (DB.Parse_Error (E).Kind = DB.Not_Found,
               "Expected Not_Found after caller rollback");
      end;
   end Test_Scoped_Registration_Rolls_Back;

   overriding
   procedure Register_Tests (T : in out Repository_Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine
        (T,
         Test_Create_Version'Access,
         "Create a service version and verify it persists with all fields");
      Register_Routine
        (T,
         Test_Create_Version_Duplicate_Raises'Access,
         "Create duplicate version raises Constraint_Violation");
      Register_Routine
        (T,
         Test_Named_Port_And_Ingress_Persistence_Defaults'Access,
         "Named-port and ingress persistence defaults are empty");
      Register_Routine
        (T,
         Test_Malformed_Active_Port_JSON_Fails_Closed'Access,
         "Malformed active port JSON fails closed");
      Register_Routine
        (T,
         Test_Get_Version_Not_Found'Access,
         "Get_Version on nonexistent version raises Not_Found");
      Register_Routine
        (T,
         Test_Get_Latest_Version'Access,
         "Get_Latest_Version returns the highest version");
      Register_Routine
        (T,
         Test_Get_Latest_Version_Not_Found'Access,
         "Get_Latest_Version on unknown service raises Not_Found");
      Register_Routine
        (T,
         Test_Create_Version_With_Empty_Arrays'Access,
         "Create version with empty env/ports/volumes arrays");
      Register_Routine
        (T,
         Test_Service_Create'Access,
         "Create a new service and verify id and name");
      Register_Routine
        (T,
         Test_Scoped_Registration_Rolls_Back'Access,
         "Scoped registration participates in the caller's transaction");
      Register_Routine
        (T,
         Test_Service_Create_Idempotent'Access,
         "Create same service twice returns same id");
      Register_Routine
        (T,
         Test_Service_Get_By_Name'Access,
         "Get service by name returns correct fields");
      Register_Routine
        (T,
         Test_Service_Get_By_Name_Not_Found'Access,
         "Get service by unknown name raises Not_Found");
      Register_Routine
        (T,
         Test_Service_Get_By_Id'Access,
         "Get service by id returns correct fields");
      Register_Routine
        (T,
         Test_Service_Get_By_Id_Not_Found'Access,
         "Get service by unknown id raises Not_Found");
   end Register_Tests;

   Result : aliased AUnit.Test_Suites.Test_Suite;
   TC     : aliased Repository_Test;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
   begin
      AUnit.Test_Suites.Add_Test (Result'Access, TC'Access);
      return Result'Access;
   end Suite;

end Podmander.Controller.Service.Repository_Tests;
