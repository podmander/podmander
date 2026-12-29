--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Indefinite_Hashed_Sets;
with Ada.Strings.Hash;
with GNATCOLL.Buffer;
with Podmander.Messages.JSON_Utils;

package body Podmander.Messages is

   type Decoder_Registration is record
      Decoder : Decoder_Access;
      Policy  : Decode_Policy;
   end record;

   package Decoder_Maps is new
     Ada.Containers.Indefinite_Hashed_Maps
       (Key_Type        => String,
        Element_Type    => Decoder_Registration,
        Hash            => Ada.Strings.Hash,
        Equivalent_Keys => "=");

   Decoders    : Decoder_Maps.Map;
   Initialized : Boolean := False;

   procedure Register
     (Kind    : String;
      Decoder : Decoder_Access;
      Policy  : Decode_Policy := (others => <>)) is
   begin
      if not Initialized then
         raise Program_Error
           with
             "Decoder registry not yet initialized; "
             & "missing pragma Elaborate(Podmander.Messages)?";
      end if;
      if Decoders.Contains (Kind) then
         raise Already_Registered with "kind already registered: " & Kind;
      end if;
      Decoders.Insert (Kind, (Decoder => Decoder, Policy => Policy));
   end Register;

   function Integer_Field
     (Obj     : GNATCOLL.JSON.JSON_Value;
      Field   : String;
      Minimum : Long_Long_Integer := Long_Long_Integer'First;
      Maximum : Long_Long_Integer := Long_Long_Integer'Last)
      return Long_Long_Integer
   is
      use type GNATCOLL.JSON.JSON_Value_Type;

      Value  : constant GNATCOLL.JSON.JSON_Value := Obj.Get (Field);
      Number : Long_Long_Integer;
   begin
      if not Obj.Has_Field (Field) then
         raise Decode_Error with "missing field '" & Field & "'";
      elsif Value.Kind /= GNATCOLL.JSON.JSON_Int_Type then
         raise Decode_Error with "field '" & Field & "' is not an integer";
      end if;

      Number := Value.Get;
      if Number not in Minimum .. Maximum then
         raise Decode_Error
           with "field '" & Field & "' is outside integer range";
      end if;
      return Number;
   end Integer_Field;

   procedure Check_Top_Level_Keys (Raw : String; Keys : Key_Policy) is
      use GNATCOLL.JSON;

      package Key_Sets is new
        Ada.Containers.Indefinite_Hashed_Sets
          (Element_Type        => String,
           Hash                => Ada.Strings.Hash,
           Equivalent_Elements => "=");

      Data       : GNATCOLL.Buffer.Reader := GNATCOLL.Buffer.Open_String (Raw);
      Parser     : JSON_Parser;
      Depth      : Natural := 0;
      Expect_Key : Boolean := True;
      Seen_Kind  : Boolean := False;
      Seen_Keys  : Key_Sets.Set;
   begin
      --  The tree retains only the last value for each name. At depth one
      --  the stream still has each key followed by the start of its value.
      loop
         declare
            Event : constant JSON_Parser_Event := Parse_Next (Parser, Data);
         begin
            exit when Event.Kind = DOC_END;
            if Depth = 1 and then Event.Kind /= OBJECT_END then
               if Expect_Key then
                  declare
                     Key : constant String := Decode_As_String (Event, Data);
                  begin
                     if Key = JSON_Utils.Kind_Field then
                        if Seen_Kind then
                           raise Decode_Error with "duplicate 'kind' field";
                        end if;
                        Seen_Kind := True;
                     elsif Keys = Unique_Top_Level_Keys then
                        if Seen_Keys.Contains (Key) then
                           raise Decode_Error with "duplicate top-level key";
                        end if;
                        Seen_Keys.Insert (Key);
                     end if;
                  end;
               end if;
               Expect_Key := not Expect_Key;
            end if;

            case Event.Kind is
               when OBJECT_START | ARRAY_START =>
                  Depth := Depth + 1;

               when OBJECT_END | ARRAY_END     =>
                  Depth := Depth - 1;

               when others                     =>
                  null;
            end case;
         end;
      end loop;
   exception
      when Invalid_JSON_Stream =>
         raise Decode_Error with "malformed JSON in message";
   end Check_Top_Level_Keys;

   function Decode
     (Msg : in out CZMQ.Messages.Message) return Protocol_Message'Class
   is
      use type GNATCOLL.JSON.JSON_Value_Type;

      Raw    : constant String := Msg.Pop_String;
      Result : constant GNATCOLL.JSON.Read_Result := GNATCOLL.JSON.Read (Raw);
   begin
      if not Result.Success
        or else Result.Value.Kind /= GNATCOLL.JSON.JSON_Object_Type
      then
         raise Decode_Error with "malformed JSON in message";
      end if;

      declare
         Obj        : constant GNATCOLL.JSON.JSON_Value := Result.Value;
         Kind_Value : constant GNATCOLL.JSON.JSON_Value :=
           Obj.Get (JSON_Utils.Kind_Field);
         Position   : constant Decoder_Maps.Cursor :=
           (if Kind_Value.Kind = GNATCOLL.JSON.JSON_String_Type
            then Decoders.Find (Kind_Value.Get)
            else Decoder_Maps.No_Element);
         Registered : constant Boolean := Decoder_Maps.Has_Element (Position);
         Policy     : constant Decode_Policy :=
           (if Registered
            then Decoder_Maps.Element (Position).Policy
            else (others => <>));
      begin
         Check_Top_Level_Keys (Raw, Policy.Keys);

         if not Registered then
            raise Decode_Error
              with "unknown message kind: " & JSON_Utils.Get_Kind (Obj);
         elsif Policy.Frames = Single_Frame and then Msg.Size /= 0 then
            raise Decode_Error
              with "message requires exactly one payload frame";
         end if;

         return Decoder_Maps.Element (Position).Decoder.all (Obj);
      end;
   end Decode;

begin
   Initialized := True;
end Podmander.Messages;
