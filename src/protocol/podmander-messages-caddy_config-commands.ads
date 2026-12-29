--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Strings.Unbounded;
with CZMQ.Messages;

package Podmander.Messages.Caddy_Config.Commands is

   type Caddy_Config_Command is new Caddy_Config_Command_Type with record
      Attempt_Id             : Attempt_Id_Type;
      Configuration_Version  : Configuration_Version_Type;
      Content                : Ada.Strings.Unbounded.Unbounded_String;
      Candidate_Hash         : Content_Hash;
      Expected_Previous_Hash : Hash_Option;
   end record;

   overriding
   procedure Encode
     (Self : Caddy_Config_Command; Msg : in out CZMQ.Messages.Message);

   overriding
   procedure Dispatch_To
     (Self : Caddy_Config_Command; H : in out Message_Handler'Class);

end Podmander.Messages.Caddy_Config.Commands;
