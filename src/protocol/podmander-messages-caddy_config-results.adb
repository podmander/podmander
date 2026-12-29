--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with GNATCOLL.JSON;
with Podmander.Messages.JSON_Utils;

pragma Elaborate (Podmander.Messages);

package body Podmander.Messages.Caddy_Config.Results is

   Max_Diagnostic_Bytes : constant := 4_096;
   Diagnostic_Too_Long  : constant String :=
     "Caddy diagnostic exceeds 4096 bytes";

   function Wire_Value (Outcome : Outcome_Type) return String
   is (case Outcome is
         when Applied         => "applied",
         when Failed          => "failed",
         when Rollback_Failed => "rollback_failed");

   function Wire_Value (Stage : Failure_Stage_Type) return String
   is (case Stage is
         when Hash_Mismatch     => "hash_mismatch",
         when Stale_Predecessor => "stale_predecessor",
         when Validation        => "validation",
         when Replacement       => "replacement",
         when Activation        => "activation",
         when Health_Check      => "health_check",
         when Rollback          => "rollback");

   function Outcome_Field (Obj : GNATCOLL.JSON.JSON_Value) return Outcome_Type
   is
      Value : constant String := JSON_Utils.Get_Field (Obj, "outcome");
   begin
      for Outcome in Outcome_Type loop
         if Value = Wire_Value (Outcome) then
            return Outcome;
         end if;
      end loop;
      raise Decode_Error with "unknown Caddy Result outcome";
   end Outcome_Field;

   function Failure_Stage_Field
     (Obj : GNATCOLL.JSON.JSON_Value) return Failure_Stage_Option is
   begin
      if not Obj.Has_Field ("failure_stage") then
         return (Present => False);
      end if;

      declare
         Value : constant String :=
           JSON_Utils.Get_Field (Obj, "failure_stage");
      begin
         for Stage in Failure_Stage_Type loop
            if Value = Wire_Value (Stage) then
               return (Present => True, Value => Stage);
            end if;
         end loop;
      end;
      raise Decode_Error with "unknown Caddy Result failure stage";
   end Failure_Stage_Field;

   function Diagnostic_Field
     (Obj : GNATCOLL.JSON.JSON_Value) return Diagnostic_Option
   is
      use Ada.Strings.Unbounded;
   begin
      if Obj.Has_Field ("diagnostic") then
         declare
            Value : constant String :=
              JSON_Utils.Get_Field (Obj, "diagnostic");
         begin
            if Value'Length > Max_Diagnostic_Bytes then
               raise Decode_Error with Diagnostic_Too_Long;
            end if;
            return (Present => True, Value => To_Unbounded_String (Value));
         end;
      end if;
      return (Present => False);
   end Diagnostic_Field;

   function Valid_Outcome_Fields (Self : Caddy_Config_Result) return Boolean
   is (case Self.Outcome is
         when Applied         =>
           Self.Active_Hash.Present
           and then Self.Active_Hash.Value = Self.Candidate_Hash
           and then not Self.Failure_Stage.Present
           and then not Self.Diagnostic.Present,
         when Failed          =>
           Self.Failure_Stage.Present
           and then Self.Failure_Stage.Value /= Rollback,
         when Rollback_Failed =>
           not Self.Active_Hash.Present
           and then Self.Failure_Stage.Present
           and then Self.Failure_Stage.Value = Rollback);

   overriding
   procedure Encode
     (Self : Caddy_Config_Result; Msg : in out CZMQ.Messages.Message)
   is
      use Ada.Strings.Unbounded;

      Obj : constant GNATCOLL.JSON.JSON_Value := GNATCOLL.JSON.Create_Object;
   begin
      if not Valid_Outcome_Fields (Self) then
         raise Constraint_Error
           with "inconsistent Caddy Result outcome fields";
      end if;
      JSON_Utils.Set_Kind (Obj, Caddy_Config_Result_Kind);
      Set_Correlation
        (Obj                   => Obj,
         Attempt_Id            => Self.Attempt_Id,
         Configuration_Version => Self.Configuration_Version,
         Candidate_Hash        => Self.Candidate_Hash);
      Obj.Set_Field ("outcome", Wire_Value (Self.Outcome));
      if Self.Active_Hash.Present then
         Obj.Set_Field ("active_hash", String (Self.Active_Hash.Value));
      end if;
      if Self.Failure_Stage.Present then
         Obj.Set_Field
           ("failure_stage", Wire_Value (Self.Failure_Stage.Value));
      end if;
      if Self.Diagnostic.Present then
         declare
            Diagnostic : constant String := To_String (Self.Diagnostic.Value);
         begin
            if Diagnostic'Length > Max_Diagnostic_Bytes then
               raise Constraint_Error with Diagnostic_Too_Long;
            end if;
            Obj.Set_Field ("diagnostic", Diagnostic);
         end;
      end if;
      Msg.Add_String (GNATCOLL.JSON.Write (Obj));
   end Encode;

   overriding
   procedure Dispatch_To
     (Self : Caddy_Config_Result; H : in out Message_Handler'Class) is
   begin
      if H in Result_Handler'Class then
         Result_Handler'Class (H).Handle_Caddy_Config_Result (Self);
      end if;
   end Dispatch_To;

   function Decode_Impl
     (Obj : GNATCOLL.JSON.JSON_Value) return Protocol_Message'Class
   is
      Result : constant Caddy_Config_Result :=
        (Attempt_Id            => Id_Field (Obj, "attempt_id"),
         Configuration_Version =>
           Configuration_Version_Type
             (Id_Field (Obj, "configuration_version")),
         Candidate_Hash        => Hash_Field (Obj, "candidate_hash"),
         Outcome               => Outcome_Field (Obj),
         Active_Hash           => Optional_Hash_Field (Obj, "active_hash"),
         Failure_Stage         => Failure_Stage_Field (Obj),
         Diagnostic            => Diagnostic_Field (Obj));
   begin
      if not Valid_Outcome_Fields (Result) then
         raise Decode_Error with "inconsistent Caddy Result outcome fields";
      end if;
      return Result;
   end Decode_Impl;

begin
   Register
     (Kind    => Caddy_Config_Result_Kind,
      Decoder => Decode_Impl'Access,
      Policy  => Config_Payload_Policy);
end Podmander.Messages.Caddy_Config.Results;
