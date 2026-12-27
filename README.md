# Claude Code status line (Dracula)

Two-line status line: dir, git, model, effort / context, 5h quota, 7d quota, cost, churn.
Requires `bash`, `jq`, `git`, and a truecolor terminal with emoji support.

## Use it

Either point Claude Code straight at this copy, or copy it into `~/.claude/` first:

    cp /home/daniel/AI/statusline/statusline.sh ~/.claude/statusline.sh

Then add to `~/.claude/settings.json`:

    "statusLine": {
      "type": "command",
      "command": "~/.claude/statusline.sh"
    }

Optional environment overrides: `GIT_CACHE_SECS` (default 10), `BRANCH_MAX_LEN` (default 30).
