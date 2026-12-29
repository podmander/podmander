--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with GNATCOLL.JSON;
with Podmander.Messages.JSON_Utils;

pragma Elaborate (Podmander.Messages);

package body Podmander.Messages.Caddy_Config.Commands is

   overriding
   procedure Encode
     (Self : Caddy_Config_Command; Msg : in out CZMQ.Messages.Message)
   is
      use Ada.Strings.Unbounded;

      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      JSON_Utils.Set_Kind (Obj, Caddy_Config_Command_Kind);
      Set_Correlation
        (Obj                   => Obj,
         Attempt_Id            => Self.Attempt_Id,
         Configuration_Version => Self.Configuration_Version,
         Candidate_Hash        => Self.Candidate_Hash);
      Obj.Set_Field ("content", To_String (Self.Content));
      if Self.Expected_Previous_Hash.Present then
         Obj.Set_Field
           ("expected_previous_hash",
            String (Self.Expected_Previous_Hash.Value));
      end if;
      Msg.Add_String (GNATCOLL.JSON.Write (Obj));
   end Encode;

   overriding
   procedure Dispatch_To
     (Self : Caddy_Config_Command; H : in out Message_Handler'Class) is
   begin
      if H in Command_Handler'Class then
         Command_Handler'Class (H).Handle_Caddy_Config_Command (Self);
      end if;
   end Dispatch_To;

   function Decode_Impl
     (Obj : GNATCOLL.JSON.JSON_Value) return Protocol_Message'Class
   is
      use Ada.Strings.Unbounded;

      Content       : constant String := JSON_Utils.Get_Field (Obj, "content");
      Previous_Hash : constant Hash_Option :=
        Optional_Hash_Field (Obj, "expected_previous_hash");
   begin
      return
        Caddy_Config_Command'
          (Attempt_Id             => Id_Field (Obj, "attempt_id"),
           Configuration_Version  =>
             Configuration_Version_Type
               (Id_Field (Obj, "configuration_version")),
           Content                => To_Unbounded_String (Content),
           Candidate_Hash         => Hash_Field (Obj, "candidate_hash"),
           Expected_Previous_Hash => Previous_Hash);
   end Decode_Impl;

begin
   Register
     (Kind    => Caddy_Config_Command_Kind,
      Decoder => Decode_Impl'Access,
      Policy  => Config_Payload_Policy);
end Podmander.Messages.Caddy_Config.Commands;
