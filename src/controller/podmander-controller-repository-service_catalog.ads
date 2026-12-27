--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

--  Repository for Service_Catalog_Entry persistence.
--  The catalog is the single source of truth for deployment intent and status.

with Ada.Containers.Vectors;
with Podmander.Config;
with Podmander.Types;

package Podmander.Controller.Repository.Service_Catalog is

   package Ingress_Route_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Podmander.Config.Ingress_Route);

   Invalid_Ingress_Route : exception;

   type Service_Catalog_Repository (<>) is new Repository with private;

   function Bind
     (Connection : aliased in out Database.DB_Handle)
      return Service_Catalog_Repository;
   --  The connection must outlive the repository.

   function Create_Entry
     (Self           : Service_Catalog_Repository;
      Service_Id     : Podmander.Controller.Service_Id_Type;
      Node_Id        : Podmander.Controller.Node_Option := (Present => False);
      Target_Version : Podmander.Controller.Service_Version_Type)
      return Podmander.Controller.Service_Catalog_Entry;
   -- Insert a new catalog entry. Returns the created entry with its
   -- auto-generated id.

   function Get_By_Id
     (Self : Service_Catalog_Repository;
      Id   : Podmander.Controller.Service_Catalog_Row_Id)
      return Podmander.Controller.Service_Catalog_Entry;
   -- Return a catalog entry by id.
   -- Raises Database_Error with Not_Found if no matching entry exists.

   function Get_By_Service_Id
     (Self       : Service_Catalog_Repository;
      Service_Id : Podmander.Controller.Service_Id_Type)
      return Podmander.Controller.Service_Catalog_Entry;
   -- Return the catalog entry for the given service_id.
   -- Raises Database_Error with Not_Found if no entry exists.
   -- If multiple entries exist (different nodes), returns the first one.

   function Get_Unscheduled
     (Self : Service_Catalog_Repository)
      return Podmander.Controller.Catalog_Entry_Vectors.Vector;
   -- Return all catalog entries where node_id IS NULL.

   function Get_Pending
     (Self : Service_Catalog_Repository)
      return Podmander.Controller.Catalog_Entry_Vectors.Vector;
   -- Return all catalog entries where state = Pending.

   function Current_Ingress_Routes
     (Self    : Service_Catalog_Repository;
      Node_Id : Podmander.Types.Node_Id_Type)
      return Ingress_Route_Vectors.Vector;
   --  Resolve routes from assigned current Versions regardless of entry state.
   --  Raise Invalid_Ingress_Route on invalid persisted route data.

   function Update_On_Success
     (Self            : Service_Catalog_Repository;
      Id              : Podmander.Controller.Service_Catalog_Row_Id;
      Current_Version : Podmander.Controller.Service_Version_Type)
      return Boolean;
   -- Set current_version = Current_Version, state = Deployed, update updated_at.
   -- Returns True if a row was updated, False otherwise.

   function Update_On_Failure
     (Self : Service_Catalog_Repository;
      Id   : Podmander.Controller.Service_Catalog_Row_Id) return Boolean;
   -- Set state = Failed, update updated_at.
   -- Returns True if a row was updated, False otherwise.

   function Assign_Node
     (Self    : Service_Catalog_Repository;
      Id      : Podmander.Controller.Service_Catalog_Row_Id;
      Node_Id : Podmander.Types.Node_Id_Type) return Boolean;
   -- Set node_id = Node_Id, update updated_at.
   -- Returns True if a row was updated, False otherwise.

   function Set_Target
     (Self           : Service_Catalog_Repository;
      Id             : Podmander.Controller.Service_Catalog_Row_Id;
      Target_Version : Podmander.Controller.Service_Version_Type)
      return Boolean;
   -- Set target_version = Target_Version, state = Pending,
   -- update updated_at.  Returns True if a row was updated, False otherwise.

   function Set_State
     (Self  : Service_Catalog_Repository;
      Id    : Podmander.Controller.Service_Catalog_Row_Id;
      State : Catalog_Entry_State) return Boolean;
   --  Set state = State, update updated_at.
   --  Returns True if a row was updated, False otherwise.

   procedure Reset_In_Progress_For_Node
     (Self    : Service_Catalog_Repository;
      Node_Id : Podmander.Types.Node_Id_Type);
   --  Reset all In_Progress catalog entries for the given node
   --  back to Pending. Called when a node's agent reconnects to ensure
   --  any lost deploy commands are retried.

   procedure Reset_In_Progress (Self : Service_Catalog_Repository);
   --  Reset all In_Progress entries to Pending.
   --  Called on controller startup to handle stale in-progress entries
   --  from a previous controller crash.

private

   type Service_Catalog_Repository
     (Connection : not null access Database.DB_Handle)
   is new Repository (Connection) with null record;

end Podmander.Controller.Repository.Service_Catalog;
