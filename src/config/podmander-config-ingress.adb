--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Characters.Handling;

package body Podmander.Config.Ingress is

   function Normalize_Host (Host : String; Result : out String) return Boolean
   is
      Dot_Count    : Natural := 0;
      Label_Start  : Positive := Host'First;
      Has_Letter   : Boolean := False;
      Label_Length : Natural := 0;
   begin
      if Host'Length = 0 or else Host'Length > 253 then
         return False;
      end if;
      for I in Host'Range loop
         if Host (I) not in 'a' .. 'z'
           and then Host (I) not in 'A' .. 'Z'
           and then Host (I) not in '0' .. '9'
           and then Host (I) /= '-'
           and then Host (I) /= '.'
         then
            return False;
         end if;
         Has_Letter :=
           Has_Letter
           or else Host (I) in 'a' .. 'z'
           or else Host (I) in 'A' .. 'Z';
         if Host (I) = '.' then
            if I = Label_Start
              or else Label_Length > 63
              or else Host (I - 1) = '-'
              or else Host (Label_Start) = '-'
            then
               return False;
            end if;
            Dot_Count := Dot_Count + 1;
            Label_Start := I + 1;
            Label_Length := 0;
         else
            if Label_Length = 0 and then Host (I) = '-' then
               return False;
            end if;
            Label_Length := Label_Length + 1;
         end if;
      end loop;
      if Dot_Count = 0
        or else not Has_Letter
        or else Label_Start > Host'Last
        or else Label_Length > 63
        or else Host (Host'Last) = '-'
      then
         return False;
      end if;
      Result := Host;
      for I in Result'Range loop
         Result (I) := Ada.Characters.Handling.To_Lower (Result (I));
      end loop;
      return True;
   end Normalize_Host;

end Podmander.Config.Ingress;
