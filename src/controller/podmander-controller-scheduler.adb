--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Calendar;
with Podmander.Database;

package body Podmander.Controller.Scheduler is

   use Ada.Calendar;
   use Podmander.Database;

   --  Dummy entry returned in error cases where no real entry exists.
   Dummy_Entry : constant Podmander.Controller.Service_Catalog_Entry :=
     (Id              => 0,
      Service_Id      => Podmander.Controller.Service_Id_Type'First,
      Assigned_Node   => (Present => False),
      Current_Version => (Present => False),
      Target_Version  => Podmander.Controller.Service_Version_Type'First,
      State           => Pending,
      Updated_At      => Clock);

   ---------------
   -- Schedule --
   ---------------

   function Schedule
     (Agents         : Repository.Agent.Agent_Repository;
      Catalog        : Repository.Service_Catalog.Service_Catalog_Repository;
      Service_Id     : Podmander.Controller.Service_Id_Type;
      Target_Version : Podmander.Controller.Service_Version_Type;
      Strategy       : Podmander.Controller.Strategies.Strategy_Type'Class)
      return Schedule_Result
   is
      Existing : Podmander.Controller.Service_Catalog_Entry;

      function Select_Node return Podmander.Controller.Node_Option
      is (Strategy.Select_Node
            (Agents         => Agents,
             Service_Id     => Service_Id,
             Target_Version => Target_Version));
   begin
      begin
         Existing := Catalog.Get_By_Service_Id (Service_Id);
      exception
         when E : Podmander.Database.Database_Error =>
            if Parse_Error (E).Kind /= Not_Found then
               raise;
            end if;

            return
              (Ok            => True,
               Catalog_Entry =>
                 Catalog.Create_Entry
                   (Service_Id     => Service_Id,
                    Node_Id        => Select_Node,
                    Target_Version => Target_Version),
               Error         => None);
      end;

      declare
         Selected : constant Podmander.Controller.Node_Option :=
           (if Existing.Assigned_Node.Present
            then (Present => False)
            else Select_Node);
         Updated  : Boolean;
         pragma Unreferenced (Updated);
      begin
         Updated := Catalog.Set_Target (Existing.Id, Target_Version);

         if Selected.Present then
            Updated := Catalog.Assign_Node (Existing.Id, Selected.Node_Id);
         end if;

         return
           (Ok            => True,
            Catalog_Entry => Catalog.Get_By_Id (Existing.Id),
            Error         => None);
      end;
   exception
      when Podmander.Database.Database_Error =>
         return
           (Ok            => False,
            Catalog_Entry => Dummy_Entry,
            Error         => Database_Error);
   end Schedule;

end Podmander.Controller.Scheduler;
