#!/usr/bin/env python3
"""Detect whether a Claude Code session is paused only to wait on a background
agent (which auto-resumes) rather than genuinely waiting on the user.

Usage: pending-agents.py <transcript.jsonl>
Exit 0  -> a background agent is still pending (caller should SUPPRESS the alert)
Exit 1  -> nothing pending, OR the transcript can't be read (fail-open: alert)

Heuristic (the transcript format is undocumented, so this is best-effort and
fails open):
  * A background/async agent launch emits a tool result containing
    "agentId: <id>".
  * Its completion is later injected as a "<task-id><id></task-id>"
    task-notification (any status — completed, failed, killed all count as
    resolved, so a crashed agent never mutes alerts forever).
  * pending = launched ids with no matching task-id  ->  still running.
"""
import json
import re
import sys

LAUNCH_RE = re.compile(r"agentId:\s*([A-Za-z0-9]+)")
RESOLVE_RE = re.compile(r"<task-id>\s*([A-Za-z0-9]+)\s*</task-id>")


def iter_text(entry):
    """Yield every text/tool_result string in a transcript entry."""
    msg = entry.get("message")
    content = msg.get("content") if isinstance(msg, dict) else None
    if isinstance(content, str):
        yield content
        return
    if not isinstance(content, list):
        return
    for block in content:
        if not isinstance(block, dict):
            continue
        btype = block.get("type")
        if btype == "text":
            yield block.get("text", "")
        elif btype == "tool_result":
            res = block.get("content")
            if isinstance(res, str):
                yield res
            elif isinstance(res, list):
                for r in res:
                    if isinstance(r, dict) and r.get("type") == "text":
                        yield r.get("text", "")


def main():
    if len(sys.argv) < 2:
        return 1
    try:
        with open(sys.argv[1], encoding="utf-8") as f:
            lines = f.read().splitlines()
    except Exception:
        return 1  # can't read -> fail open (alert)

    launched, resolved = [], set()
    for line in lines:
        try:
            entry = json.loads(line)
        except Exception:
            continue
        for txt in iter_text(entry):
            launched.extend(LAUNCH_RE.findall(txt))
            resolved.update(RESOLVE_RE.findall(txt))

    pending = [a for a in launched if a not in resolved]
    return 0 if pending else 1


if __name__ == "__main__":
    sys.exit(main())
