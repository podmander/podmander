--  Copyright (C) 2026 Jochen Lillich
--  SPDX-License-Identifier: Apache-2.0

--  Aggregator that forces elaboration of every concrete message child
--  package. Consumers that need a fully-populated decoder registry
--  (controllers, test runners, anything calling Podmander.Messages.Decode)
--  should `with` this package; the individual children are still
--  `with`able directly when a consumer only needs one kind.

with Podmander.Messages.Caddy_Config.Commands;
pragma Unreferenced (Podmander.Messages.Caddy_Config.Commands);

with Podmander.Messages.Caddy_Config.Results;
pragma Unreferenced (Podmander.Messages.Caddy_Config.Results);

with Podmander.Messages.Deployment_Commands;
pragma Unreferenced (Podmander.Messages.Deployment_Commands);

with Podmander.Messages.Deployment_Results;
pragma Unreferenced (Podmander.Messages.Deployment_Results);

with Podmander.Messages.Heartbeats;
pragma Unreferenced (Podmander.Messages.Heartbeats);

with Podmander.Messages.Registration_Requests;
pragma Unreferenced (Podmander.Messages.Registration_Requests);

with Podmander.Messages.Registration_Responses;
pragma Unreferenced (Podmander.Messages.Registration_Responses);

with Podmander.Messages.Result_Codes;
pragma Unreferenced (Podmander.Messages.Result_Codes);

with Podmander.Messages.Status_Queries;
pragma Unreferenced (Podmander.Messages.Status_Queries);

with Podmander.Messages.Status_Responses;
pragma Unreferenced (Podmander.Messages.Status_Responses);

with Podmander.Messages.Stack_Submissions;
pragma Unreferenced (Podmander.Messages.Stack_Submissions);

with Podmander.Messages.Stack_Submission_Results;
pragma Unreferenced (Podmander.Messages.Stack_Submission_Results);

package Podmander.Messages.All_Kinds is
end Podmander.Messages.All_Kinds;
