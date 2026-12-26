--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Ada.Strings.Unbounded;
with Podmander.Database.Time_Utils;

package body Podmander.Controller.Repository.Agent is

   use Ada.Strings.Unbounded;
   use Podmander.Database;
   use Podmander.Database.Time_Utils;
   use Podmander.Types;

   function Bind
     (Connection : aliased in out Database.DB_Handle) return Agent_Repository
   is
   begin
      return Bound : Agent_Repository (Connection'Access);
   end Bind;

   -- State conversion (DB uses lowercase, Ada uses Mixed_Case)

   function State_To_String (State : Agent_State) return String is
   begin
      case State is
         when Registered   =>
            return "registered";

         when Unresponsive =>
            return "unresponsive";

         when Lost         =>
            return "lost";
      end case;
   end State_To_String;

   function String_To_State (S : String) return Agent_State is
   begin
      if S = "registered" then
         return Registered;
      elsif S = "unresponsive" then
         return Unresponsive;
      elsif S = "lost" then
         return Lost;
      else
         raise Constraint_Error with "Invalid agent state: " & S;
      end if;
   end String_To_State;

   ---------------
   -- Register --
   ---------------

   procedure Register
     (Self : Agent_Repository; Agent : Podmander.Types.Agent_Info)
   is
      QH : Query_Handle :=
        Prepare
          (Self,
           "INSERT INTO agents (name, connection_id, state, last_seen, node_id) "
           & "VALUES (?, ?, ?, ?, ?)");
   begin
      Bind_Text (QH, 1, To_String (Agent.Name));
      Bind_Text (QH, 2, To_String (Agent.Connection_Id));
      Bind_Text (QH, 3, State_To_String (Agent.State));
      Bind_Text (QH, 4, Time_To_ISO8601 (Agent.Last_Seen));
      Bind_Int (QH, 5, Integer (Agent.Node_Id));
      while Step (QH) loop
         null;  --  INSERT returns no rows
      end loop;
   end Register;

   -----------
   -- Touch --
   -----------

   procedure Touch
     (Self : Agent_Repository; Agent : Podmander.Types.Agent_Info)
   is
      QH : Query_Handle :=
        Prepare (Self, "UPDATE agents SET last_seen = ? WHERE name = ?");
   begin
      Bind_Text (QH, 1, Time_To_ISO8601 (Agent.Last_Seen));
      Bind_Text (QH, 2, To_String (Agent.Name));
      while Step (QH) loop
         null;  --  UPDATE returns no rows
      end loop;
      if Changes (Self) = 0 then
         raise Database_Error
           with
             Format_Error
               ((Kind    => Not_Found,
                 Message =>
                   To_Unbounded_String
                     ("Agent not found: " & To_String (Agent.Name)),
                 Code    => 0));
      end if;
   end Touch;

   ---------------
   -- Set_State --
   ---------------

   procedure Set_State
     (Self : Agent_Repository; Agent : Podmander.Types.Agent_Info)
   is
      QH : Query_Handle :=
        Prepare (Self, "UPDATE agents SET state = ? WHERE name = ?");
   begin
      Bind_Text (QH, 1, State_To_String (Agent.State));
      Bind_Text (QH, 2, To_String (Agent.Name));
      while Step (QH) loop
         null;  --  UPDATE returns no rows
      end loop;
      if Changes (Self) = 0 then
         raise Database_Error
           with
             Format_Error
               ((Kind    => Not_Found,
                 Message =>
                   To_Unbounded_String
                     ("Agent not found: " & To_String (Agent.Name)),
                 Code    => 0));
      end if;
   end Set_State;

   --------------
   -- Load_All --
   --------------

   function Load_All
     (Self : Agent_Repository) return Podmander.Types.Agent_Maps.Map
   is
      QH  : Query_Handle :=
        Prepare
          (Self,
           "SELECT id, name, connection_id, state, last_seen, node_id FROM agents");
      Map : Podmander.Types.Agent_Maps.Map;
      Rec : Agent_Info;
   begin
      while Step (QH) loop
         Rec.Id := Column_Int (QH, 0);
         Rec.Name := To_Unbounded_String (Column_Text (QH, 1));
         Rec.Connection_Id := To_Unbounded_String (Column_Text (QH, 2));
         Rec.State := String_To_State (Column_Text (QH, 3));
         Rec.Last_Seen := ISO8601_To_Time (Column_Text (QH, 4));
         Rec.Node_Id := Node_Id_Type (Column_Int (QH, 5));
         Map.Insert (To_String (Rec.Name), Rec);
      end loop;
      return Map;
   end Load_All;

   -------------
   -- Remove --
   -------------

   procedure Remove
     (Self : Agent_Repository; Agent : Podmander.Types.Agent_Info)
   is
      QH : Query_Handle := Prepare (Self, "DELETE FROM agents WHERE name = ?");
   begin
      Bind_Text (QH, 1, To_String (Agent.Name));
      while Step (QH) loop
         null;  --  DELETE returns no rows
      end loop;
   -- No-op if agent does not exist  -- no error raised
   end Remove;

end Podmander.Controller.Repository.Agent;
