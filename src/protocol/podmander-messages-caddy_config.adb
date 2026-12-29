--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Podmander.Messages.JSON_Utils;

package body Podmander.Messages.Caddy_Config is

   function Id_Field
     (Obj : GNATCOLL.JSON.JSON_Value; Field : String) return Attempt_Id_Type
   is (Attempt_Id_Type
         (Integer_Field
            (Obj     => Obj,
             Field   => Field,
             Minimum => Long_Long_Integer (Attempt_Id_Type'First),
             Maximum => Long_Long_Integer (Attempt_Id_Type'Last))));

   function Hash_Field
     (Obj : GNATCOLL.JSON.JSON_Value; Field : String) return Content_Hash
   is
      Value : constant String := JSON_Utils.Get_Field (Obj, Field);
   begin
      if Value'Length /= Content_Hash'Length
        or else (for some C of Value => C not in '0' .. '9' | 'a' .. 'f')
      then
         raise Decode_Error with "field '" & Field & "' is not a valid hash";
      end if;
      return Content_Hash (Value);
   end Hash_Field;

   function Optional_Hash_Field
     (Obj : GNATCOLL.JSON.JSON_Value; Field : String) return Hash_Option is
   begin
      if Obj.Has_Field (Field) then
         return (Present => True, Value => Hash_Field (Obj, Field));
      end if;
      return (Present => False);
   end Optional_Hash_Field;

   procedure Set_Correlation
     (Obj                   : GNATCOLL.JSON.JSON_Value;
      Attempt_Id            : Attempt_Id_Type;
      Configuration_Version : Configuration_Version_Type;
      Candidate_Hash        : Content_Hash) is
   begin
      Obj.Set_Field ("attempt_id", Integer (Attempt_Id));
      Obj.Set_Field ("configuration_version", Integer (Configuration_Version));
      Obj.Set_Field ("candidate_hash", String (Candidate_Hash));
   end Set_Correlation;

end Podmander.Messages.Caddy_Config;
