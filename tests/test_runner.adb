--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

with AUnit.Run;
with AUnit.Reporter.Text;
with AUnit.Test_Suites;
with Podmander.Agent.Atomic_File_Tests;
with Podmander.Agent.Connection_Tests;
with Podmander.Agent.Host_Command_Tests;
with Podmander.Agent.Host_Command.Result_Mapping_Tests;
with Podmander.Agent.Podman_Tests;
with Podmander.Controller.Agent.Liveness_Tests;
with Podmander.Controller.Agent.Repository_Tests;
with Podmander.Controller.Caddy.Migration_Tests;
with Podmander.Controller.Caddy.Repository_Tests;
with Podmander.Control_Channel_Tests;
with Podmander.Controller.Enrollment_Authority_Tests;
with Podmander.Controller.Node.Repository_Tests;
with Podmander.Controller.Registrar_Tests;
with Podmander.Controller.Scheduler_Tests;
with Podmander.Controller.Scheduler_Seam_Tests;
with Podmander.Controller.Service.Repository_Tests;
with Podmander.Controller.Service.Json_Utils_Tests;
with Podmander.Controller.Strategies.First_Available_Tests;
with Podmander.Controller.Service_Catalog.Repository_Tests;
with Podmander.Controller.Stack_Submission_Tests;
with Podmander.Controller.Supervisor_Tests;
with Podmander.Controller_Tests;
with Podmander.Enrollment_Tests;
with Podmander.Config_Tests;
with Podmander.Database_Tests;
with Podmander.Database.Time_Utils_Tests;
with Podmander.Generators.Quadlet_Tests;
with Podmander.Generators.Caddy_Tests;
with Podmander.Hashing_Tests;
with Podmander.Ingress_Tests;
with Podmander.Logging_Tests;
with Podmander.Logging;
with Podmander.Messages_Tests;
with Podmander.Types_Tests;
with Podmander.Agent.Runtime_Config_Tests;
with Podmander.Controller.Runtime_Config_Tests;
with Podmander.Podctl.Config_Tests;
with Podmander.Podctl.Deploy_Tests;

procedure Test_Runner is

   function All_Suites return AUnit.Test_Suites.Access_Test_Suite is
      Result : constant AUnit.Test_Suites.Access_Test_Suite :=
        new AUnit.Test_Suites.Test_Suite;
   begin
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Agent.Atomic_File_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Agent.Connection_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Agent.Host_Command_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Agent.Host_Command.Result_Mapping_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Agent.Podman_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Messages_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Types_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Agent.Liveness_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Agent.Repository_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Caddy.Migration_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Caddy.Repository_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Control_Channel_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Enrollment_Authority_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Node.Repository_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Registrar_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Scheduler_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Scheduler_Seam_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Strategies.First_Available_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Service.Repository_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Service.Json_Utils_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Service_Catalog.Repository_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Stack_Submission_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Supervisor_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Controller_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Enrollment_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Logging_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Config_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Controller.Runtime_Config_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Agent.Runtime_Config_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Generators.Quadlet_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Generators.Caddy_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Hashing_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Ingress_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Database_Tests.Suite);
      AUnit.Test_Suites.Add_Test
        (Result, Podmander.Database.Time_Utils_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Podctl.Config_Tests.Suite);
      AUnit.Test_Suites.Add_Test (Result, Podmander.Podctl.Deploy_Tests.Suite);
      return Result;
   end All_Suites;

   procedure Run is new AUnit.Run.Test_Runner (All_Suites);
   Reporter : AUnit.Reporter.Text.Text_Reporter;
begin
   Podmander.Logging.Set_Output_Enabled (False);
   Run (Reporter);
end Test_Runner;
