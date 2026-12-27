--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Containers.Generic_Array_Sort;

package body Podmander.Generators.Caddy is

   ------------
   -- Render  --
   ------------

   function Render
     (Host : String; Port : Podmander.Config.Port_Number) return String
   is
      Port_Text : constant String := Podmander.Config.Port_Number'Image (Port);
   begin
      return Host & " {" & ASCII.LF
        & "    reverse_proxy 127.0.0.1:"
        & Port_Text (Port_Text'First + 1 .. Port_Text'Last)
        & ASCII.LF
        & "}" & ASCII.LF;
   end Render;

   function Render (Routes : Route_Array) return String is
      use Ada.Strings.Unbounded;

      function Host_Precedes (Left, Right : Route) return Boolean
      is (Left.Host < Right.Host);

      procedure Sort_Routes is new
        Ada.Containers.Generic_Array_Sort
          (Index_Type   => Positive,
           Element_Type => Route,
           Array_Type   => Route_Array,
           "<"          => Host_Precedes);

      Sorted_Routes : Route_Array := Routes;
      Content       : Unbounded_String;
   begin
      if Routes'Length = 0 then
         return "http:// {" & ASCII.LF & "}" & ASCII.LF;
      end if;

      Sort_Routes (Sorted_Routes);
      for Item of Sorted_Routes loop
         Append (Content, Render (To_String (Item.Host), Item.Port));
      end loop;
      return To_String (Content);
   end Render;

end Podmander.Generators.Caddy;
