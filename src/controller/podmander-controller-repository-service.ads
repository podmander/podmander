--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

--  Repository for Service and Service_Version persistence.

with Podmander.Controller.Service;

package Podmander.Controller.Repository.Service is

   type Service_Repository (<>) is new Repository with private;

   function Bind
     (Connection : aliased in out Database.DB_Handle)
      return Service_Repository;
   --  The connection must outlive the repository.

   function Create
     (Self : Service_Repository; Name : String)
      return Podmander.Controller.Service.Service;
   -- Create a Service or return the existing Service with that name.

   function Get_By_Name
     (Self : Service_Repository; Name : String)
      return Podmander.Controller.Service.Service;
   -- Return a Service by name. Raises Database_Error with Not_Found
   -- if no matching service exists.

   function Get_By_Id
     (Self : Service_Repository; Id : Podmander.Controller.Service_Id_Type)
      return Podmander.Controller.Service.Service;
   -- Return a Service by id. Raises Database_Error with Not_Found
   -- if no matching service exists.

   procedure Create_Version
     (Self    : Service_Repository;
      Version : Podmander.Controller.Service_Version);
   -- Persist a new Service_Version. Raises Database_Error with
   -- Constraint_Violation if the Service already has that Version number.

   function Get_Version
     (Self       : Service_Repository;
      Service_Id : Podmander.Controller.Service_Id_Type;
      Version    : Podmander.Controller.Service_Version_Type)
      return Podmander.Controller.Service_Version;
   -- Return a specific Service_Version by (service_id, version).
   -- Raises Database_Error with Not_Found if no matching version exists.

   function Get_Latest_Version
     (Self       : Service_Repository;
      Service_Id : Podmander.Controller.Service_Id_Type)
      return Podmander.Controller.Service_Version;
   -- Return the highest version number for the given service id.
   -- Raises Database_Error with Not_Found if no versions exist for service.

private

   type Service_Repository (Connection : not null access Database.DB_Handle) is
     new Repository (Connection)
   with null record;

end Podmander.Controller.Repository.Service;
