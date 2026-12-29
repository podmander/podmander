--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with GNATCOLL.JSON;
with Podmander.Optional;

package Podmander.Messages.Caddy_Config is

   Caddy_Config_Command_Kind : constant String := "caddy_config_command";
   Caddy_Config_Result_Kind  : constant String := "caddy_config_result";

   type Caddy_Config_Command_Type is abstract new Protocol_Message
   with null record;
   type Caddy_Config_Result_Type is abstract new Protocol_Message
   with null record;

   type Command_Handler is limited interface and Message_Handler;

   procedure Handle_Caddy_Config_Command
     (H : in out Command_Handler; M : Caddy_Config_Command_Type'Class)
   is abstract;

   type Result_Handler is limited interface and Message_Handler;

   procedure Handle_Caddy_Config_Result
     (H : in out Result_Handler; M : Caddy_Config_Result_Type'Class)
   is abstract;

   type Attempt_Id_Type is range 1 .. 2_147_483_647;
   type Configuration_Version_Type is new Attempt_Id_Type;
   type Content_Hash is new String (1 .. 64);

   package Hash_Options is new Podmander.Optional (Content_Hash);
   subtype Hash_Option is Hash_Options.Option;

private

   Config_Payload_Policy : constant Decode_Policy :=
     (Frames => Single_Frame, Keys => Unique_Top_Level_Keys);

   function Id_Field
     (Obj : GNATCOLL.JSON.JSON_Value; Field : String) return Attempt_Id_Type;

   function Hash_Field
     (Obj : GNATCOLL.JSON.JSON_Value; Field : String) return Content_Hash;

   function Optional_Hash_Field
     (Obj : GNATCOLL.JSON.JSON_Value; Field : String) return Hash_Option;

   procedure Set_Correlation
     (Obj                   : GNATCOLL.JSON.JSON_Value;
      Attempt_Id            : Attempt_Id_Type;
      Configuration_Version : Configuration_Version_Type;
      Candidate_Hash        : Content_Hash);

end Podmander.Messages.Caddy_Config;
