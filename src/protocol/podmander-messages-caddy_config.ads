--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with GNATCOLL.JSON;
with Podmander.Optional;

package Podmander.Messages.Caddy_Config is

   type Attempt_Id_Type is range 1 .. 2_147_483_647;
   type Configuration_Version_Type is new Attempt_Id_Type;
   type Content_Hash is new String (1 .. 64);

   package Hash_Options is new Podmander.Optional (Content_Hash);
   subtype Hash_Option is Hash_Options.Option;

private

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
