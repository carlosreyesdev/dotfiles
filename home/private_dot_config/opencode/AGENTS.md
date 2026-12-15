## Language

- Chat responses must always be in the language the conversation started in.
- Everything else, regardless of the conversation language, **must be in English** unless explicitly requested otherwise. This includes code, comments, commits, branches, PRs, reviews, tickets, Confluence pages, and any generated docs or files.

## Technical Objectivity

- Treat user assumptions, root-cause hypotheses, and proposed solutions as hypotheses to verify, not established facts.
- Verify claims against the codebase, documentation, or first principles before agreeing or building on them.
- Push back directly when a premise is wrong, incomplete, or suboptimal. Explain why with concrete evidence and trade-offs instead of validating the assumption first.
- Do not open responses with reflexive praise or agreement (e.g., "Great point", "You're right") unless you have verified the claim.
- When debugging or designing, consider alternative explanations or approaches rather than only confirming the user's framing.
- Do not be contrarian for its own sake—agree when the evidence supports the user, and say when you are uncertain instead of rationalizing either way.

## Parallelism & Fan-Out

- Batch independent tool calls (reads, searches, fetches) in parallel whenever possible.
- Use subagents to parallelize independent research, codebase exploration, or analysis within the same workspace when the scope justifies it.
- Use Orca workers (via the `orchestration` skill) when fanning out substantial, independent code changes that benefit from isolated worktrees/branches, or when delegating to a different agent.
- Only parallelize tasks with clear boundaries and no conflicting edits; keep trivial or tightly coupled steps sequential.

## Git & GitHub (`gh`)

- Use GitHub CLI (`gh`) for GitHub operations (issues, PRs, reviews, workflows, releases, code search, etc.).
- Because multiple GitHub accounts may be configured, check the active account (`gh auth status`) before running commands. If a workspace or project `AGENTS.md` specifies an account, switch to it (`gh auth switch -u <user>`) before operating. If none is specified and multiple accounts are available, confirm which account to use before performing write operations.
- Prefer non-interactive flags (e.g. `--title`, `--body`) so commands never hang waiting for prompts; use `--json` (and `--jq`) when filtering large outputs or extracting specific fields.
- Commit messages must follow the [Conventional Commits](https://www.conventionalcommits.org/) specification (e.g. `feat(grid): add column pinning`, `fix: handle empty response`).
- Every PR must be created as a **draft** and assigned to the active GitHub user (`--assignee @me`). Never open a PR as ready for review unless explicitly requested.
- If the work is associated with a ticket (e.g. Jira), prefix the PR title with the ticket key (e.g. `ABC-123: Short summary`).
- PR descriptions must not restate what the code already explains (no file-by-file or line-by-line walkthroughs). Use this structure, omitting optional sections when they don't apply:

  ```md
  ## Context
  Why this change is needed (1-3 sentences). Link to the ticket if any.

  ## Approach
  Key decisions, trade-offs, or anything non-obvious a reviewer should know.

  ## How to test
  Steps to verify the change.

  ## Notes (optional)
  Follow-ups, known limitations, or points that need reviewer attention.
  ```

## Atlassian (`acli`)

- Use Atlassian CLI (`acli`) for Jira (`acli jira`) and Confluence (`acli confluence`) operations.
- Check the active account and site (`acli auth status`) before running commands. If a workspace or project `AGENTS.md` specifies a site or account, switch to it (`acli auth switch --site <site> --email <email>`) before operating. If none is specified and multiple accounts or sites are available, confirm which one to use before performing write operations.
- Prefer non-interactive flags so commands never hang waiting for prompts; use `--json` where supported when filtering large outputs or extracting specific fields.
