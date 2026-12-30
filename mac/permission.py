"""Permission questions of Claude Code, which it also sends to a channel.

https://code.claude.com/docs/en/channels-reference#relay-permission-prompts
The iPad only shows them: the user answers on the Mac.
"""

import json

from mcp.types import JSONRPCNotification

METHOD = "notifications/claude/channel/permission_request"


def details(preview):
    """What Claude wants to do, from the arguments of the tool as JSON text."""
    try:
        fields = json.loads(preview)
    except ValueError:
        return preview
    if not isinstance(fields, dict):
        return preview
    fields.pop("description", None)  # it is shown already
    if len(fields) == 1:
        return str(*fields.values())
    return "\n".join(f"{name}: {value}" for name, value in fields.items())


async def watch(incoming, others, show_question):
    """Take the permission questions out of the messages from Claude Code, and pass the others on."""
    async with others:
        async for message in incoming:
            note = None if isinstance(message, Exception) else message.message.root
            if isinstance(note, JSONRPCNotification) and note.method == METHOD:
                asked = note.params
                show_question(
                    asked["request_id"], asked["tool_name"], asked["description"], details(asked["input_preview"]))
            else:
                await others.send(message)
