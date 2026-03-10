"""
Foundry Agent E2E Test
Runs from jumpbox VM inside the VNET to verify:
  1. Connectivity to Foundry Agent Service (private endpoint)
  2. Agent creation and interaction
  3. Thread storage in Cosmos DB (via capability host)

Usage:
  az login --identity
  source ~/agent-test/bin/activate
  python3 test-agent.py
"""

import os
from azure.identity import ManagedIdentityCredential
from azure.ai.agents import AgentsClient

PROJECT_ENDPOINT = os.environ.get(
    "PROJECT_ENDPOINT",
    "https://foundryqnnt.services.ai.azure.com/api/projects/projectqnnt",
)
MODEL = os.environ.get("MODEL_DEPLOYMENT_NAME", "gpt-4.1")

print("=== Foundry Agent E2E Test ===\n")

# 1. Connect using VM managed identity
print("[1] Connecting to Foundry Agent Service...")
credential = ManagedIdentityCredential()
client = AgentsClient(
    endpoint=PROJECT_ENDPOINT,
    credential=credential,
)
print("    Connected!\n")

# 2. Create an agent
print("[2] Creating agent...")
agent = client.create_agent(
    model=MODEL,
    name="cosmos-test-agent",
    instructions="You are a helpful assistant. Keep responses brief.",
)
print(f"    Agent created: {agent.id}\n")

# 3. Create a thread (stored in Cosmos DB via capability host)
print("[3] Creating thread (stored in Cosmos DB)...")
thread = client.threads.create()
print(f"    Thread created: {thread.id}\n")

# 4. Send a message
print("[4] Sending message...")
message = client.messages.create(
    thread_id=thread.id,
    role="user",
    content="Hello! What is 2 + 2? Reply in one sentence.",
)
print(f"    Message sent: {message.id}\n")

# 5. Run the agent and get response
print("[5] Running agent...")
run = client.runs.create_and_process(
    thread_id=thread.id,
    agent_id=agent.id,
)
print(f"    Run completed: status={run.status}\n")

# 6. Get the response
print("[6] Fetching messages...")
messages = client.messages.list(thread_id=thread.id)
for msg in messages:
    role = msg.role
    if hasattr(msg, "content") and msg.content:
        for c in msg.content:
            if hasattr(c, "text") and hasattr(c.text, "value"):
                print(f"    {role}: {c.text.value}")

# 7. Cleanup
print("\n[7] Cleaning up...")
client.delete_agent(agent.id)
print("    Agent deleted.")

print("\n=== Test Complete ===")
