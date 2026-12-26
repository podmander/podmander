--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

--  First Available scheduling strategy: selects the first node with a
--  connected (Registered) agent. Returns Present => False when no eligible
--  node exists. Stateless; share the package-level Instance constant.

package Podmander.Controller.Strategies.First_Available is

   type First_Available_Strategy is new Strategy_Type with null record;

   overriding
   function Select_Node
     (Strategy       : First_Available_Strategy;
      Agents         : Repository.Agent.Agent_Repository;
      Service_Id     : Service_Id_Type;
      Target_Version : Service_Version_Type) return Node_Option;

   Instance : constant First_Available_Strategy;

private

   Instance : constant First_Available_Strategy := (null record);

end Podmander.Controller.Strategies.First_Available;
