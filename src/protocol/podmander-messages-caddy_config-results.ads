--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Strings.Unbounded;
with CZMQ.Messages;
with Podmander.Optional;

package Podmander.Messages.Caddy_Config.Results is

   type Outcome_Type is (Applied, Failed, Rollback_Failed);
   type Failure_Stage_Type is
     (Hash_Mismatch,
      Stale_Predecessor,
      Validation,
      Replacement,
      Activation,
      Health_Check,
      Rollback);

   package Failure_Stage_Options is new
     Podmander.Optional (Failure_Stage_Type);
   subtype Failure_Stage_Option is Failure_Stage_Options.Option;

   package Diagnostic_Options is new
     Podmander.Optional (Ada.Strings.Unbounded.Unbounded_String);
   subtype Diagnostic_Option is Diagnostic_Options.Option;

   type Caddy_Config_Result is new Caddy_Config_Result_Type with record
      Attempt_Id            : Attempt_Id_Type;
      Configuration_Version : Configuration_Version_Type;
      Candidate_Hash        : Content_Hash;
      Outcome               : Outcome_Type;
      Active_Hash           : Hash_Option;
      Failure_Stage         : Failure_Stage_Option;
      Diagnostic            : Diagnostic_Option;
   end record;

   overriding
   procedure Encode
     (Self : Caddy_Config_Result; Msg : in out CZMQ.Messages.Message);

   overriding
   procedure Dispatch_To
     (Self : Caddy_Config_Result; H : in out Message_Handler'Class);

end Podmander.Messages.Caddy_Config.Results;
