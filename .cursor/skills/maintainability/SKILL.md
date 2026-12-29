---
name: maintainability
description: Keeps source files maintainable. Use when writing, editing, or reviewing code.
---

# Maintainability

Apply these rules to code written or changed in this turn.

- Names say what a thing is or does.
- New functions and types have one job and a small public surface. Extract existing code only when the task requires it.
- For new dependencies this task introduces, inject collaborators and depend on a small interface, following existing repo patterns.
- Use named constants for meaningful numbers and strings.
- Handle errors explicitly.
- Comment why, when the code cannot show it.
- Match existing project conventions.
- Add only what the current task needs.
- If this change would push a source file over **500 lines**, split along an existing seam into an adjacent file. Leave files already over 500 lines as they are unless the user asked to split them.
- Preserve the behavior of code this task did not mean to change.

Leave generated files, vendored code, and unrelated files alone.
