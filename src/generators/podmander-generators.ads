--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

package Podmander.Generators is
   pragma Pure (Podmander.Generators);

   type Generator is abstract tagged limited private;

   function Render (Self : Generator) return String is abstract;

private

   type Generator is abstract tagged limited null record;

   IPV4_LOOPBACK : constant String := "127.0.0.1";

   function Port_Text (Port : Positive) return String;

end Podmander.Generators;
