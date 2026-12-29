--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Characters.Handling;
with Ada.Exceptions;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with AUnit.Assertions;
with AUnit.Test_Cases;
with CZMQ.Certificates;
with CZMQ.Messages;
with CZMQ.Sockets;
with Podmander.Agent.Connection;
with Podmander.Enrollment;
with Podmander.Logging;
with Podmander.Messages.All_Kinds;
pragma Unreferenced (Podmander.Messages.All_Kinds);
with Podmander.Messages.Heartbeats;
with Podmander.Messages.Registration_Requests;
with Podmander.Messages.Registration_Responses;
with Podmander.Messages.Status_Queries;

package body Podmander.Agent.Connection_Tests is

   use Ada.Strings.Unbounded;
   use AUnit.Assertions;
   package IO renames Ada.Text_IO;
   package Wire renames CZMQ.Messages;
   package Protocol renames Podmander.Messages;
   use type Wire.Receive_Status;
   use type Wire.Send_Status;

   type Connection_Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name (T : Connection_Test) return AUnit.Message_String
   is (AUnit.Format ("Podmander.Agent.Connection"));

   overriding
   procedure Register_Tests (T : in out Connection_Test);

   procedure Test_Drop_Malformed_Caddy_Command
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Endpoint         : constant String :=
        "inproc://agent-drop-malformed-caddy";
      Agent_Name       : constant String := "agent-caddy-test";
      Connection_Id    : constant String := "registered-caddy-test";
      Reply_Timeout_Ms : constant := 2_000;

      Router            : CZMQ.Sockets.Socket;
      Certificate       : CZMQ.Certificates.Certificate;
      Enrollment_Config : Enrollment.Enrollment_Config;
      Join_Token        : Unbounded_String;
      Route             : Unbounded_String;

      Prior_Output       : constant IO.File_Type := IO.Current_Output;
      Prior_Level        : constant Logging.Log_Level := Logging.Get_Level;
      Prior_Enabled      : constant Boolean := Logging.Output_Enabled;
      Sink               : IO.File_Type;
      Malformed_Warnings : Natural := 0;

      procedure Restore_Logging is
      begin
         Logging.Set_Output_Enabled (Prior_Enabled);
         Logging.Set_Level (Prior_Level);
         IO.Set_Output (Prior_Output);
      end Restore_Logging;

      procedure Send (Msg : in out Wire.Message) is
         Status : Wire.Send_Status;
      begin
         Msg.Send (Router, Status);
         Assert (Status = Wire.Enqueued, "Could not address the Agent");
      end Send;

      procedure Send (Msg : Protocol.Protocol_Message'Class) is
         Frames : Wire.Message := Wire.New_Message;
      begin
         Frames.Add_String (To_String (Route));
         Msg.Encode (Frames);
         Send (Frames);
      end Send;

      function Decode_From_Agent
        (Frames : in out Wire.Message) return Protocol.Protocol_Message'Class
      is
         Sender : constant String := Frames.Pop_String;
      begin
         Assert (Sender = To_String (Route), "Reply used a different route");
         return Protocol.Decode (Frames);
      end Decode_From_Agent;

      procedure Exercise_Connection is
         protected Shutdown is
            entry Wait;
            procedure Request;
         private
            Requested : Boolean := False;
         end Shutdown;

         protected body Shutdown is
            entry Wait when Requested is
            begin
               null;
            end Wait;

            procedure Request is
            begin
               Requested := True;
            end Request;
         end Shutdown;

         task Agent_Task is
            entry Join (Failure : out Unbounded_String);
         end Agent_Task;

         task body Agent_Task is
            Instance      : Agent_Instance;
            Cycle_Failure : Unbounded_String;
         begin
            begin
               Initialize
                 (Instance,
                  (Controller_Address   => To_Unbounded_String (Endpoint),
                   Agent_Name           => To_Unbounded_String (Agent_Name),
                   Join_Token           => Join_Token,
                   Heartbeat_Interval   => 4.0,
                   Registration_Timeout => 2.0,
                   others               => <>));
               --  Run_Cycle is one iteration of an already-started Agent.
               Instance.Running := True;
               select
                  Shutdown.Wait;
               then abort
                  Connection.Run_Cycle (Instance);
                  Cycle_Failure :=
                    To_Unbounded_String ("Run_Cycle exited before shutdown");
               end select;
            exception
               when E : others =>
                  Cycle_Failure :=
                    To_Unbounded_String
                      (Ada.Exceptions.Exception_Name (E)
                       & ": "
                       & Ada.Exceptions.Exception_Message (E));
            end;

            select
               accept Join (Failure : out Unbounded_String) do
                  Failure := Cycle_Failure;
               end Join;
            or
               terminate;
            end select;
         end Agent_Task;

         procedure Stop_And_Join (Failure : out Unbounded_String) is
         begin
            Shutdown.Request;
            select
               Agent_Task.Join (Failure);
            or
               delay 5.0;
               Assert (False, "Agent cycle did not shut down");
            end select;
         end Stop_And_Join;

         Frames   : Wire.Message;
         Received : Wire.Receive_Status;
         Failure  : Unbounded_String;
      begin
         Wire.Receive (Router, Frames, Received);
         Assert
           (Received = Wire.Success,
            "The live Agent did not send a registration request");
         Route := To_Unbounded_String (Frames.Pop_String);
         Assert (Length (Route) > 0, "Registration has no routing identity");
         declare
            Registration : constant Protocol.Protocol_Message'Class :=
              Protocol.Decode (Frames);
         begin
            Assert
              (Registration in Protocol.Registration_Request_Type'Class,
               "Expected a registration request");
            declare
               Request :
                 Protocol.Registration_Requests.Registration_Request renames
                   Protocol.Registration_Requests.Registration_Request
                     (Registration);
            begin
               Assert
                 (Request.Agent_Name = Agent_Name
                  and then Enrollment.Secret_Matches
                             (Enrollment_Config,
                              To_String (Request.Enrollment_Secret)),
                  "Registration did not use the test Agent's enrollment");
            end;
         end;

         Send
           (Protocol.Registration_Responses.Registration_Response'
              (Connection_Id => To_Unbounded_String (Connection_Id)));
         Wire.Receive (Router, Frames, Received);
         Assert
           (Received = Wire.Success, "Registration produced no heartbeat");
         declare
            Heartbeat : constant Protocol.Protocol_Message'Class :=
              Decode_From_Agent (Frames);
         begin
            Assert
              (Heartbeat in Protocol.Heartbeats.Heartbeat_Message
               and then Protocol.Heartbeats.Heartbeat_Message (Heartbeat)
                          .Connection_Id
                        = Connection_Id,
               "The Agent did not acknowledge the assigned connection ID");
         end;

         declare
            Malformed : Wire.Message := Wire.New_Message;
         begin
            Malformed.Add_String (To_String (Route));
            --  The required content property is absent.
            Malformed.Add_String
              ("{""kind"":""caddy_config_command"",""attempt_id"":1,"
               & """configuration_version"":1,""candidate_hash"":"""
               & [1 .. 64 => 'a']
               & """}");
            Send (Malformed);
         end;
         Send (Protocol.Status_Queries.Status_Query'(null record));

         Wire.Receive (Router, Frames, Received);
         if Received /= Wire.Success then
            Stop_And_Join (Failure);
            Assert
              (False,
               "No Status_Response after the malformed Caddy command"
               & (if Length (Failure) = 0
                  then ""
                  else "; Agent task: " & To_String (Failure)));
         end if;
         declare
            Reply : constant Protocol.Protocol_Message'Class :=
              Decode_From_Agent (Frames);
         begin
            Assert
              (Reply in Protocol.Status_Response_Type'Class,
               "Only the subsequent Status_Query should get a reply");
         end;

         Router.Set_Receive_Timeout (100);
         Wire.Receive (Router, Frames, Received);
         Assert
           (Received = Wire.Timeout,
            "Unexpected extra reply after the Status_Response");
         Stop_And_Join (Failure);
         Assert (Length (Failure) = 0, To_String (Failure));
      exception
         when others =>
            Shutdown.Request;
            raise;
      end Exercise_Connection;
   begin
      Certificate.Generate;
      Enrollment.Ensure_Secret (Enrollment_Config);
      Enrollment.Generate_Join_Token
        (Certificate.Public_Key, Enrollment_Config, Join_Token);

      CZMQ.Sockets.Open_Router (Router);
      Certificate.Apply (Router);
      Router.Set_Curve_Server;
      Router.Set_Router_Mandatory;
      Router.Set_Send_Timeout (Reply_Timeout_Ms);
      Router.Set_Receive_Timeout (Reply_Timeout_Ms);
      Router.Bind (Endpoint);

      IO.Create (Sink);
      IO.Set_Output (Sink);
      Logging.Set_Level (Logging.Warning);
      Logging.Set_Output_Enabled (True);
      --  The task belongs to this call's scope, so unwinding also finishes it
      --  before logging can be restored.
      Exercise_Connection;
      Restore_Logging;

      IO.Reset (Sink, IO.In_File);
      while not IO.End_Of_File (Sink) loop
         declare
            use Ada.Strings.Fixed;
            Line : constant String :=
              Ada.Characters.Handling.To_Lower (IO.Get_Line (Sink));
         begin
            if (Index (Line, "[warning") = 1 or else Index (Line, "<4>") = 1)
              and then Index (Line, "malformed") /= 0
              and then Index (Line, "controller") /= 0
            then
               Malformed_Warnings := Malformed_Warnings + 1;
            end if;
         end;
      end loop;
      IO.Close (Sink);
      Assert
        (Malformed_Warnings = 1,
         "Expected one warning about malformed Controller input; found"
         & Malformed_Warnings'Image);
   exception
      when others =>
         Restore_Logging;
         if IO.Is_Open (Sink) then
            IO.Close (Sink);
         end if;
         raise;
   end Test_Drop_Malformed_Caddy_Command;

   overriding
   procedure Register_Tests (T : in out Connection_Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine
        (T,
         Test_Drop_Malformed_Caddy_Command'Access,
         "Drops a malformed Caddy command and continues receiving");
   end Register_Tests;

   Result : aliased AUnit.Test_Suites.Test_Suite;
   Test   : aliased Connection_Test;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
   begin
      AUnit.Test_Suites.Add_Test (Result'Access, Test'Access);
      return Result'Access;
   end Suite;

end Podmander.Agent.Connection_Tests;
