--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Exceptions;
with Ada.Strings.Unbounded;
with Podmander.Controller.Repository.Caddy;
with Podmander.Controller.Repository.Service_Catalog;
with Podmander.Generators.Caddy;
with Podmander.Hashing;
with Podmander.Logging;
with Podmander.Types;

package body Podmander.Controller.Caddy.Reconciliation is

   use Ada.Strings.Unbounded;
   use Podmander.Database;
   use Podmander.Types;

   package Caddy_Repo renames Repository.Caddy;
   package Catalog_Repo renames Repository.Service_Catalog;
   package Generator renames Podmander.Generators.Caddy;

   procedure Reconcile_Node
     (Components : Caddy_Repo.Caddy_Repository;
      Catalog    : Catalog_Repo.Service_Catalog_Repository;
      Node_Id    : Node_Id_Type)
   is
      Routes : constant Catalog_Repo.Ingress_Route_Vectors.Vector :=
        Catalog.Current_Ingress_Routes (Node_Id);
      Latest : constant Configuration_Version_Option :=
        Components.Latest_Version (Node_Id);
   begin
      if Routes.Is_Empty and then not Latest.Present then
         return;
      end if;

      declare
         Snapshot : constant Generator.Route_Array :=
           [for I in Routes.First_Index .. Routes.Last_Index => Routes (I)];
         Content  : constant String := Generator.Render (Snapshot);
      begin
         if Latest.Present
           and then Components.Load_Version (Node_Id, Latest.Value).Content
                    = Content
         then
            return;
         end if;

         declare
            Component : constant Caddy_Component :=
              Components.Load_Component (Node_Id);
            Number    : constant Version_Number :=
              Components.Append_Version
                (Node_Id          => Node_Id,
                 Content          => Content,
                 Hash             => Podmander.Hashing.SHA256_Hex (Content),
                 Previous_Version => Component.Known_Active_Version);
         begin
            Components.Set_Desired_Version
              (Node_Id => Node_Id,
               Version => (Present => True, Value => Number));
         end;
      end;
   end Reconcile_Node;

   procedure Reconcile (DB : aliased in out Database.DB_Handle) is
      Components : constant Caddy_Repo.Caddy_Repository :=
        Caddy_Repo.Bind (DB);
      Catalog    : constant Catalog_Repo.Service_Catalog_Repository :=
        Catalog_Repo.Bind (DB);
   begin
      Components.Ensure_Ingress_Components;
      for Node_Id of Components.Component_Nodes loop
         Begin_Transaction (DB);
         begin
            Reconcile_Node
              (Components => Components,
               Catalog    => Catalog,
               Node_Id    => Node_Id);
            Commit_Transaction (DB);
         exception
            when E : Database_Error | Catalog_Repo.Invalid_Ingress_Route =>
               Rollback_Transaction (DB);
               Podmander.Logging.Error
                 ("caddy-reconciliation",
                  "Node"
                  & Node_Id'Image
                  & ": "
                  & Ada.Exceptions.Exception_Message (E));
            when others =>
               Rollback_Transaction (DB);
               raise;
         end;
      end loop;
   end Reconcile;

end Podmander.Controller.Caddy.Reconciliation;
