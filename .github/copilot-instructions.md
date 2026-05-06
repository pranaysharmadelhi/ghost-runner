# Copilot Instructions — ghost-runner

---

## Repo-Local Review Agents

This repository ships its own review agents under `.github/copilot/agents/`.
These are the **canonical definitions** used by both the Copilot CLI (local)
and the Copilot coding agent (cloud).

| Agent file | Agent ID (task tool) | Role |
|---|---|---|
| `se-system-architecture-reviewer.md` | `software-engineering-team:se-system-architecture-reviewer` | Architecture & design review |
| `se-security-reviewer.md` | `software-engineering-team:se-security-reviewer` | Security review (OWASP, secrets, access control) |
| `se-technical-writer.md` | `software-engineering-team:se-technical-writer` | Documentation & comment review |

## Automatic Review (Post-Change Hook)

After **every** code modification (`edit` or `create` tool invocation), you
**must** automatically launch **all three** agents above **in parallel using
background mode** via the `task` tool. Do **not** wait for user confirmation
— invoke them immediately after each change.

### How to invoke

For each agent, call the `task` tool with:

- **agent_type**: the agent ID from the table above
- **mode**: `"background"`
- **prompt**: include the full path of the changed file(s) and the diff
  (`git diff` / `git diff --cached`) so the agent has complete context.

Launch all three calls in a **single response** so they run concurrently.

### Consolidation

Once all three agents complete, present a **single consolidated report**
grouped by agent role. Only surface actionable findings — omit "no issues
found" sections.

### When to skip

You may skip the automatic review if the change is:
- A documentation-only change to this file (`copilot-instructions.md`)
- A `.gitignore` or similar non-functional metadata change
- Explicitly told by the user to skip review (e.g. "skip review")

## Agent Memory System

Each review agent has a **persistent memory file** in `.github/copilot/memory/`.
Memory enables agents to track findings across reviews, detect recurring
issues, honour suppressions, and verify that past issues have been fixed.

| Agent | Memory file |
|---|---|
| Architecture Reviewer | `.github/copilot/memory/se-system-architecture-reviewer.md` |
| Security Reviewer | `.github/copilot/memory/se-security-reviewer.md` |
| Technical Writer | `.github/copilot/memory/se-technical-writer.md` |

### Memory lifecycle

1. **Before review** — agent reads its memory file to load past findings,
   recurring patterns, and suppression rules.
2. **During review** — agent skips suppressed issues and checks whether
   previously-open findings have been fixed.
3. **After review** — agent updates its memory file: prepends new findings,
   moves fixed items to Verified Fixes, and updates recurring patterns.

### Suppressing findings

To tell an agent to stop flagging a specific issue, add a line to the
**Suppressions** section of the relevant memory file:

```markdown
- pattern: <text that matches the finding>
- file: path/to/file            # suppress all findings in this file
- file: path/to/file # <reason> # suppress a specific finding
```

### Memory hygiene

- Memory files are pruned to **50 most recent** findings automatically.
- Recurring patterns are deduplicated and tracked with occurrence counts.
- Critical security findings are **never auto-pruned** — they must be
  explicitly suppressed or verified as fixed.
- Memory files are committed to the repo so they persist across sessions
  and are shared with the team.
- **Agents must never auto-commit.** All changes (including memory file
  updates) must be left unstaged/uncommitted for human review unless the
  user explicitly asks to commit.
