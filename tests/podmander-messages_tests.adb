--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with AUnit.Assertions;
with AUnit.Test_Cases;
with Ada.Calendar;
with Ada.Exceptions;
with Ada.Strings.Unbounded;
with CZMQ.Messages;
with GNATCOLL.JSON;
with Podmander.Messages;
with Podmander.Messages.All_Kinds;
pragma Unreferenced (Podmander.Messages.All_Kinds);
with Podmander.Messages.Caddy_Config;
with Podmander.Messages.Deployment_Commands;
with Podmander.Messages.Deployment_Results;
with Podmander.Messages.Heartbeats;
with Podmander.Messages.JSON_Utils;
with Podmander.Messages.Registration_Requests;
with Podmander.Messages.Registration_Responses;
with Podmander.Messages.Result_Codes;
with Podmander.Messages.Status_Queries;
with Podmander.Messages.Status_Responses;
with Podmander.Messages.Stack_Submissions;
with Podmander.Messages.Stack_Submission_Results;

package body Podmander.Messages_Tests is

   use Ada.Strings.Unbounded;
   use AUnit.Assertions;
   use Podmander.Messages.Result_Codes;

   subtype Caddy_Config_Command_Type is
     Podmander.Messages.Caddy_Config.Caddy_Config_Command_Type;
   subtype Caddy_Config_Result_Type is
     Podmander.Messages.Caddy_Config.Caddy_Config_Result_Type;

   type Message_Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name (T : Message_Test) return AUnit.Message_String
   is (AUnit.Format ("Message Protocol"));

   overriding
   procedure Register_Tests (T : in out Message_Test);

   -- Test: Registration_Request round-trip encode/decode
   procedure Test_Registration_Request_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Registration_Requests;
      Original : constant Registration_Request :=
        (Agent_Name        => To_Unbounded_String ("web-1"),
         Enrollment_Secret => To_Unbounded_String ("secret123"));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);
      Assert (Msg.Size = 1, "Expected 1 frame (JSON), got" & Msg.Size'Image);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert
           (Decoded in Registration_Request, "Expected Registration_Request");
         Assert
           (To_String (Registration_Request (Decoded).Agent_Name) = "web-1",
            "Agent name mismatch");
         Assert
           (To_String (Registration_Request (Decoded).Enrollment_Secret)
            = "secret123",
            "Enrollment secret mismatch");
      end;
   end Test_Registration_Request_Round_Trip;

   -- Test: Registration_Response round-trip encode/decode
   procedure Test_Registration_Response_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Registration_Responses;
      Original : constant Registration_Response :=
        (Connection_Id => To_Unbounded_String ("node-42"));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);
      Assert (Msg.Size = 1, "Expected 1 frame (JSON), got" & Msg.Size'Image);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert
           (Decoded in Registration_Response,
            "Expected Registration_Response");
         Assert
           (To_String (Registration_Response (Decoded).Connection_Id)
            = "node-42",
            "Connection ID mismatch");
      end;
   end Test_Registration_Response_Round_Trip;

   -- Test: Heartbeat_Message round-trip encode/decode
   procedure Test_Heartbeat_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Heartbeats;
      Now      : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Original : constant Heartbeat_Message :=
        (Connection_Id => To_Unbounded_String ("node-42"), Timestamp => Now);
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);
      Assert (Msg.Size = 1, "Expected 1 frame (JSON), got" & Msg.Size'Image);

      declare
         use Podmander.Messages;
         use type Ada.Calendar.Time;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert (Decoded in Heartbeat_Message, "Expected Heartbeat_Message");
         Assert
           (To_String (Heartbeat_Message (Decoded).Connection_Id) = "node-42",
            "Connection ID mismatch");
         -- Timestamp survives round-trip through string formatting
         -- (sub-second precision may be lost)
         Assert
           (abs (Heartbeat_Message (Decoded).Timestamp - Now) < 1.0,
            "Timestamp drift exceeds 1 second");
      end;
   end Test_Heartbeat_Round_Trip;

   -- Test: Deployment_Command round-trip encode/decode
   procedure Test_Deploy_Command_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Deployment_Commands;
      Original : constant Deployment_Command :=
        (Catalog_Id   => 42,
         Service_Name => To_Unbounded_String ("api"),
         Quadlet      =>
           To_Unbounded_String
             ("[Unit]"
              & Character'Val (10)
              & "Name=api"
              & Character'Val (10)));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);
      Assert (Msg.Size = 1, "Expected 1 frame (JSON), got" & Msg.Size'Image);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert (Decoded in Deployment_Command, "Expected Deployment_Command");
         Assert
           (Deployment_Command (Decoded).Catalog_Id = 42,
            "Catalog_Id mismatch");
         Assert
           (To_String (Deployment_Command (Decoded).Service_Name) = "api",
            "Service name mismatch");
         Assert
           (To_String (Deployment_Command (Decoded).Quadlet)
            = To_String (Original.Quadlet),
            "Quadlet content mismatch");
      end;
   end Test_Deploy_Command_Round_Trip;

   -- Test: Deployment_Command rejects a negative catalog ID on decode
   procedure Test_Deploy_Command_Negative_Catalog_Id
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Msg : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Msg.Add_String
        ("{""kind"":""deployment"",""catalog_id"":-1,"
         & """service_name"":""api"",""quadlet"":""[Container]""}");

      declare
         use Podmander.Messages;
         Ignored : constant Protocol_Message'Class := Decode (Msg);
         pragma Unreferenced (Ignored);
      begin
         Assert (False, "Expected Decode_Error for negative catalog_id");
      end;
   exception
      when Podmander.Messages.Decode_Error =>
         null;
   end Test_Deploy_Command_Negative_Catalog_Id;

   -- Test: Deployment_Result round-trip encode/decode (Ok)
   procedure Test_Deploy_Result_Ok_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Deployment_Results;
      Original : constant Deployment_Result :=
        (Catalog_Id    => 42,
         Code          => Podmander.Messages.Result_Codes.Ok,
         Service_Name  => To_Unbounded_String ("api"),
         Error_Message => To_Unbounded_String (""));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert (Decoded in Deployment_Result, "Expected Deployment_Result");
         Assert
           (Deployment_Result (Decoded).Catalog_Id = 42,
            "Catalog_Id mismatch");
         Assert
           (Deployment_Result (Decoded).Code
            = Podmander.Messages.Result_Codes.Ok,
            "Expected Code = Ok");
         Assert
           (To_String (Deployment_Result (Decoded).Service_Name) = "api",
            "Service name mismatch");
         Assert
           (To_String (Deployment_Result (Decoded).Error_Message) = "",
            "Expected empty error message");
      end;
   end Test_Deploy_Result_Ok_Round_Trip;

   -- Test: Deployment_Result rejects a negative catalog ID on decode
   procedure Test_Deploy_Result_Negative_Catalog_Id
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Msg : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Msg.Add_String
        ("{""kind"":""deployment_ack"",""catalog_id"":-1,"
         & """code"":""ok"",""service_name"":""api"","
         & """error_message"":""""}");

      declare
         use Podmander.Messages;
         Ignored : constant Protocol_Message'Class := Decode (Msg);
         pragma Unreferenced (Ignored);
      begin
         Assert (False, "Expected Decode_Error for negative catalog_id");
      end;
   exception
      when Podmander.Messages.Decode_Error =>
         null;
   end Test_Deploy_Result_Negative_Catalog_Id;

   -- Test: Deployment_Result round-trip encode/decode (Failed)
   procedure Test_Deploy_Result_Failed_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Deployment_Results;
      Original : constant Deployment_Result :=
        (Catalog_Id    => 7,
         Code          => Podmander.Messages.Result_Codes.Failed,
         Service_Name  => To_Unbounded_String ("db"),
         Error_Message => To_Unbounded_String ("image pull failed"));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert
           (Deployment_Result (Decoded).Code
            = Podmander.Messages.Result_Codes.Failed,
            "Expected Code = Failed");
         Assert
           (To_String (Deployment_Result (Decoded).Error_Message)
            = "image pull failed",
            "Error message mismatch");
      end;
   end Test_Deploy_Result_Failed_Round_Trip;

   -- Test: Deployment_Result round-trip encode/decode (Unavailable)
   procedure Test_Deploy_Result_Unavailable_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Deployment_Results;
      Original : constant Deployment_Result :=
        (Catalog_Id    => 99,
         Code          => Podmander.Messages.Result_Codes.Unavailable,
         Service_Name  => To_Unbounded_String ("svc"),
         Error_Message => To_Unbounded_String ("systemctl not found"));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert
           (Deployment_Result (Decoded).Code
            = Podmander.Messages.Result_Codes.Unavailable,
            "Expected Code = Unavailable");
      end;
   end Test_Deploy_Result_Unavailable_Round_Trip;

   -- Test: Status_Query round-trip encode/decode
   procedure Test_Status_Query_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Status_Queries;
      Original : constant Status_Query := (null record);
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);
      Assert (Msg.Size = 1, "Expected 1 frame (JSON), got" & Msg.Size'Image);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert (Decoded in Status_Query, "Expected Status_Query");
      end;
   end Test_Status_Query_Round_Trip;

   -- Test: Status_Response round-trip encode/decode (Ok)
   procedure Test_Status_Response_Ok_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Status_Responses;
      Original : constant Status_Response :=
        (Code          => Podmander.Messages.Result_Codes.Ok,
         Containers    =>
           To_Unbounded_String
             ("web-1"
              & Character'Val (9)
              & "Up 2 hours"
              & Character'Val (10)
              & "db-1"
              & Character'Val (9)
              & "Up 3 hours"),
         Error_Message => To_Unbounded_String (""));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert (Decoded in Status_Response, "Expected Status_Response");
         Assert
           (Status_Response (Decoded).Code
            = Podmander.Messages.Result_Codes.Ok,
            "Expected Code = Ok");
         Assert
           (To_String (Status_Response (Decoded).Containers)
            = To_String (Original.Containers),
            "Containers content mismatch");
         Assert
           (To_String (Status_Response (Decoded).Error_Message) = "",
            "Expected empty Error_Message");
      end;
   end Test_Status_Response_Ok_Round_Trip;

   -- Test: Status_Response round-trip encode/decode (Failed)
   procedure Test_Status_Response_Failed_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Status_Responses;
      Original : constant Status_Response :=
        (Code          => Podmander.Messages.Result_Codes.Failed,
         Containers    => To_Unbounded_String (""),
         Error_Message => To_Unbounded_String ("podman ps failed"));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert
           (Status_Response (Decoded).Code
            = Podmander.Messages.Result_Codes.Failed,
            "Expected Code = Failed");
         Assert
           (To_String (Status_Response (Decoded).Error_Message)
            = "podman ps failed",
            "Error_Message mismatch");
         Assert
           (To_String (Status_Response (Decoded).Containers) = "",
            "Expected empty Containers");
      end;
   end Test_Status_Response_Failed_Round_Trip;

   -- Test: Result_Code encode/decode round-trip
   procedure Test_Result_Code_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
   begin
      for Code in Result_Code loop
         Assert
           (Decode_Code (Encode_Code (Code)) = Code,
            "Round-trip failed for " & Result_Code'Image (Code));
      end loop;
   end Test_Result_Code_Round_Trip;

   -- Test: Decode_Code raises Decode_Error for unknown string
   procedure Test_Decode_Code_Unknown
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
   begin
      declare
         Ignored : Result_Code;
         pragma Unreferenced (Ignored);
      begin
         Ignored := Decode_Code ("BOGUS");
         Assert (False, "Expected Decode_Error for unknown code");
      end;
   exception
      when Podmander.Messages.Decode_Error =>
         null;  --  Expected
   end Test_Decode_Code_Unknown;

   -- Test: Stack_Submission round-trip encode/decode
   procedure Test_Stack_Submission_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Stack_Submissions;
      Original : constant Stack_Submission :=
        (TOML              =>
           To_Unbounded_String
             ("[container]" & Character'Val (10) & "name = ""web"""),
         Enrollment_Secret => To_Unbounded_String ("secret456"));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);
      Assert (Msg.Size = 1, "Expected 1 frame (JSON), got" & Msg.Size'Image);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert (Decoded in Stack_Submission, "Expected Stack_Submission");
         Assert
           (To_String (Stack_Submission (Decoded).TOML)
            = To_String (Original.TOML),
            "TOML content mismatch");
         Assert
           (To_String (Stack_Submission (Decoded).Enrollment_Secret)
            = "secret456",
            "Enrollment_Secret mismatch");
      end;
   end Test_Stack_Submission_Round_Trip;

   -- Test: Stack_Submission_Result round-trip encode/decode (success)
   procedure Test_Stack_Submission_Result_Success_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Stack_Submission_Results;
      Original : constant Stack_Submission_Result :=
        (Success => True, Message => To_Unbounded_String ("stack deployed"));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);
      Assert (Msg.Size = 1, "Expected 1 frame (JSON), got" & Msg.Size'Image);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert
           (Decoded in Stack_Submission_Result,
            "Expected Stack_Submission_Result");
         Assert
           (Stack_Submission_Result (Decoded).Success = True,
            "Expected Success = True");
         Assert
           (To_String (Stack_Submission_Result (Decoded).Message)
            = "stack deployed",
            "Message mismatch");
      end;
   end Test_Stack_Submission_Result_Success_Round_Trip;

   -- Test: Stack_Submission_Result round-trip encode/decode (failure)
   procedure Test_Stack_Submission_Result_Failure_Round_Trip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages.Stack_Submission_Results;
      Original : constant Stack_Submission_Result :=
        (Success => False, Message => To_Unbounded_String ("invalid TOML"));
      Msg      : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Original.Encode (Msg);
      Assert (Msg.Size = 1, "Expected 1 frame (JSON), got" & Msg.Size'Image);

      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
      begin
         Assert
           (Decoded in Stack_Submission_Result,
            "Expected Stack_Submission_Result");
         Assert
           (Stack_Submission_Result (Decoded).Success = False,
            "Expected Success = False");
         Assert
           (To_String (Stack_Submission_Result (Decoded).Message)
            = "invalid TOML",
            "Message mismatch");
      end;
   end Test_Stack_Submission_Result_Failure_Round_Trip;

   -- Test: Decode of Stack_Submission_Result with invalid success field raises Decode_Error
   procedure Test_Stack_Submission_Result_Invalid_Success
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Msg : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      -- Manually craft a message with an invalid "success" value
      Msg.Add_String
        ("""{""""kind"""": """"stack_submission_ack"""", """"success"""": """"maybe"""","""
         & """ """"message"""": """"test""""}""");
      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
         pragma Unreferenced (Decoded);
      begin
         Assert (False, "Expected Decode_Error for invalid success field");
      end;
   exception
      when Podmander.Messages.Decode_Error =>
         null;  --  Expected
   end Test_Stack_Submission_Result_Invalid_Success;

   -- Stub decoder for Registration test (library-level so 'Access is valid).
   function Stub_Decoder
     (Obj : GNATCOLL.JSON.JSON_Value)
      return Podmander.Messages.Protocol_Message'Class;

   function Stub_Decoder
     (Obj : GNATCOLL.JSON.JSON_Value)
      return Podmander.Messages.Protocol_Message'Class
   is
      pragma Unreferenced (Obj);
   begin
      return
        Podmander.Messages.Registration_Requests.Registration_Request'
          (Agent_Name        => To_Unbounded_String (""),
           Enrollment_Secret => To_Unbounded_String (""));
   end Stub_Decoder;

   -- Test: Registering an already-registered kind raises Already_Registered
   procedure Test_Register_Duplicate_Kind
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
   begin
      Podmander.Messages.Register
        (Podmander.Messages.Registration_Request_Kind, Stub_Decoder'Access);
      Assert (False, "Expected Already_Registered for duplicate kind");
   exception
      when Podmander.Messages.Already_Registered =>
         null;  --  Expected
   end Test_Register_Duplicate_Kind;

   -- Test: Decode of unknown message type raises Decode_Error
   procedure Test_Decode_Unknown_Kind
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Msg : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Msg.Add_String ("""{""""kind"""": """"bogus""""}""");
      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
         pragma Unreferenced (Decoded);
      begin
         Assert (False, "Expected Decode_Error for unknown kind");
      end;
   exception
      when Podmander.Messages.Decode_Error =>
         null;  --  Expected
   end Test_Decode_Unknown_Kind;

   -- Test: Decode of malformed JSON raises Decode_Error
   procedure Test_Decode_Malformed_JSON
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Msg : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
   begin
      Msg.Add_String ("not json at all");
      declare
         use Podmander.Messages;
         Decoded : constant Protocol_Message'Class := Decode (Msg);
         pragma Unreferenced (Decoded);
      begin
         Assert (False, "Expected Decode_Error for malformed JSON");
      end;
   exception
      when Podmander.Messages.Decode_Error =>
         null;  --  Expected
   end Test_Decode_Malformed_JSON;

   -- JSON_Utils tests

   -- Test: Get_Kind returns the same value that was set
   procedure Test_Get_Kind (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      Podmander.Messages.JSON_Utils.Set_Kind (Obj, "deploy");
      Assert
        (Podmander.Messages.JSON_Utils.Get_Kind (Obj) = "deploy",
         "Get_Kind did not return the expected value");
   end Test_Get_Kind;

   -- Test: Get_Kind raises Decode_Error on missing field
   procedure Test_Get_Kind_Missing
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      declare
         Ignored : constant String :=
           Podmander.Messages.JSON_Utils.Get_Kind (Obj);
         pragma Unreferenced (Ignored);
      begin
         Assert (False, "Expected Decode_Error for missing kind field");
      end;
   exception
      when Podmander.Messages.Decode_Error =>
         null;  --  Expected
   end Test_Get_Kind_Missing;

   -- Test: Set_Kind then Get_Kind round-trip
   procedure Test_Set_Kind_And_Get_Kind
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      Podmander.Messages.JSON_Utils.Set_Kind (Obj, "deploy");
      Assert
        (Podmander.Messages.JSON_Utils.Get_Kind (Obj) = "deploy",
         "Set_Kind then Get_Kind did not round-trip correctly");
   end Test_Set_Kind_And_Get_Kind;

   -- Test: Get_Field (String) returns the value that was set
   procedure Test_Get_Field_String
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      Podmander.Messages.JSON_Utils.Set_Field (Obj, "name", "web-1");
      Assert
        (Podmander.Messages.JSON_Utils.Get_Field (Obj, "name") = "web-1",
         "Get_Field (String) did not return the expected value");
   end Test_Get_Field_String;

   -- Test: Get_Field (String) raises Decode_Error on missing field
   procedure Test_Get_Field_String_Missing
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      declare
         Ignored : constant String :=
           Podmander.Messages.JSON_Utils.Get_Field (Obj, "name");
         pragma Unreferenced (Ignored);
      begin
         Assert (False, "Expected Decode_Error for missing string field");
      end;
   exception
      when Podmander.Messages.Decode_Error =>
         null;  --  Expected
   end Test_Get_Field_String_Missing;

   -- Test: Get_Field (Integer) returns the value that was set
   procedure Test_Get_Field_Integer
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      Podmander.Messages.JSON_Utils.Set_Field (Obj, "catalog_id", 42);
      Assert
        (Podmander.Messages.JSON_Utils.Get_Field (Obj, "catalog_id") = 42,
         "Get_Field (Integer) did not return the expected value");
   end Test_Get_Field_Integer;

   -- Test: Get_Field (Integer) raises Decode_Error on missing field
   procedure Test_Get_Field_Integer_Missing
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Obj     : constant GNATCOLL.JSON.JSON_Value :=
        GNATCOLL.JSON.Create_Object;
      Ignored : Integer;
      pragma Unreferenced (Ignored);
   begin
      Ignored := Podmander.Messages.JSON_Utils.Get_Field (Obj, "catalog_id");
      Assert (False, "Expected Decode_Error for missing integer field");
   exception
      when Podmander.Messages.Decode_Error =>
         null;  --  Expected
   end Test_Get_Field_Integer_Missing;

   -- Test: Get_Field (Time) returns a value within 1 second of the original
   procedure Test_Get_Field_Time (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Now : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      Podmander.Messages.JSON_Utils.Set_Field (Obj, "ts", Now);
      declare
         use type Ada.Calendar.Time;
         Result : constant Ada.Calendar.Time :=
           Podmander.Messages.JSON_Utils.Get_Field (Obj, "ts");
      begin
         Assert (abs (Result - Now) < 1.0, "Timestamp drift exceeds 1 second");
      end;
   end Test_Get_Field_Time;

   -- Test: Get_Field (Time) raises Decode_Error on missing field
   procedure Test_Get_Field_Time_Missing
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Obj     : constant GNATCOLL.JSON.JSON_Value :=
        GNATCOLL.JSON.Create_Object;
      Ignored : Ada.Calendar.Time;
      pragma Unreferenced (Ignored);
   begin
      Ignored := Podmander.Messages.JSON_Utils.Get_Field (Obj, "ts");
      Assert (False, "Expected Decode_Error for missing timestamp field");
   exception
      when Podmander.Messages.Decode_Error =>
         null;  --  Expected
   end Test_Get_Field_Time_Missing;

   -- Test: Set_Field (String) stores value accessible via GNATCOLL directly
   procedure Test_Set_Field_String
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      Podmander.Messages.JSON_Utils.Set_Field (Obj, "name", "test");
      declare
         Name : constant String := Obj.Get ("name");
      begin
         Assert
           (Name = "test",
            "Set_Field (String) did not store the correct value");
      end;
   end Test_Set_Field_String;

   -- Test: Set_Field (Integer) stores value accessible via GNATCOLL directly
   procedure Test_Set_Field_Integer
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      Podmander.Messages.JSON_Utils.Set_Field (Obj, "count", 7);
      declare
         Count : constant Integer := Obj.Get ("count");
      begin
         Assert
           (Count = 7, "Set_Field (Integer) did not store the correct value");
      end;
   end Test_Set_Field_Integer;

   -- Test: Set_Field (Time) creates a string field accessible via GNATCOLL
   procedure Test_Set_Field_Time (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use type GNATCOLL.JSON.JSON_Value_Type;
      Now : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      Podmander.Messages.JSON_Utils.Set_Field (Obj, "ts", Now);
      Assert
        (Obj.Has_Field ("ts"), "Set_Field (Time) did not create the field");
      Assert
        (Obj.Get ("ts").Kind = GNATCOLL.JSON.JSON_String_Type,
         "Set_Field (Time) did not store a string value");
   end Test_Set_Field_Time;

   -- Test: Result_Code JSON encode/decode round-trip
   procedure Test_Result_Code_Round_Trip_JSON
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
   begin
      for Code in Result_Code loop
         Assert
           (Podmander.Messages.JSON_Utils.Decode_Code
              (Podmander.Messages.JSON_Utils.Encode_Code (Code))
            = Code,
            "JSON round-trip failed for " & Result_Code'Image (Code));
      end loop;
   end Test_Result_Code_Round_Trip_JSON;

   -- Test: JSON_Utils.Decode_Code raises Decode_Error for unknown string
   procedure Test_Decode_Code_Unknown_JSON
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
   begin
      declare
         Ignored : Result_Code;
         pragma Unreferenced (Ignored);
      begin
         Ignored := Podmander.Messages.JSON_Utils.Decode_Code ("BOGUS");
         Assert (False, "Expected Decode_Error for unknown code");
      end;
   exception
      when Podmander.Messages.Decode_Error =>
         null;  --  Expected
   end Test_Decode_Code_Unknown_JSON;

   procedure Test_Caddy_Config_Command_First_Apply
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use GNATCOLL.JSON;
      use Podmander.Messages;

      Combining_Acute  : constant String :=
        Character'Val (16#CC#) & Character'Val (16#81#);
      CRLF             : constant String :=
        Character'Val (13) & Character'Val (10);
      Expected_Content : constant String :=
        "example.com {"
        & CRLF
        & "  respond ""Cafe"
        & Combining_Acute
        & " \ path"""
        & CRLF
        & "}"
        & CRLF;
      --  Deliberately not the content digest: the Agent checks it later.
      Candidate_Hash   : constant String (1 .. 64) := (others => '0');
      Incoming         : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
      Outgoing         : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
      Expected         : constant JSON_Value := Create_Object;
   begin
      Incoming.Add_String
        ("{""kind"":""caddy_config_command"",""attempt_id"":42,"
         & """configuration_version"":1,"
         & """content"":""example.com {\r\n  respond \""Cafe"
         & Combining_Acute
         & " \\ path\""\r\n}\r\n"","
         & """candidate_hash"":"""
         & Candidate_Hash
         & """}");

      declare
         Command : constant Protocol_Message'Class := Decode (Incoming);
      begin
         Command.Encode (Outgoing);
      end;
      Assert (Outgoing.Size = 1, "Expected exactly one Command payload frame");

      Expected.Set_Field ("kind", "caddy_config_command");
      Expected.Set_Field ("attempt_id", Integer'(42));
      Expected.Set_Field ("configuration_version", Integer'(1));
      Expected.Set_Field ("content", Expected_Content);
      Expected.Set_Field ("candidate_hash", Candidate_Hash);
      declare
         Payload : constant String := Outgoing.Pop_String;
         Object  : constant JSON_Value := Read (Payload);
      begin
         Assert (Object.Kind = JSON_Object_Type, "Expected a JSON object");
         Assert
           (not Object.Has_Field ("expected_previous_hash"),
            "First-apply Command must omit expected_previous_hash");
         Assert
           (Object = Expected,
            "Unexpected first-apply Command fields or values: " & Payload);
      end;
   end Test_Caddy_Config_Command_First_Apply;

   procedure Test_Caddy_Config_Result_Outcomes
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use GNATCOLL.JSON;
      use Podmander.Messages;

      Candidate_Hash : constant String (1 .. 64) := (others => 'a');
      Observed_Hash  : constant String (1 .. 64) := (others => 'b');
      Common_Fields  : constant String :=
        "{""kind"":""caddy_config_result"",""attempt_id"":43,"
        & """configuration_version"":2,""candidate_hash"":"""
        & Candidate_Hash
        & """,";

      procedure Check_Result
        (Wire_Fields          : String;
         Outcome              : String;
         Active_Hash          : String := "";
         Failure_Stage        : String := "";
         Has_Empty_Diagnostic : Boolean := False)
      is
         Incoming : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
         Outgoing : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
         Expected : constant JSON_Value := Create_Object;
      begin
         Incoming.Add_String (Common_Fields & Wire_Fields & "}");
         declare
            Result : constant Protocol_Message'Class := Decode (Incoming);
         begin
            Result.Encode (Outgoing);
         end;
         Assert (Outgoing.Size = 1, Outcome & ": expected one payload frame");

         Expected.Set_Field ("kind", "caddy_config_result");
         Expected.Set_Field ("attempt_id", Integer'(43));
         Expected.Set_Field ("configuration_version", Integer'(2));
         Expected.Set_Field ("candidate_hash", Candidate_Hash);
         Expected.Set_Field ("outcome", Outcome);
         if Active_Hash /= "" then
            Expected.Set_Field ("active_hash", Active_Hash);
         end if;
         if Failure_Stage /= "" then
            Expected.Set_Field ("failure_stage", Failure_Stage);
         end if;
         if Has_Empty_Diagnostic then
            Expected.Set_Field ("diagnostic", "");
         end if;

         declare
            Payload : constant String := Outgoing.Pop_String;
            Object  : constant JSON_Value := Read (Payload);
         begin
            Assert
              (Object = Expected,
               Outcome & ": unexpected Result fields or values: " & Payload);
         end;
      end Check_Result;
   begin
      Check_Result
        ("""outcome"":""applied"",""active_hash"":""" & Candidate_Hash & """",
         Outcome     => "applied",
         Active_Hash => Candidate_Hash);
      Check_Result
        ("""outcome"":""failed"",""failure_stage"":""activation"","
         & """active_hash"":"""
         & Observed_Hash
         & """,""diagnostic"":""""",
         Outcome              => "failed",
         Active_Hash          => Observed_Hash,
         Failure_Stage        => "activation",
         Has_Empty_Diagnostic => True);
      Check_Result
        ("""outcome"":""failed"",""failure_stage"":""activation""",
         Outcome       => "failed",
         Failure_Stage => "activation");
      Check_Result
        ("""outcome"":""rollback_failed"",""failure_stage"":""rollback""",
         Outcome       => "rollback_failed",
         Failure_Stage => "rollback");
   end Test_Caddy_Config_Result_Outcomes;

   procedure Test_Decode_Duplicate_Top_Level_Keys
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages;
      use Podmander.Messages.Status_Queries;

      Candidate_Hash : constant String (1 .. 64) := (others => 'a');
      Caddy_Result   : constant String :=
        "{""kind"":""caddy_config_result"",""attempt_id"":43,"
        & """configuration_version"":2,""candidate_hash"":"""
        & Candidate_Hash
        & """,""outcome"":""failed"",""failure_stage"":""activation"","
        & """metadata"":{""source"":""agent"",""source"":""journal""}";

      function Decode_Payload (Payload : String) return Protocol_Message'Class
      is
         Incoming : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
      begin
         Incoming.Add_String (Payload);
         return Decode (Incoming);
      end Decode_Payload;

      function Is_Rejected (Payload : String) return Boolean is
      begin
         declare
            Decoded : constant Protocol_Message'Class :=
              Decode_Payload (Payload);
            pragma Unreferenced (Decoded);
         begin
            return False;
         end;
      exception
         when Decode_Error =>
            return True;
      end Is_Rejected;
   begin
      Assert
        (Decode_Payload
           ("{""kind"":""status"",""source"":""cli"",""source"":""cli""}")
         in Status_Query,
         "Status Query must still accept duplicate non-kind properties");
      Assert
        (Decode_Payload (Caddy_Result & "}") in Caddy_Config_Result_Type'Class,
         "Caddy Result must accept an unknown property with nested duplicates");

      declare
         Legacy_Rejected : constant Boolean :=
           Is_Rejected ("{""kind"":""status"",""kind"":""status""}");
         Caddy_Rejected  : constant Boolean :=
           Is_Rejected
             (Caddy_Result & ",""metadat\u0061"":{""source"":""agent""}}");
      begin
         Assert
           (Legacy_Rejected and Caddy_Rejected,
            (if Legacy_Rejected
             then ""
             else "Status Query accepted duplicate kind. ")
            & (if Caddy_Rejected
               then ""
               else "Caddy Result accepted escape-equivalent metadata keys."));
      end;
   end Test_Decode_Duplicate_Top_Level_Keys;

   procedure Test_Decode_Caddy_Wire_Values
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages;

      Candidate_Hash : constant String (1 .. 64) := (others => 'a');
      Previous_Hash  : constant String (1 .. 64) := (others => 'b');
      Uppercase_Hash : constant String (1 .. 64) := (others => 'A');
      Failures       : Unbounded_String;

      function Command
        (Attempt_Id : String := "1";
         Version    : String := "1";
         Content    : String := ",""content"":""http:// {}""";
         Hash       : String := Candidate_Hash;
         Extra      : String := "") return String
      is ("{""kind"":""caddy_config_command"",""attempt_id"":"
          & Attempt_Id
          & ",""configuration_version"":"
          & Version
          & Content
          & ",""candidate_hash"":"""
          & Hash
          & """"
          & Extra
          & "}");

      function Result (Fields : String) return String
      is ("{""kind"":""caddy_config_result"",""attempt_id"":1,"
          & """configuration_version"":1,""candidate_hash"":"""
          & Candidate_Hash
          & ""","
          & Fields
          & "}");

      procedure Check_Command (Payload : String; Label : String) is
         Incoming : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
      begin
         Incoming.Add_String (Payload);
         Assert
           (Decode (Incoming) in Caddy_Config_Command_Type'Class,
            Label & ": expected a Caddy Config Command");
      end Check_Command;

      procedure Require_Decode_Error (Payload : String; Label : String) is
         Incoming : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
      begin
         Incoming.Add_String (Payload);
         begin
            declare
               Decoded : constant Protocol_Message'Class := Decode (Incoming);
               pragma Unreferenced (Decoded);
            begin
               null;
            end;
         exception
            when Decode_Error =>
               return;

            when Error : others =>
               Append
                 (Failures,
                  Label
                  & ": expected Decode_Error, got "
                  & Ada.Exceptions.Exception_Name (Error)
                  & ASCII.LF);
               return;
         end;

         Append (Failures, Label & ": accepted invalid payload" & ASCII.LF);
      end Require_Decode_Error;
   begin
      Check_Command
        (Command (Attempt_Id => "2147483647"), "first apply with maximum ID");
      Check_Command
        (Command
           (Version => "2147483647",
            Extra   =>
              ",""expected_previous_hash"":""" & Previous_Hash & """"),
         "replacement with maximum version");

      Require_Decode_Error (Command (Attempt_Id => "0"), "zero attempt ID");
      Require_Decode_Error
        (Command (Version => "2147483648"), "version above maximum");
      Require_Decode_Error
        (Command (Attempt_Id => """1"""), "string attempt ID");
      Require_Decode_Error (Command (Attempt_Id => "1.0"), "fractional ID");
      Require_Decode_Error (Command (Attempt_Id => "1e0"), "exponent ID");
      Require_Decode_Error (Command (Content => ""), "missing content");
      Require_Decode_Error
        (Command (Content => ",""content"":false"), "non-string content");
      Require_Decode_Error
        (Command (Extra => ",""expected_previous_hash"":null"),
         "null predecessor");
      Require_Decode_Error
        (Command (Hash => Uppercase_Hash), "uppercase candidate hash");

      Require_Decode_Error
        (Result ("""outcome"":""Failed"",""failure_stage"":""activation"""),
         "wrong outcome case");
      Require_Decode_Error
        (Result
           ("""outcome"":""applied"",""active_hash"":"""
            & Previous_Hash
            & """"),
         "applied with a different active hash");
      Require_Decode_Error
        (Result ("""outcome"":""failed"",""failure_stage"":""rollback"""),
         "failed with rollback stage");
      Require_Decode_Error
        (Result
           ("""outcome"":""rollback_failed"",""failure_stage"":""rollback"","
            & """active_hash"":"""
            & Previous_Hash
            & """"),
         "rollback_failed with active hash");

      Require_Decode_Error ("[]", "non-object payload");
      Require_Decode_Error ("{""kind"":42}", "non-string kind");

      Assert (Length (Failures) = 0, To_String (Failures));
   end Test_Decode_Caddy_Wire_Values;

   procedure Test_Caddy_Diagnostic_Byte_Limit
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use GNATCOLL.JSON;
      use Podmander.Messages;

      Candidate_Hash : constant String (1 .. 64) := (others => 'a');
      Prefix         : constant String (1 .. 4094) := (others => 'x');
      E_Acute        : constant String :=
        Character'Val (16#C3#) & Character'Val (16#A9#);
      Expected       : constant String := Prefix & E_Acute;
      Incoming       : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
      Outgoing       : CZMQ.Messages.Message := CZMQ.Messages.New_Message;

      function Failed_Result (Diagnostic : String) return String
      is ("{""kind"":""caddy_config_result"",""attempt_id"":43,"
          & """configuration_version"":2,""candidate_hash"":"""
          & Candidate_Hash
          & """,""outcome"":""failed"",""failure_stage"":""activation"","
          & """diagnostic"":"""
          & Diagnostic
          & """}");
   begin
      Incoming.Add_String (Failed_Result (Prefix & "\u00e9"));
      declare
         Result : constant Protocol_Message'Class := Decode (Incoming);
      begin
         Assert
           (Result in Caddy_Config_Result_Type'Class,
            "Expected a Caddy Config Result at the diagnostic byte limit");
         Result.Encode (Outgoing);
      end;
      Assert (Outgoing.Size = 1, "Expected exactly one Result payload frame");
      declare
         Object     : constant JSON_Value := Read (Outgoing.Pop_String);
         Diagnostic : constant String := Object.Get ("diagnostic");
      begin
         Assert
           (Diagnostic = Expected,
            "Expected exact preservation of the 4096 diagnostic bytes");
      end;

      declare
         Oversize : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
      begin
         Oversize.Add_String (Failed_Result (Prefix & "x" & E_Acute));
         begin
            declare
               Result : constant Protocol_Message'Class := Decode (Oversize);
               pragma Unreferenced (Result);
            begin
               Assert
                 (False, "Expected Decode_Error for 4097-byte diagnostic");
            end;
         exception
            when Decode_Error =>
               null;
         end;
      end;
   end Test_Caddy_Diagnostic_Byte_Limit;

   procedure Test_Caddy_Framing_And_Dispatch
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use Podmander.Messages;

      type Callback is (Command, Result, Status, Other);
      type Callback_Counts is array (Callback) of Natural;

      package Recording is
         type Handler is
           new Message_Handler
           and Caddy_Config.Command_Handler
           and Caddy_Config.Result_Handler
         with record
            Calls : Callback_Counts := [others => 0];
         end record;

         overriding
         procedure Handle_Caddy_Config_Command
           (H : in out Handler; M : Caddy_Config_Command_Type'Class);
         overriding
         procedure Handle_Caddy_Config_Result
           (H : in out Handler; M : Caddy_Config_Result_Type'Class);
         overriding
         procedure Handle_Status_Query
           (H : in out Handler; M : Status_Query_Type'Class);
         overriding
         procedure Handle_Registration_Request
           (H : in out Handler; M : Registration_Request_Type'Class);
         overriding
         procedure Handle_Heartbeat
           (H : in out Handler; M : Heartbeat_Message_Type'Class);
         overriding
         procedure Handle_Deployment_Command
           (H : in out Handler; M : Deployment_Command_Type'Class);
         overriding
         procedure Handle_Deployment_Result
           (H : in out Handler; M : Deployment_Result_Type'Class);
         overriding
         procedure Handle_Status_Response
           (H : in out Handler; M : Status_Response_Type'Class);
         overriding
         procedure Handle_Stack_Submission
           (H : in out Handler; M : Stack_Submission_Type'Class);
         overriding
         procedure Handle_Stack_Submission_Result
           (H : in out Handler; M : Stack_Submission_Result_Type'Class);
      end Recording;

      package body Recording is
         overriding
         procedure Handle_Caddy_Config_Command
           (H : in out Handler; M : Caddy_Config_Command_Type'Class)
         is
            pragma Unreferenced (M);
         begin
            H.Calls (Command) := H.Calls (Command) + 1;
         end Handle_Caddy_Config_Command;

         overriding
         procedure Handle_Caddy_Config_Result
           (H : in out Handler; M : Caddy_Config_Result_Type'Class)
         is
            pragma Unreferenced (M);
         begin
            H.Calls (Result) := H.Calls (Result) + 1;
         end Handle_Caddy_Config_Result;

         overriding
         procedure Handle_Status_Query
           (H : in out Handler; M : Status_Query_Type'Class)
         is
            pragma Unreferenced (M);
         begin
            H.Calls (Status) := H.Calls (Status) + 1;
         end Handle_Status_Query;

         overriding
         procedure Handle_Registration_Request
           (H : in out Handler; M : Registration_Request_Type'Class)
         is
            pragma Unreferenced (M);
         begin
            H.Calls (Other) := H.Calls (Other) + 1;
         end Handle_Registration_Request;

         overriding
         procedure Handle_Heartbeat
           (H : in out Handler; M : Heartbeat_Message_Type'Class)
         is
            pragma Unreferenced (M);
         begin
            H.Calls (Other) := H.Calls (Other) + 1;
         end Handle_Heartbeat;

         overriding
         procedure Handle_Deployment_Command
           (H : in out Handler; M : Deployment_Command_Type'Class)
         is
            pragma Unreferenced (M);
         begin
            H.Calls (Other) := H.Calls (Other) + 1;
         end Handle_Deployment_Command;

         overriding
         procedure Handle_Deployment_Result
           (H : in out Handler; M : Deployment_Result_Type'Class)
         is
            pragma Unreferenced (M);
         begin
            H.Calls (Other) := H.Calls (Other) + 1;
         end Handle_Deployment_Result;

         overriding
         procedure Handle_Status_Response
           (H : in out Handler; M : Status_Response_Type'Class)
         is
            pragma Unreferenced (M);
         begin
            H.Calls (Other) := H.Calls (Other) + 1;
         end Handle_Status_Response;

         overriding
         procedure Handle_Stack_Submission
           (H : in out Handler; M : Stack_Submission_Type'Class)
         is
            pragma Unreferenced (M);
         begin
            H.Calls (Other) := H.Calls (Other) + 1;
         end Handle_Stack_Submission;

         overriding
         procedure Handle_Stack_Submission_Result
           (H : in out Handler; M : Stack_Submission_Result_Type'Class)
         is
            pragma Unreferenced (M);
         begin
            H.Calls (Other) := H.Calls (Other) + 1;
         end Handle_Stack_Submission_Result;
      end Recording;

      Recorder       : Recording.Handler;
      Candidate_Hash : constant String :=
        "907a78280e5ffc681334932551ce0ebdc54da6021ad102f00bb7b7b8acfaf81c";
      Caddy_Command  : constant String :=
        "{""kind"":""caddy_config_command"",""attempt_id"":1,"
        & """configuration_version"":1,""content"":""http:// {\n}\n"","
        & """candidate_hash"":"""
        & Candidate_Hash
        & """}";
      Caddy_Result   : constant String :=
        "{""kind"":""caddy_config_result"",""attempt_id"":1,"
        & """configuration_version"":1,""outcome"":""applied"","
        & """candidate_hash"":"""
        & Candidate_Hash
        & """,""active_hash"":"""
        & Candidate_Hash
        & """}";

      function Accepted
        (Payload : String; Trailing_Frame : Boolean := False) return Boolean
      is
         Incoming : CZMQ.Messages.Message := CZMQ.Messages.New_Message;
         Decoded  : Boolean := False;
      begin
         Incoming.Add_String (Payload);
         if Trailing_Frame then
            Incoming.Add_String ("{}");
         end if;

         declare
            Message : constant Protocol_Message'Class := Decode (Incoming);
         begin
            Decoded := True;
            Message.Dispatch_To (Recorder);
         end;
         return True;
      exception
         when Decode_Error =>
            Assert (not Decoded, "Decode_Error must occur before dispatch");
            return False;
      end Accepted;
   begin
      Assert (Accepted (Caddy_Command), "Single-frame Caddy Command rejected");
      Assert
        (Recorder.Calls = Callback_Counts'[Command => 1, others => 0],
         "Only the Caddy Command handler should receive a Caddy Command");

      Assert (Accepted (Caddy_Result), "Single-frame Caddy Result rejected");
      Assert
        (Recorder.Calls
         = Callback_Counts'[Command => 1, Result => 1, others => 0],
         "Only the Caddy Result handler should receive a Caddy Result");

      Assert
        (Accepted ("{""kind"":""status""}", Trailing_Frame => True),
         "Legacy Status Query must still accept a trailing payload frame");
      Assert
        (Recorder.Calls = [Command => 1, Result => 1, Status => 1, Other => 0],
         "Legacy Status Query did not reach only the status handler");

      declare
         Command_Accepted : constant Boolean :=
           Accepted (Caddy_Command, Trailing_Frame => True);
         Result_Accepted  : constant Boolean :=
           Accepted (Caddy_Result, Trailing_Frame => True);
      begin
         Assert
           (not Command_Accepted and not Result_Accepted,
            (if Command_Accepted
             then "Caddy Command accepted a second payload frame. "
             else "")
            & (if Result_Accepted
               then "Caddy Result accepted a second payload frame."
               else ""));
      end;
      Assert
        (Recorder.Calls = [Command => 1, Result => 1, Status => 1, Other => 0],
         "Rejected Caddy messages must not reach a handler");
   end Test_Caddy_Framing_And_Dispatch;

   overriding
   procedure Register_Tests (T : in out Message_Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine
        (T,
         Test_Registration_Request_Round_Trip'Access,
         "Registration_Request round-trip encode/decode");
      Register_Routine
        (T,
         Test_Registration_Response_Round_Trip'Access,
         "Registration_Response round-trip encode/decode");
      Register_Routine
        (T,
         Test_Heartbeat_Round_Trip'Access,
         "Heartbeat_Message round-trip encode/decode");
      Register_Routine
        (T,
         Test_Deploy_Command_Round_Trip'Access,
         "Deployment_Command round-trip encode/decode");
      Register_Routine
        (T,
         Test_Deploy_Command_Negative_Catalog_Id'Access,
         "Deployment_Command rejects negative catalog_id");
      Register_Routine
        (T,
         Test_Caddy_Config_Command_First_Apply'Access,
         "Caddy_Config_Command preserves first-apply payload");
      Register_Routine
        (T,
         Test_Caddy_Config_Result_Outcomes'Access,
         "Caddy_Config_Result preserves outcome payloads");
      Register_Routine
        (T,
         Test_Decode_Duplicate_Top_Level_Keys'Access,
         "Decode rejects duplicate top-level protocol keys");
      Register_Routine
        (T,
         Test_Decode_Caddy_Wire_Values'Access,
         "Decode validates Caddy wire values");
      Register_Routine
        (T,
         Test_Caddy_Diagnostic_Byte_Limit'Access,
         "Caddy Result enforces diagnostic byte limit");
      Register_Routine
        (T,
         Test_Caddy_Framing_And_Dispatch'Access,
         "Caddy single-frame typed dispatch");
      Register_Routine
        (T,
         Test_Deploy_Result_Ok_Round_Trip'Access,
         "Deployment_Result (success) round-trip encode/decode");
      Register_Routine
        (T,
         Test_Deploy_Result_Negative_Catalog_Id'Access,
         "Deployment_Result rejects negative catalog_id");
      Register_Routine
        (T,
         Test_Deploy_Result_Failed_Round_Trip'Access,
         "Deployment_Result (failure) round-trip encode/decode");
      Register_Routine
        (T,
         Test_Deploy_Result_Unavailable_Round_Trip'Access,
         "Deployment_Result (unavailable) round-trip encode/decode");
      Register_Routine
        (T,
         Test_Status_Query_Round_Trip'Access,
         "Status_Query round-trip encode/decode");
      Register_Routine
        (T,
         Test_Status_Response_Ok_Round_Trip'Access,
         "Status_Response round-trip encode/decode");
      Register_Routine
        (T,
         Test_Status_Response_Failed_Round_Trip'Access,
         "Status_Response (failure) round-trip encode/decode");
      Register_Routine
        (T,
         Test_Stack_Submission_Round_Trip'Access,
         "Stack_Submission round-trip encode/decode");
      Register_Routine
        (T,
         Test_Stack_Submission_Result_Success_Round_Trip'Access,
         "Stack_Submission_Result (success) round-trip encode/decode");
      Register_Routine
        (T,
         Test_Stack_Submission_Result_Failure_Round_Trip'Access,
         "Stack_Submission_Result (failure) round-trip encode/decode");
      Register_Routine
        (T,
         Test_Stack_Submission_Result_Invalid_Success'Access,
         "Stack_Submission_Result with invalid success field raises Decode_Error");
      Register_Routine
        (T,
         Test_Result_Code_Round_Trip'Access,
         "Result_Code round-trip encode/decode");
      Register_Routine
        (T,
         Test_Decode_Code_Unknown'Access,
         "Decode_Code raises Decode_Error for unknown string");
      Register_Routine
        (T,
         Test_Decode_Unknown_Kind'Access,
         "Decode of unknown message kind raises Decode_Error");
      Register_Routine
        (T,
         Test_Decode_Malformed_JSON'Access,
         "Decode of malformed JSON raises Decode_Error");
      Register_Routine
        (T,
         Test_Register_Duplicate_Kind'Access,
         "Registering an existing kind raises Already_Registered");
      -- JSON_Utils tests
      Register_Routine (T, Test_Get_Kind'Access, "Get_Kind returns set value");
      Register_Routine
        (T,
         Test_Get_Kind_Missing'Access,
         "Get_Kind raises Decode_Error for missing field");
      Register_Routine
        (T,
         Test_Set_Kind_And_Get_Kind'Access,
         "Set_Kind then Get_Kind round-trip");
      Register_Routine
        (T,
         Test_Get_Field_String'Access,
         "Get_Field (String) returns set value");
      Register_Routine
        (T,
         Test_Get_Field_String_Missing'Access,
         "Get_Field (String) raises Decode_Error for missing field");
      Register_Routine
        (T,
         Test_Get_Field_Integer'Access,
         "Get_Field (Integer) returns set value");
      Register_Routine
        (T,
         Test_Get_Field_Integer_Missing'Access,
         "Get_Field (Integer) raises Decode_Error for missing field");
      Register_Routine
        (T,
         Test_Get_Field_Time'Access,
         "Get_Field (Time) returns value within 1 second");
      Register_Routine
        (T,
         Test_Get_Field_Time_Missing'Access,
         "Get_Field (Time) raises Decode_Error for missing field");
      Register_Routine
        (T,
         Test_Set_Field_String'Access,
         "Set_Field (String) stores value via GNATCOLL");
      Register_Routine
        (T,
         Test_Set_Field_Integer'Access,
         "Set_Field (Integer) stores value via GNATCOLL");
      Register_Routine
        (T,
         Test_Set_Field_Time'Access,
         "Set_Field (Time) stores string field via GNATCOLL");
      Register_Routine
        (T,
         Test_Result_Code_Round_Trip_JSON'Access,
         "Result_Code JSON encode/decode round-trip");
      Register_Routine
        (T,
         Test_Decode_Code_Unknown_JSON'Access,
         "JSON_Utils.Decode_Code raises Decode_Error for unknown code");
   end Register_Tests;

   -- Suite setup
   Result : aliased AUnit.Test_Suites.Test_Suite;
   TC     : aliased Message_Test;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
   begin
      AUnit.Test_Suites.Add_Test (Result'Access, TC'Access);
      return Result'Access;
   end Suite;

end Podmander.Messages_Tests;
