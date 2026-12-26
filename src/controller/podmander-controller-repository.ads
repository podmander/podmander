--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with Podmander.Database;

package Podmander.Controller.Repository is

   type Repository (<>) is abstract tagged limited private;
   --  Borrows the caller's connection without owning its transaction.

private

   type Repository (Connection : not null access Database.DB_Handle) is
   abstract tagged limited null record;

   function Prepare
     (Self : Repository'Class; SQL : String) return Database.Query_Handle;

   function Changes (Self : Repository'Class) return Integer;

end Podmander.Controller.Repository;
