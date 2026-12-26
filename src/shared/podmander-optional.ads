--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

generic
   type Element_Type is private;
package Podmander.Optional is
   pragma Pure;

   type Option (Present : Boolean := False) is record
      case Present is
         when True =>
            Value : Element_Type;

         when False =>
            null;
      end case;
   end record;

end Podmander.Optional;
