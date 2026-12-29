# src/protocol/

## Responsibility

Wire-level domain contract shared by Podmander deliverables. It defines stable
types for nodes and agents plus JSON-over-CZMQ protocol messages used between
CLI/operator clients, the Controller, and Agents: registration, heartbeats,
Service deployment, status, Stack Submission, and Caddy configuration.

## Design

- `Podmander` is the root pure package; `Podmander.Types` holds shared identity
  and state records such as `Node_Id_Type`, `Agent_Info`, and `Agent_Maps`.
- `Podmander.Messages` is the protocol spine. `Protocol_Message` is an
  interface with `Encode` and `Dispatch_To`. The base `Message_Handler` keeps
  the legacy visitor operations; message families can define their own handler
  interfaces.
- Each concrete message type owns JSON encoding, decoding, and dispatch, but no
  handling policy. `Podmander.Messages.All_Kinds` forces elaboration of the
  child packages that register their decoders by JSON `kind`.
- The registry rejects an ambiguous `kind` for every message. A decoder
  registration can also require unique top-level properties and one JSON
  payload frame. The registry applies those rules without knowing the message
  family.
- `Podmander.Messages` provides private integer-field decoding and range checks
  for its descendants. `JSON_Utils` provides the existing field adapters,
  timestamp formatting, and `Result_Code` conversion.
- `Podmander.Messages.Caddy_Config` owns the shared wire values and the
  `Command_Handler` and `Result_Handler` interfaces. Its codecs opt into
  single-frame, unique-key validation and dispatch only to a handler that
  implements the matching interface. Agent apply and Controller confirmation
  do not belong in the codec.
  See the [Caddy wire contract](../../notes/spec/207-caddy-configuration-reconciliation.md#protocol-contract).

## Flow

- To send, a caller constructs a concrete message, calls `Encode`, and the
  message appends one JSON string frame to a `CZMQ.Messages.Message`.
- To receive, a caller withs `Podmander.Messages.All_Kinds`, calls
  `Podmander.Messages.Decode`, and the parent parses the JSON frame, reads its
  `kind`, looks up the registered decoder, and returns a class-wide
  `Protocol_Message`.
- The receiver calls `Dispatch_To`; the concrete message invokes the matching
  handler operation, such as `Handle_Deployment_Command` or
  `Handle_Stack_Submission`, keeping routing separate from business logic.
- Deployment_Command carries `catalog_id`, `service_name`, and rendered Quadlet
  text from controller to agent. Deployment_Result echoes `catalog_id`, reports
  a `Result_Code`, and carries service/error details back to the controller.
- Stack_Submission carries TOML and an enrollment secret from an operator path to
  the controller; Stack_Submission_Result reports acceptance or failure text.

## Integration

- The controller implements `Message_Handler` behavior for inbound agent and CLI
  messages and emits Deployment_Command, status, registration, and
  Stack_Submission results.
- Agents decode controller commands, write Quadlets through the execution path,
  and encode Deployment_Result, registration, heartbeat, and status messages.
- The CLI/operator path uses Stack_Submission messages to submit TOML Abstract
  Service Definition input to the controller and receives the controller's
  submission result.
- The `catalog_id` field links protocol deployment traffic to Service Catalog
  rows so Deployment_Result correlation does not depend on service and node name
  lookups.
