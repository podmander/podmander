--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Strings.Unbounded;
with Podmander.Config;

package Podmander.Generators.Caddy is

   -- Render a single ingress route as a Caddyfile string.
   function Render
     (Host : String; Port : Podmander.Config.Port_Number) return String;

   type Route is record
      Host : Ada.Strings.Unbounded.Unbounded_String;
      Port : Podmander.Config.Port_Number;
   end record;

   type Route_Array is array (Positive range <>) of Route;

   type Caddy_Generator (<>) is new Generator with private;

   function Bind (Routes : Route_Array) return Caddy_Generator;
   --  Capture one Node's routes as a snapshot.

   overriding
   function Render (Self : Caddy_Generator) return String;

   function Render (Routes : Route_Array) return String;
   --  Render a complete Caddyfile. Routes use distinct, normalized hostnames
   --  and published host ports; the caller need not sort them.

private

   type Caddy_Generator (Route_Count : Natural) is new Generator with record
      Routes : Route_Array (1 .. Route_Count);
   end record;

end Podmander.Generators.Caddy;
