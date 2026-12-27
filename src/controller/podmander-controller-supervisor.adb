--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Strings.Unbounded;
with Podmander.Controller.Repository.Agent;
with Podmander.Controller.Repository.Caddy;
with Podmander.Controller.Repository.Service;
with Podmander.Controller.Repository.Service_Catalog;
with Podmander.Controller.Scheduler;
with Podmander.Controller.Service;
with Podmander.Controller.Strategies.First_Available;
with Podmander.Generators.Quadlet;
with Podmander.Logging;
with Podmander.Messages.Deployment_Commands;
with Podmander.Types;

package body Podmander.Controller.Supervisor is

   use Ada.Strings.Unbounded;
   use Podmander.Types;

   package Cat_Repo renames Repository.Service_Catalog;

   --  Convert a Service_Version plus its name into a Service_Definition.
   function To_Service_Definition
     (SV : Service_Version; Name : String) return Service_Definition is
   begin
      return
        (Service_Name      => To_Unbounded_String (Name),
         Image             => SV.Image,
         Env               => SV.Env,
         Env_Count         => SV.Env_Count,
         Ports             => SV.Ports,
         Ports_Count       => SV.Ports_Count,
         Named_Ports       => SV.Named_Ports,
         Named_Ports_Count => SV.Named_Ports_Count,
         Ingress           => SV.Ingress,
         Volumes           => SV.Volumes,
         Volumes_Count     => SV.Volumes_Count,
         Description       => SV.Description,
         WantedBy          => SV.Wanted_By);
   end To_Service_Definition;

   --  Send a Deployment_Command to the agent identified by Cat_Entry's assigned
   --  node. Does nothing if no node is assigned or no Registered agent serves
   --  that node.
   procedure Try_Deploy_Entry
     (Agents    : Repository.Agent.Agent_Repository;
      Catalog   : Cat_Repo.Service_Catalog_Repository;
      Services  : Repository.Service.Service_Repository;
      Chan      : in out Control_Channel.Channel;
      Cat_Entry : Service_Catalog_Entry)
   is
      use Podmander.Messages.Deployment_Commands;
      use type Control_Channel.Send_Outcome;
      All_Agents          : constant Podmander.Types.Agent_Maps.Map :=
        Agents.Load_All;
      Agent_Found         : Boolean := False;
      Agent_Connection_Id : Ada.Strings.Unbounded.Unbounded_String;
   begin
      if not Cat_Entry.Assigned_Node.Present then
         return;
      end if;

      for Cur in All_Agents.Iterate loop
         declare
            Info : constant Podmander.Types.Agent_Info :=
              Podmander.Types.Agent_Maps.Element (Cur);
         begin
            if Info.Node_Id = Cat_Entry.Assigned_Node.Node_Id
              and then Info.State = Podmander.Types.Registered
            then
               Agent_Found := True;
               Agent_Connection_Id := Info.Connection_Id;
               exit;
            end if;
         end;
      end loop;

      if not Agent_Found then
         return;
      end if;

      declare
         SV           : constant Service_Version :=
           Services.Get_Version
             (Cat_Entry.Service_Id, Cat_Entry.Target_Version);
         SD           : constant Service_Definition :=
           To_Service_Definition (SV, "");
         Svc          : constant Podmander.Controller.Service.Service :=
           Services.Get_By_Id (Cat_Entry.Service_Id);
         SD_With_Name : constant Service_Definition :=
           (Service_Name      => Svc.Name,
            Image             => SD.Image,
            Env               => SD.Env,
            Env_Count         => SD.Env_Count,
            Ports             => SD.Ports,
            Ports_Count       => SD.Ports_Count,
            Named_Ports       => SD.Named_Ports,
            Named_Ports_Count => SD.Named_Ports_Count,
            Ingress           => SD.Ingress,
            Volumes           => SD.Volumes,
            Volumes_Count     => SD.Volumes_Count,
            Description       => SD.Description,
            WantedBy          => SD.WantedBy);
         Quadlet      : constant String :=
           Podmander.Generators.Quadlet.Render (SD_With_Name);
         Cmd          : constant Deployment_Command :=
           (Catalog_Id   => Cat_Entry.Id,
            Service_Name => Svc.Name,
            Quadlet      => To_Unbounded_String (Quadlet));
         Outcome      : Control_Channel.Send_Outcome;
      begin
         Chan.Send (To_String (Agent_Connection_Id), Cmd, Outcome);
         if Outcome = Control_Channel.Message_Enqueued then
            declare
               Set_State_Ok : constant Boolean :=
                 Catalog.Set_State (Cat_Entry.Id, In_Progress);
               pragma Unreferenced (Set_State_Ok);
            begin
               null;
            end;
            Podmander.Logging.Info
              ("supervisor",
               "Deploying "
               & To_String (Svc.Name)
               & " v"
               & Cat_Entry.Target_Version'Image
               & " to "
               & To_String (Agent_Connection_Id)
               & " (catalog "
               & Cat_Entry.Id'Image
               & ")");
         else
            Podmander.Logging.Warning
              ("supervisor",
               "Deployment attempt for "
               & To_String (Svc.Name)
               & " v"
               & Cat_Entry.Target_Version'Image
               & " was not enqueued ("
               & Control_Channel.Send_Outcome'Image (Outcome)
               & ")");
         end if;
      end;
   end Try_Deploy_Entry;

   --  Schedule all catalog entries that have no assigned node, using the
   --  First_Available strategy.
   procedure Schedule_Unscheduled
     (Agents  : Repository.Agent.Agent_Repository;
      Catalog : Cat_Repo.Service_Catalog_Repository)
   is
      Unscheduled : constant Catalog_Entry_Vectors.Vector :=
        Catalog.Get_Unscheduled;
   begin
      for Cursor in Unscheduled.Iterate loop
         declare
            Cat_Entry : constant Service_Catalog_Entry :=
              Catalog_Entry_Vectors.Element (Cursor);
            Result    : constant Scheduler.Schedule_Result :=
              Scheduler.Schedule
                (Agents         => Agents,
                 Catalog        => Catalog,
                 Service_Id     => Cat_Entry.Service_Id,
                 Target_Version => Cat_Entry.Target_Version,
                 Strategy       =>
                   Podmander.Controller.Strategies.First_Available.Instance);
         begin
            if Result.Ok and then Result.Catalog_Entry.Assigned_Node.Present
            then
               Podmander.Logging.Info
                 ("supervisor",
                  "Scheduled catalog entry "
                  & Cat_Entry.Id'Image
                  & " to node "
                  & Result.Catalog_Entry.Assigned_Node.Node_Id'Image);
            end if;
         end;
      end loop;
   end Schedule_Unscheduled;

   --  Attempt to deploy all Pending catalog entries that have an assigned node
   --  and a Registered agent.
   procedure Deploy_Pending
     (Agents   : Repository.Agent.Agent_Repository;
      Catalog  : Cat_Repo.Service_Catalog_Repository;
      Services : Repository.Service.Service_Repository;
      Chan     : in out Control_Channel.Channel)
   is
      Pending_Entries : constant Catalog_Entry_Vectors.Vector :=
        Catalog.Get_Pending;
   begin
      for Cursor in Pending_Entries.Iterate loop
         Try_Deploy_Entry
           (Agents    => Agents,
            Catalog   => Catalog,
            Services  => Services,
            Chan      => Chan,
            Cat_Entry => Catalog_Entry_Vectors.Element (Cursor));
      end loop;
   end Deploy_Pending;

   procedure Tick
     (DB   : aliased in out Podmander.Database.DB_Handle;
      Chan : in out Control_Channel.Channel)
   is
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (DB);
      Agents  : constant Repository.Agent.Agent_Repository :=
        Repository.Agent.Bind (DB);
      Caddy   : constant Repository.Caddy.Caddy_Repository :=
        Repository.Caddy.Bind (DB);
   begin
      Schedule_Unscheduled (Agents, Catalog);
      Caddy.Ensure_Ingress_Components;
      declare
         Services : constant Repository.Service.Service_Repository :=
           Repository.Service.Bind (DB);
      begin
         Deploy_Pending
           (Agents   => Agents,
            Catalog  => Catalog,
            Services => Services,
            Chan     => Chan);
      end;
   end Tick;

   procedure Recover (DB : aliased in out Podmander.Database.DB_Handle) is
      Catalog : constant Cat_Repo.Service_Catalog_Repository :=
        Cat_Repo.Bind (DB);
   begin
      Catalog.Reset_In_Progress;
   end Recover;

end Podmander.Controller.Supervisor;
