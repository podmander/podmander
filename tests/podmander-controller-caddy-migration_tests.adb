--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Directories;
with Ada.Exceptions;
with Ada.Strings.Unbounded;
with Ada_Sqlite3;
with AUnit.Assertions;
with AUnit.Test_Caller;
with AUnit.Test_Fixtures;
with GNAT.OS_Lib;
with Podmander.Controller.Repository.Caddy;
with Podmander.Controller.Repository.Node;
with Podmander.Database.Migrations;
with Podmander.Types;

package body Podmander.Controller.Caddy.Migration_Tests is

   use AUnit.Assertions;
   use type Podmander.Database.Error_Kind;
   use type Podmander.Types.Node_Id_Type;

   package Caddy_Repos renames Podmander.Controller.Repository.Caddy;
   package Node_Repo renames Podmander.Controller.Repository.Node;

   LEGACY_NODE : constant Podmander.Types.Node_Id_Type := 41;
   NAMED_PORTS : constant String :=
     "[ { ""name"":""http"", ""host"":8080, ""container"":80 } ]";

   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   package Caller is new AUnit.Test_Caller (Fixture);

   function Unique_Temp_Path return String is
      use GNAT.OS_Lib;
      FD   : File_Descriptor;
      Name : String_Access;
   begin
      Create_Temp_File (FD, Name);
      Assert (FD /= Invalid_FD, "Could not reserve a SQLite fixture path");
      Close (FD);
      declare
         Path : constant String := Name.all;
      begin
         Free (Name);
         return Path;
      end;
   end Unique_Temp_Path;

   procedure Cleanup (Path : String) is
      procedure Remove_File (Name : String) is
      begin
         Ada.Directories.Delete_File (Name);
      exception
         when Ada.Directories.Name_Error =>
            null;
      end Remove_File;
   begin
      Remove_File (Path & "-wal");
      Remove_File (Path & "-shm");
      Remove_File (Path & "-journal");
      Remove_File (Path);
   end Cleanup;

   procedure Seed_Schema_16 (Path : String) is
      use Ada.Strings.Unbounded;
      use Podmander.Database.Migrations;
      Legacy_DB : Ada_Sqlite3.Database := Ada_Sqlite3.Open (Path);
   begin
      for Version in 1 .. 16 loop
         Assert
           (Migration_History (Version).Version = Version,
            "The schema-16 fixture requires all historical migrations");
         Ada_Sqlite3.Execute
           (Legacy_DB, To_String (Migration_History (Version).SQL));
      end loop;

      Ada_Sqlite3.Execute (Legacy_DB, "PRAGMA foreign_keys=ON;");
      Ada_Sqlite3.Execute
        (Legacy_DB,
         "BEGIN;"
         & "UPDATE schema_version SET version = 16;"
         & "INSERT INTO nodes (id, machine_name) VALUES (41, 'legacy-node');"
         & "INSERT INTO services (id, name) VALUES (42, 'legacy-web');"
         & "INSERT INTO service_versions"
         & " (id, service_id, version, image, env, ports, volumes, created_at,"
         & " named_ports, ingress_host, ingress_port_name)"
         & " VALUES (43, 42, 3, 'localhost/legacy-web:3', '[]', '[]', '[]',"
         & " '2026-01-01T00:00:00Z', '"
         & NAMED_PORTS
         & "', 'legacy.example.test', 'http');"
         & "INSERT INTO service_catalog"
         & " (id, service_id, node_id, current_version, target_version, state, updated_at)"
         & " VALUES (44, 42, 41, 3, 3, 3, '2026-01-01T00:00:00Z');"
         & "COMMIT;");
   end Seed_Schema_16;

   procedure Assert_Upgraded_Schema (DB : in out Database.DB_Handle) is
      use Podmander.Database;
      Schema : Query_Handle :=
        Prepare (DB, "SELECT version FROM schema_version;");
   begin
      Assert (Step (Schema), "The upgraded file has no schema version");
      Assert
        (Column_Int (Schema, 0) = 17,
         "Expected schema version 17 after opening a schema-16 file");
   end Assert_Upgraded_Schema;

   procedure Assert_Legacy_Catalog_Preserved (DB : in out Database.DB_Handle)
   is
      use Podmander.Database;
      Catalog : Query_Handle :=
        Prepare
          (DB,
           "SELECT s.name, v.image, v.ingress_host, v.ingress_port_name, v.named_ports,"
           & " c.node_id, c.current_version, c.target_version, c.state"
           & " FROM service_catalog c JOIN services s ON s.id = c.service_id"
           & " JOIN service_versions v ON v.service_id = c.service_id AND v.version = c.target_version"
           & " WHERE c.id = 44 AND s.id = 42 AND v.id = 43;");
   begin
      Assert
        (Step (Catalog),
         "The legacy Service, Version, or Catalog row was lost");
      Assert
        (Column_Text (Catalog, 0) = "legacy-web"
         and then Column_Text (Catalog, 1) = "localhost/legacy-web:3"
         and then Column_Text (Catalog, 2) = "legacy.example.test"
         and then Column_Text (Catalog, 3) = "http"
         and then Column_Text (Catalog, 4) = NAMED_PORTS,
         "The legacy Service name, Version image, or ingress data changed");
      Assert
        (Column_Int (Catalog, 5) = Integer (LEGACY_NODE)
         and then Column_Int (Catalog, 6) = 3
         and then Column_Int (Catalog, 7) = 3
         and then Column_Int (Catalog, 8) = 3,
         "The legacy Catalog placement, versions, or deployed state changed");
   end Assert_Legacy_Catalog_Preserved;

   procedure Assert_Component_Missing
     (Repo : Caddy_Repos.Caddy_Repository; Phase : String) is
   begin
      declare
         Component : constant Caddy_Component :=
           Repo.Load_Component (LEGACY_NODE);
         pragma Unreferenced (Component);
      begin
         Assert
           (False,
            Phase & ": expected no Caddy Component for the legacy Node");
      end;
   exception
      when E : Database.Database_Error =>
         Assert
           (Database.Parse_Error (E).Kind = Database.Not_Found,
            Phase
            & ": expected Not_Found, got "
            & Ada.Exceptions.Exception_Message (E));
   end Assert_Component_Missing;

   procedure Test_Upgrade_Populated_Schema_16 (T : in out Fixture) is
      pragma Unreferenced (T);
      Path : constant String := Unique_Temp_Path;
   begin
      begin
         Seed_Schema_16 (Path);
         declare
            DB    : aliased Database.DB_Handle := Database.Open (Path);
            Repo  : constant Caddy_Repos.Caddy_Repository :=
              Caddy_Repos.Bind (DB);
            Nodes : constant Node_Repo.Node_Repository := Node_Repo.Bind (DB);
         begin
            Assert_Upgraded_Schema (DB);
            Assert
              (Nodes.Load_By_Name ("legacy-node") = LEGACY_NODE,
               "The upgrade changed the legacy Node identity");
            Assert_Legacy_Catalog_Preserved (DB);
            Assert_Component_Missing (Repo, "After upgrade");

            Database.Execute (DB, "BEGIN;");
            declare
               Created : constant Caddy_Component :=
                 Repo.Ensure_Component (LEGACY_NODE);
               Loaded  : constant Caddy_Component :=
                 Repo.Load_Component (LEGACY_NODE);
            begin
               Assert
                 (Created = Loaded
                  and then Loaded.Node_Id = LEGACY_NODE
                  and then Loaded.Availability = Unavailable
                  and then Loaded.Safety = Ready
                  and then not Loaded.Desired_Version.Present
                  and then not Loaded.Known_Active_Version.Present,
                  "The upgraded repository could not initialise and load a default Caddy Component");
            end;
            Database.Execute (DB, "ROLLBACK;");
            Assert_Component_Missing (Repo, "After caller rollback");
         end;
      exception
         when others =>
            Cleanup (Path);
            raise;
      end;
      Cleanup (Path);
   end Test_Upgrade_Populated_Schema_16;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      Result : constant AUnit.Test_Suites.Access_Test_Suite :=
        new AUnit.Test_Suites.Test_Suite;
   begin
      AUnit.Test_Suites.Add_Test
        (Result,
         Caller.Create
           ("Caddy migration: upgrade a populated schema-16 database",
            Test_Upgrade_Populated_Schema_16'Access));
      return Result;
   end Suite;

end Podmander.Controller.Caddy.Migration_Tests;
