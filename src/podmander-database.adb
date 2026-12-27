--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Directories;
with Ada.Streams;
with Ada.Strings.Fixed;
with Ada_Sqlite3.Blobs;
with Podmander.Database.Migrations;
with Podmander.Logging;

package body Podmander.Database is

   use Ada.Strings.Unbounded;

   -- Format: "[Kind|code] message"
   function Format_Error (Info : Error_Info) return String is
      Result : Unbounded_String;
   begin
      Append (Result, "[");
      Append (Result, Info.Kind'Image);
      Append (Result, "|");
      Append
        (Result, Ada.Strings.Fixed.Trim (Info.Code'Image, Ada.Strings.Both));
      Append (Result, "] ");
      Append (Result, Info.Message);
      return To_String (Result);
   end Format_Error;

   -- Reverse of Format_Error: parse "[Kind|code] message"
   function Parse_Error
     (E : Ada.Exceptions.Exception_Occurrence) return Error_Info
   is
      Msg           : constant String := Ada.Exceptions.Exception_Message (E);
      -- Try to parse "[Kind|code] message" format
      Bracket_Start : constant Natural := Ada.Strings.Fixed.Index (Msg, "[");
      Pipe_Pos      : constant Natural := Ada.Strings.Fixed.Index (Msg, "|");
      Bracket_End   : constant Natural := Ada.Strings.Fixed.Index (Msg, "]");
   begin
      if Bracket_Start = 0
        or else Pipe_Pos = 0
        or else Bracket_End = 0
        or else Pipe_Pos <= Bracket_Start + 1
        or else Bracket_End <= Pipe_Pos + 1
      then
         return
           (Kind => Unknown, Message => To_Unbounded_String (Msg), Code => 0);
      end if;

      declare
         Kind_Str : constant String := Msg (Bracket_Start + 1 .. Pipe_Pos - 1);
         Code_Str : constant String := Msg (Pipe_Pos + 1 .. Bracket_End - 1);
         Rest     : constant String :=
           Msg (Bracket_End + 2 .. Msg'Last);  --  skip "] "
      begin
         return
           (Kind    => Error_Kind'Value (Kind_Str),
            Message => To_Unbounded_String (Rest),
            Code    => Integer'Value (Code_Str));
      exception
         when Constraint_Error =>
            return
              (Kind    => Unknown,
               Message => To_Unbounded_String (Msg),
               Code    => 0);
      end;
   end Parse_Error;

   -- Parse ada_sqlite3 format: "<description> (Error code: <n>)"
   function Classify_Error (Message : String) return Error_Info is
      Prefix     : constant String := "(Error code: ";
      Code_Start : constant Natural :=
        Ada.Strings.Fixed.Index (Message, Prefix);
   begin
      if Code_Start = 0 then
         return
           (Kind    => Unknown,
            Message => To_Unbounded_String (Message),
            Code    => 0);
      end if;

      declare
         Num_Start : constant Positive := Code_Start + Prefix'Length;
         Num_End   : Natural := Num_Start;
      begin
         -- Find the closing paren
         while Num_End <= Message'Last and then Message (Num_End) /= ')' loop
            Num_End := Num_End + 1;
         end loop;

         if Num_End > Message'Last then
            return
              (Kind    => Unknown,
               Message => To_Unbounded_String (Message),
               Code    => 0);
         end if;

         declare
            Code_Str : constant String := Message (Num_Start .. Num_End - 1);
            Code     : constant Integer := Integer'Value (Code_Str);
            Desc     : constant String :=
            -- skip trailing space
              Message (Message'First .. Code_Start - 2);
         begin
            case Code is
               when 19     =>
                  return
                    (Kind    => Constraint_Violation,
                     Message => To_Unbounded_String (Desc),
                     Code    => Code);

               when 13     =>
                  return
                    (Kind    => Device_Full,
                     Message => To_Unbounded_String (Desc),
                     Code    => Code);

               when 17     =>
                  return
                    (Kind    => Schema_Error,
                     Message => To_Unbounded_String (Desc),
                     Code    => Code);

               when others =>
                  return
                    (Kind    => Unknown,
                     Message => To_Unbounded_String (Desc),
                     Code    => Code);
            end case;
         exception
            when Constraint_Error =>
               return
                 (Kind    => Unknown,
                  Message => To_Unbounded_String (Message),
                  Code    => 0);
         end;
      end;
   end Classify_Error;

   -- Open (or create) the database at Path, create parent directories
   -- if needed, enable WAL mode and foreign keys, and run pending
   -- migrations. Returns a ready-to-use handle.
   function Open (Path : String) return DB_Handle is
   begin
      -- Create parent directories if they don't exist
      declare
         Parent : constant String :=
           Ada.Directories.Containing_Directory (Path);
      begin
         if Parent'Length > 0 then
            Ada.Directories.Create_Path (Parent);
         end if;
      exception
         when Ada.Directories.Use_Error | Ada.Directories.Name_Error =>
            raise Database_Error
              with
                Format_Error
                  ((Kind    => Unknown,
                    Message =>
                      To_Unbounded_String
                        ("Cannot create directory for: " & Path),
                    Code    => 0));
      end;

      -- Open the SQLite connection, configure, and return handle
      return
         Handle : DB_Handle :=
           (Ada.Finalization.Limited_Controlled
            with DB => Ada_Sqlite3.Open (Path))
      do
         -- Enable foreign keys
         Handle.DB.Execute ("PRAGMA foreign_keys = ON");

         -- Run pending migrations
         Migrations.Run_Pending (Handle);

         Podmander.Logging.Info ("database", "Opened database at " & Path);
      end return;
   exception
      when E : Ada_Sqlite3.SQLite_Error =>
         raise Database_Error
           with
             Format_Error
               (Classify_Error (Ada.Exceptions.Exception_Message (E)));
   end Open;

   -- Empty override: Ada auto-finalizes the Ada_Sqlite3.Database component
   overriding
   procedure Finalize (Handle : in out DB_Handle) is
      pragma Unreferenced (Handle);
   begin
      null;
   end Finalize;

   ---------------
   -- Query API
   ---------------

   function Prepare (DB : in out DB_Handle; SQL : String) return Query_Handle
   is
   begin
      return
         QH : constant Query_Handle :=
           (Stmt => Ada_Sqlite3.Prepare (DB.DB, SQL));
   exception
      when E : Ada_Sqlite3.SQLite_Error =>
         raise Database_Error
           with
             Format_Error
               (Classify_Error (Ada.Exceptions.Exception_Message (E)));
   end Prepare;

   procedure Bind_Text
     (QH : in out Query_Handle; Index : Positive; Value : String) is
   begin
      Ada_Sqlite3.Bind_Text (QH.Stmt, Index, Value);
   end Bind_Text;

   procedure Bind_Int
     (QH : in out Query_Handle; Index : Positive; Value : Integer) is
   begin
      Ada_Sqlite3.Bind_Int (QH.Stmt, Index, Value);
   end Bind_Int;

   procedure Bind_Null (QH : in out Query_Handle; Index : Positive) is
   begin
      Ada_Sqlite3.Bind_Null (QH.Stmt, Index);
   end Bind_Null;

   function Step (QH : in out Query_Handle) return Boolean is
      use type Ada_Sqlite3.Result_Code;
      Result : constant Ada_Sqlite3.Result_Code := Ada_Sqlite3.Step (QH.Stmt);
   begin
      if Result = Ada_Sqlite3.ROW then
         return True;
      elsif Result = Ada_Sqlite3.DONE then
         return False;
      else
         -- Build a message in the format Classify_Error expects
         -- so that SQLite error codes map to the correct Error_Kind.
         raise Database_Error
           with
             Format_Error
               (Classify_Error
                  ("SQLite step error (Error code: " & Result'Image & ")"));
      end if;
   end Step;

   function Column_Text (QH : Query_Handle; Index : Natural) return String is
   begin
      return Ada_Sqlite3.Column_Text (QH.Stmt, Index);
   end Column_Text;

   function Column_Bytes (QH : Query_Handle; Index : Natural) return String is
      Data     : constant Ada.Streams.Stream_Element_Array :=
        Ada_Sqlite3.Blobs.Data
          (Ada_Sqlite3.Blobs.Column_Blob (QH.Stmt, Index));
      Position : Positive := 1;
   begin
      return Bytes : String (1 .. Data'Length) do
         for Byte of Data loop
            Bytes (Position) := Character'Val (Byte);
            Position := Position + 1;
         end loop;
      end return;
   end Column_Bytes;

   function Column_Int (QH : Query_Handle; Index : Natural) return Integer is
   begin
      return Ada_Sqlite3.Column_Int (QH.Stmt, Index);
   end Column_Int;

   function Column_Is_Null (QH : Query_Handle; Index : Natural) return Boolean
   is
   begin
      return Ada_Sqlite3.Column_Is_Null (QH.Stmt, Index);
   end Column_Is_Null;

   function Changes (DB : in out DB_Handle) return Integer is
   begin
      return Ada_Sqlite3.Changes (DB.DB);
   end Changes;

   procedure Execute (DB : in out DB_Handle; SQL : String) is
   begin
      DB.DB.Execute (SQL);
   exception
      when E : Ada_Sqlite3.SQLite_Error =>
         raise Database_Error
           with
             Format_Error
               (Classify_Error (Ada.Exceptions.Exception_Message (E)));
   end Execute;

   procedure Begin_Transaction (DB : in out DB_Handle) is
   begin
      Execute (DB, "BEGIN");
   end Begin_Transaction;

   procedure Commit_Transaction (DB : in out DB_Handle) is
   begin
      Execute (DB, "COMMIT");
   end Commit_Transaction;

   procedure Rollback_Transaction (DB : in out DB_Handle) is
   begin
      Execute (DB, "ROLLBACK");
   end Rollback_Transaction;

   ---------------
   -- Settings API
   ---------------

   function Get_Setting (DB : in out DB_Handle; Key : String) return String is
      Q : Query_Handle :=
        Prepare (DB, "SELECT value FROM controller_settings WHERE key = ?");
   begin
      Bind_Text (Q, 1, Key);
      if Step (Q) then
         return Column_Text (Q, 0);
      else
         raise Database_Error
           with
             Format_Error
               ((Kind    => Not_Found,
                 Message => To_Unbounded_String ("Setting not found: " & Key),
                 Code    => 0));
      end if;
   end Get_Setting;

   procedure Set_Setting (DB : in out DB_Handle; Key : String; Value : String)
   is
      Q : Query_Handle :=
        Prepare
          (DB,
           "INSERT OR REPLACE INTO controller_settings"
           & " (key, value) VALUES (?, ?)");
   begin
      Bind_Text (Q, 1, Key);
      Bind_Text (Q, 2, Value);
      if Step (Q) then
         -- INSERT OR REPLACE returns ROW on replace, DONE on insert.
         -- Both are valid outcomes; discard result.
         null;
      end if;
   end Set_Setting;

end Podmander.Database;
