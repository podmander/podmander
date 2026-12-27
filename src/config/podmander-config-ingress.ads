--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

package Podmander.Config.Ingress is

   function Normalize_Host (Host : String; Result : out String) return Boolean;
   --  Validate an Ingress hostname and return its lowercase form on success.

end Podmander.Config.Ingress;
