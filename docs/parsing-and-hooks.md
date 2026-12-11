# Parsing life cycle and hooks

The processing starts with an array of args. Each command processes and removes the options it understands. It passes the remaining args to the next subcommand. The final command calls the action handler.

Starting with top-level command (program):

- parse options: parse recognised options (for this command) and remove from args
- parse env: look for environment variables (for this command), when `parse` was given `.environ_map`
- process implied: set any implied option values (for this command)
- if the first arg is a subcommand
    - call `.pre_subcommand` hooks
    - pass remaining arguments to subcommand, which processes them the same way

Once reach final (leaf) command:

- check for missing mandatory options
- check for conflicting options
- check for unknown options
- process remaining args as command-arguments
- call `.pre_action` hooks
- call action handler
- call `.post_action` hooks

Before it reads the args, `parse` returns the first error a declaration method recorded, as `check_definition` does (see [Options](guide.md#options)). A check that fails writes its error and ends the process with the exit code, as commander.js does. With [`exit_override`](guide.md#override-exit-and-output-handling) set, it calls the exit callback instead, and by default `parse` returns `error.CommanderError` with the reason in `program.exit_error`. An error a hook or action returns stops the parse too. `parse` returns it unchanged.

## Hooks

Add a hook with `hook`:

```zig
_ = program.hook(gpa, .pre_action, .{
    .context = &state,
    .hook_fn = profile_pre_action,
});
```

A hook function gets the allocator given to `parse`, its context, the command it was added to and a second command:

| Event | Second command |
| --- | --- |
| `.pre_action` | The command whose action is about to run. |
| `.post_action` | The command whose action has run. |
| `.pre_subcommand` | The subcommand about to be parsed. |

`.pre_action` hooks run from the program down to the final command, each command's hooks in the order they were added. `.post_action` hooks run in the reverse order. A `.pre_action` hook on the program runs for the action of any subcommand, which makes it the place for work every subcommand needs, such as opening a log or reading the global options.

`.pre_action` and `.post_action` hooks run only when an action runs. A parse that stops for help, the version or an error runs neither.

Example: [hook.zig](../examples/hook.zig)

## Parsing more than once

A command can be parsed again, for example in tests or in an interactive shell. Before each parse after the first, the command puts back the option values it had before its first parse and clears the results of the last parse, so values from one parse never appear in the next. Values a parse stored, such as `opts()` and `processed_args`, are valid until the next parse or `deinit`.
