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
      Selected : constant Podmander.Controller.Node_Option :=
        Strategy.Select_Node
          (Agents         => Agents,
           Service_Id     => Service_Id,
           Target_Version => Target_Version);
   begin
      begin
         --  Try to update an existing entry
         declare
            Existing : constant Podmander.Controller.Service_Catalog_Entry :=
              Catalog.Get_By_Service_Id (Service_Id);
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
         when E : Podmander.Database.Database_Error =>
            declare
               Info : constant Error_Info := Parse_Error (E);
            begin
               if Info.Kind = Not_Found then
                  return
                    (Ok            => True,
                     Catalog_Entry =>
                       Catalog.Create_Entry
                         (Service_Id     => Service_Id,
                          Node_Id        => Selected,
                          Target_Version => Target_Version),
                     Error         => None);
               end if;
            end;
            return
              (Ok            => False,
               Catalog_Entry => Dummy_Entry,
               Error         => Database_Error);
      end;
   end Schedule;

end Podmander.Controller.Scheduler;
