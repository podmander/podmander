--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

package body Podmander.Controller.Repository is

   function Prepare
     (Self : Repository'Class; SQL : String) return Database.Query_Handle
   is (Database.Prepare (Self.Connection.all, SQL));

   function Changes (Self : Repository'Class) return Integer
   is (Database.Changes (Self.Connection.all));

end Podmander.Controller.Repository;
