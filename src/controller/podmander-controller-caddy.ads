--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Calendar;
with Ada.Strings.Unbounded;
with Podmander.Optional;
with Podmander.Types;

package Podmander.Controller.Caddy is

   type Component_Availability is (Unavailable, Available);
   type Delivery_Safety is (Ready, Frozen);
   type Version_Number is new Positive;

   package Configuration_Version_Options is new Optional (Version_Number);
   type Configuration_Version_Option is
     new Configuration_Version_Options.Option;

   type Caddy_Component is record
      Node_Id              : Podmander.Types.Node_Id_Type;
      Availability         : Component_Availability;
      Safety               : Delivery_Safety;
      Desired_Version      : Configuration_Version_Option;
      Known_Active_Version : Configuration_Version_Option;
   end record;

   subtype Content_Hash is String (1 .. 64);
   type Configuration_Source is (Reconcile);

   type Configuration_Version is record
      Node_Id          : Podmander.Types.Node_Id_Type;
      Number           : Version_Number;
      Content          : Ada.Strings.Unbounded.Unbounded_String;
      Hash             : Content_Hash;
      Source           : Configuration_Source;
      Previous_Version : Configuration_Version_Option;
   end record;

   type Attempt_Id is new Positive;
   type Attempt_State is
     (Prepared, Sent, Applied, Failed, Unknown, Rollback_Failed);
   subtype Attempt_Outcome is Attempt_State range Applied .. Rollback_Failed;
   type Failure_Stage is
     (Hash_Mismatch,
      Stale_Predecessor,
      Validation,
      Replacement,
      Reload,
      Health_Check,
      Rollback,
      Delivery);

   package Hash_Options is new Optional (Content_Hash);
   type Hash_Option is new Hash_Options.Option;

   package Time_Options is new Optional (Ada.Calendar.Time);
   type Time_Option is new Time_Options.Option;

   package Failure_Stage_Options is new Optional (Failure_Stage);
   type Failure_Stage_Option is new Failure_Stage_Options.Option;

   package Diagnostic_Options is new
     Optional (Ada.Strings.Unbounded.Unbounded_String);
   type Diagnostic_Option is new Diagnostic_Options.Option;

   type Caddy_Apply_Attempt is record
      Id                     : Attempt_Id;
      Node_Id                : Podmander.Types.Node_Id_Type;
      Version                : Version_Number;
      Expected_Previous_Hash : Hash_Option;
      State                  : Attempt_State;
      Sent_At                : Time_Option;
      Deadline               : Time_Option;
      Active_Hash            : Hash_Option;
      Stage                  : Failure_Stage_Option;
      Diagnostic             : Diagnostic_Option;
   end record;

end Podmander.Controller.Caddy;
