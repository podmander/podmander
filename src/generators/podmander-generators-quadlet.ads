--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Podmander.Config;

package Podmander.Generators.Quadlet is

   use Podmander.Config;

   type Quadlet_Generator (<>) is new Generator with private;

   function Bind (Service : Service_Definition) return Quadlet_Generator;
   --  Capture the Service_Definition as a snapshot.

   overriding
   function Render (Self : Quadlet_Generator) return String;

   -- Render a Service_Definition as a Quadlet .container file string.
   -- Generates [Unit], [Container], and [Install] sections.
   function Render (Service : Service_Definition) return String;

   -- Write a rendered Quadlet .container file to disk.
   -- Creates Output_Dir if it does not exist.
   procedure Write_File
     (Service      : Service_Definition;
      Output_Dir   : String;
      Service_Name : String);

private

   type Quadlet_Generator is new Generator with record
      Service : Service_Definition;
   end record;

end Podmander.Generators.Quadlet;
