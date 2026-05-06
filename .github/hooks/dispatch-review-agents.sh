#!/usr/bin/env bash
# ---------------------------------------------------------
# dispatch-review-agents.sh
#
# Called by the Copilot CLI postToolUse hook after every
# edit / create action.  Its stdout is fed back to the agent
# as context, instructing it to launch the four repo-local
# review agents in parallel (background mode).
#
# Agent definitions live in:
#   .github/copilot/agents/se-*.md
#
# Agent memory files live in:
#   .github/copilot/memory/se-*.md
# ---------------------------------------------------------

CHANGED_FILE="${COPILOT_TOOL_ARG_PATH:-unknown}"

cat <<EOF
[AUTO-REVIEW HOOK TRIGGERED]

File changed: ${CHANGED_FILE}

Dispatch the following four review agents **in parallel** (background mode)
for the change that was just made.  Each agent should receive the full diff
of the current working-tree changes (use \`git diff\` and \`git diff --cached\`).

Use the repo-local agent definitions from .github/copilot/agents/ — these
are the canonical versions and work in both CLI and cloud (coding agent).

**IMPORTANT — Memory**: Each agent has a persistent memory file in
\`.github/copilot/memory/\`. Include this instruction in every agent prompt:

> Before reviewing, read your memory file at
> \`.github/copilot/memory/<your-agent-name>.md\`.
> After reviewing, update the memory file with new findings, mark
> verified fixes, and update recurring patterns. Follow the "Review Memory"
> section in your agent definition for the exact format.

1. se-system-architecture-reviewer  (agent_type: software-engineering-team:se-system-architecture-reviewer)
   Memory: .github/copilot/memory/se-system-architecture-reviewer.md
   → Review architectural impact, design patterns, and scalability.

2. se-gitops-ci-specialist  (agent_type: software-engineering-team:se-gitops-ci-specialist)
   Memory: .github/copilot/memory/se-gitops-ci-specialist.md
   → Review CI/CD and deployment implications, pipeline correctness.

3. se-security-reviewer  (agent_type: software-engineering-team:se-security-reviewer)
   Memory: .github/copilot/memory/se-security-reviewer.md
   → Review for OWASP Top-10, secrets, injection, and access-control issues.

4. se-technical-writer  (agent_type: software-engineering-team:se-technical-writer)
   Memory: .github/copilot/memory/se-technical-writer.md
   → Review documentation accuracy, README updates, and inline comments.

After all agents complete, summarise their findings in a single consolidated
report grouped by agent. If an agent reports a recurring pattern or regression,
highlight it prominently.
EOF
