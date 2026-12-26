--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Podmander.Types;

package Podmander.Controller.Repository.Node is

   use Podmander.Types;

   type Node_Repository (<>) is new Repository with private;

   function Bind
     (Connection : aliased in out Database.DB_Handle) return Node_Repository;
   --  The connection must outlive the repository.

   function Create_Or_Get
     (Self : Node_Repository; Machine_Name : String) return Node_Id_Type;
   --  Ensure a Node exists for the given machine name. If one already
   --  exists, return its id; otherwise create it and return the new id.
   --  The machine name must be unique across all nodes.

   function Load_By_Name
     (Self : Node_Repository; Machine_Name : String) return Node_Id_Type;
   --  Return the id of the node with the given machine name.
   --  Raises Database_Error with Not_Found if no such node exists.

private

   type Node_Repository (Connection : not null access Database.DB_Handle) is
     new Repository (Connection)
   with null record;

end Podmander.Controller.Repository.Node;
