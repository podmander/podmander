--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Calendar;
with Ada.Containers.Vectors;
with Podmander.Controller.Caddy;
with Podmander.Types;

package Podmander.Controller.Repository.Caddy is

   use type Podmander.Types.Node_Id_Type;

   package Node_Id_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Podmander.Types.Node_Id_Type);

   type Caddy_Repository (<>) is new Repository with private;

   function Bind
     (Connection : aliased in out Database.DB_Handle) return Caddy_Repository;
   --  The connection must outlive the repository.

   function Ensure_Component
     (Self : Caddy_Repository; Node_Id : Podmander.Types.Node_Id_Type)
      return Podmander.Controller.Caddy.Caddy_Component;
   --  Initialize the component for an existing Node, or return it unchanged.

   procedure Ensure_Ingress_Components (Self : Caddy_Repository);
   --  Initialize missing Components for Nodes assigned a Service with Ingress
   --  in its current or target Version.

   function Component_Nodes
     (Self : Caddy_Repository) return Node_Id_Vectors.Vector;
   --  Return all existing Component Node IDs, including those without routes.

   function Load_Component
     (Self : Caddy_Repository; Node_Id : Podmander.Types.Node_Id_Type)
      return Podmander.Controller.Caddy.Caddy_Component;
   --  Raise Database_Error with Not_Found when the component does not exist.

   function Append_Version
     (Self             : Caddy_Repository;
      Node_Id          : Podmander.Types.Node_Id_Type;
      Content          : String;
      Hash             : Podmander.Controller.Caddy.Content_Hash;
      Previous_Version :
        Podmander.Controller.Caddy.Configuration_Version_Option :=
          (Present => False)) return Podmander.Controller.Caddy.Version_Number;
   --  Append a reconcile Version without moving either Component reference.

   function Load_Version
     (Self    : Caddy_Repository;
      Node_Id : Podmander.Types.Node_Id_Type;
      Number  : Podmander.Controller.Caddy.Version_Number)
      return Podmander.Controller.Caddy.Configuration_Version;
   --  Raise Database_Error with Not_Found for an absent scoped Version.

   function Latest_Version
     (Self : Caddy_Repository; Node_Id : Podmander.Types.Node_Id_Type)
      return Podmander.Controller.Caddy.Configuration_Version_Option;
   --  Return the highest stored Version number, independent of both pointers.

   procedure Set_Availability
     (Self         : Caddy_Repository;
      Node_Id      : Podmander.Types.Node_Id_Type;
      Availability : Podmander.Controller.Caddy.Component_Availability);

   procedure Set_Safety
     (Self    : Caddy_Repository;
      Node_Id : Podmander.Types.Node_Id_Type;
      Safety  : Podmander.Controller.Caddy.Delivery_Safety);

   procedure Set_Desired_Version
     (Self    : Caddy_Repository;
      Node_Id : Podmander.Types.Node_Id_Type;
      Version : Podmander.Controller.Caddy.Configuration_Version_Option);

   procedure Set_Known_Active_Version
     (Self    : Caddy_Repository;
      Node_Id : Podmander.Types.Node_Id_Type;
      Version : Podmander.Controller.Caddy.Configuration_Version_Option);

   function Prepare_Attempt
     (Self                   : Caddy_Repository;
      Node_Id                : Podmander.Types.Node_Id_Type;
      Version                : Podmander.Controller.Caddy.Version_Number;
      Expected_Previous_Hash : Podmander.Controller.Caddy.Hash_Option :=
        (Present => False)) return Podmander.Controller.Caddy.Attempt_Id;
   --  Allocate a durable Attempt ID and record the Prepared state.

   function Load_Attempt
     (Self : Caddy_Repository; Id : Podmander.Controller.Caddy.Attempt_Id)
      return Podmander.Controller.Caddy.Caddy_Apply_Attempt;
   --  Raise Database_Error with Not_Found for an absent Attempt.

   procedure Record_Send
     (Self     : Caddy_Repository;
      Id       : Podmander.Controller.Caddy.Attempt_Id;
      Sent_At  : Ada.Calendar.Time;
      Deadline : Ada.Calendar.Time);
   --  Record Sent with the caller-supplied timestamps.

   procedure Record_Outcome
     (Self        : Caddy_Repository;
      Id          : Podmander.Controller.Caddy.Attempt_Id;
      Outcome     : Podmander.Controller.Caddy.Attempt_Outcome;
      Active_Hash : Podmander.Controller.Caddy.Hash_Option :=
        (Present => False);
      Stage       : Podmander.Controller.Caddy.Failure_Stage_Option :=
        (Present => False);
      Diagnostic  : Podmander.Controller.Caddy.Diagnostic_Option :=
        (Present => False));
   --  Record the outcome and its evidence without changing the send facts.

private

   type Caddy_Repository (Connection : not null access Database.DB_Handle) is
     new Repository (Connection)
   with null record;

end Podmander.Controller.Repository.Caddy;
