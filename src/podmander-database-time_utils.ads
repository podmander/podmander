--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

--  Timestamp conversion utilities for SQLite TEXT storage.

with Ada.Calendar;

package Podmander.Database.Time_Utils is

   function Time_To_ISO8601 (T : Ada.Calendar.Time) return String;
   -- Convert an Ada.Calendar.Time to ISO 8601 UTC string.
   -- Format: YYYY-MM-DDTHH:MM:SSZ.

   function ISO8601_To_Time (S : String) return Ada.Calendar.Time;
   -- Parse ISO 8601 UTC string back to Ada.Calendar.Time.
   -- Expects format YYYY-MM-DDTHH:MM:SSZ.

   function Time_To_Precise_Text (T : Ada.Calendar.Time) return String;
   --  Encode the UTC date followed by Duration'Image of the seconds since
   --  midnight. This preserves fractional seconds and is not ISO 8601.

   function Precise_Text_To_Time (S : String) return Ada.Calendar.Time;
   --  Decode the format produced by Time_To_Precise_Text.

end Podmander.Database.Time_Utils;
