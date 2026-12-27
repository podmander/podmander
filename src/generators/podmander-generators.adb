--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

package body Podmander.Generators is

   function Port_Text (Port : Positive) return String is
      Image : constant String := Positive'Image (Port);
   begin
      return Image (Image'First + 1 .. Image'Last);
   end Port_Text;

end Podmander.Generators;
