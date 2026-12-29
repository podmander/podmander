--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with CZMQ.Messages;
with GNATCOLL.JSON;

package Podmander.Messages is

   -- Child package bodies that call Register during elaboration MUST
   -- include pragma Elaborate(Podmander.Messages) to ensure the decoder
   -- registry is initialized before their begin blocks execute.

   Decode_Error       : exception;
   Already_Registered : exception;

   subtype Catalog_Id_Type is Natural;
   Legacy_Catalog_Id : constant Catalog_Id_Type := 0;
   --  Deployment messages use 0 only for legacy deploy results that predate
   --  service-catalog tracking. Persisted catalog rows use positive IDs.

   -- Message kind discriminator strings used as the JSON "kind" field
   Registration_Request_Kind    : constant String := "registration";
   Registration_Response_Kind   : constant String := "registered";
   Heartbeat_Kind               : constant String := "heartbeat";
   Deployment_Kind              : constant String := "deployment";
   Deployment_Ack_Kind          : constant String := "deployment_ack";
   Status_Kind                  : constant String := "status";
   Status_Ack_Kind              : constant String := "status_ack";
   Stack_Submission_Kind        : constant String := "stack_submission";
   Stack_Submission_Result_Kind : constant String := "stack_submission_ack";

   -- Base interface for all protocol messages
   type Protocol_Message is interface;

   -- Forward declaration so Dispatch_To can reference Message_Handler.
   type Message_Handler is limited interface;

   procedure Encode
     (Self : Protocol_Message; Msg : in out CZMQ.Messages.Message)
   is abstract;

   -- Route this message to the matching Handle_* method on a handler.
   -- The message itself never contains handling logic.
   procedure Dispatch_To
     (Self : Protocol_Message; H : in out Message_Handler'Class)
   is abstract;

   -- Abstract type anchors. Concrete message types live in child packages
   -- (Podmander.Messages.Registration_Requests, .Registration_Responses,
   -- .Heartbeats) and derive from these. Anchors exist so Message_Handler
   -- primitives can name each message category without depending on any
   -- child package, keeping the parent closed.
   type Registration_Request_Type is abstract new Protocol_Message
   with null record;
   type Registration_Response_Type is abstract new Protocol_Message
   with null record;
   type Heartbeat_Message_Type is abstract new Protocol_Message
   with null record;
   type Deployment_Command_Type is abstract new Protocol_Message
   with null record;
   type Deployment_Result_Type is abstract new Protocol_Message
   with null record;
   type Status_Query_Type is abstract new Protocol_Message with null record;
   type Status_Response_Type is abstract new Protocol_Message with null record;
   type Stack_Submission_Type is abstract new Protocol_Message
   with null record;
   type Stack_Submission_Result_Type is abstract new Protocol_Message
   with null record;

   -- Legacy handler operations. Message families can define their own
   -- handler interfaces without extending this list.
   procedure Handle_Registration_Request
     (H : in out Message_Handler; M : Registration_Request_Type'Class)
   is abstract;

   procedure Handle_Heartbeat
     (H : in out Message_Handler; M : Heartbeat_Message_Type'Class)
   is abstract;

   procedure Handle_Deployment_Command
     (H : in out Message_Handler; M : Deployment_Command_Type'Class)
   is abstract;

   procedure Handle_Deployment_Result
     (H : in out Message_Handler; M : Deployment_Result_Type'Class)
   is abstract;

   procedure Handle_Status_Query
     (H : in out Message_Handler; M : Status_Query_Type'Class)
   is abstract;

   procedure Handle_Status_Response
     (H : in out Message_Handler; M : Status_Response_Type'Class)
   is abstract;

   procedure Handle_Stack_Submission
     (H : in out Message_Handler; M : Stack_Submission_Type'Class)
   is abstract;

   procedure Handle_Stack_Submission_Result
     (H : in out Message_Handler; M : Stack_Submission_Result_Type'Class)
   is abstract;

   -- Decoder registry: each concrete message type registers a decoder
   -- keyed by its kind string at child-package elaboration.
   type Decoder_Access is
     access function
       (Obj : GNATCOLL.JSON.JSON_Value) return Protocol_Message'Class;

   type Frame_Policy is (Allow_Trailing_Frames, Single_Frame);
   type Key_Policy is (Unique_Kind, Unique_Top_Level_Keys);

   type Decode_Policy is record
      Frames : Frame_Policy := Allow_Trailing_Frames;
      Keys   : Key_Policy := Unique_Kind;
   end record;

   procedure Register
     (Kind    : String;
      Decoder : Decoder_Access;
      Policy  : Decode_Policy := (others => <>));

   -- Decode a CZMQ message into the appropriate protocol message.
   -- Parses the first payload frame as a JSON object and routes by its
   -- unique "kind" field, enforcing the registered decoder's policy.
   function Decode
     (Msg : in out CZMQ.Messages.Message) return Protocol_Message'Class;

private

   function Integer_Field
     (Obj     : GNATCOLL.JSON.JSON_Value;
      Field   : String;
      Minimum : Long_Long_Integer := Long_Long_Integer'First;
      Maximum : Long_Long_Integer := Long_Long_Integer'Last)
      return Long_Long_Integer;
   --  Read a required integer within the bounds set by the message type.

end Podmander.Messages;
