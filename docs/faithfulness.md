# Faithfulness to commander.js

This library is a port of commander.js at commit `a5a7dc0` (version 15.1.0; see [upgrading.md](upgrading.md)). It behaves as commander.js does, with the API changed only where Zig needs a different form. One feature is left out on purpose, and a few do not apply to Zig.

- [Where the port is faithful](#where-the-port-is-faithful)
- [How the API was mapped to Zig](#how-the-api-was-mapped-to-zig)
- [Not supported](#not-supported)

## Where the port is faithful

- **Parsing:** the same rules for options, option-arguments, command-arguments, subcommands, default commands, aliases, global options, positional options and pass-through options.
- **Messages:** error messages, "Did you mean" suggestions, help text and help layout are the same text, character for character. The tests compare them with what commander.js prints.
- **Exit codes and error codes:** the same exit codes, and the same error codes, such as `commander.unknownOption`, through `commander.code_text`.
- **Hooks and events:** the same hook events and the same event names, such as `option:<name>` and `command:<name>`.
- **Deprecated features:** each deprecated feature commander.js 15.1.0 still supports, except the two listed in [deprecated.md](deprecated.md).
- **Tests:** the unit tests follow the commander.js tests in `tests/*.test.js`. Expected messages and help text are copied from commander.js.
- **Examples:** every commander.js example is ported, except the three for stand-alone executable subcommands. Each example's header comment names the commander.js example it ports and shows its command lines with their exact output.
- **Docs:** [guide.md](guide.md) is the commander.js README, section by section, in the same order. The other docs are the commander.js docs of the same name.

## How the API was mapped to Zig

| commander.js | Zig port | Why |
| --- | --- | --- |
| camelCase names: `addCommand`, `helpOption`, `isDefault` | snake_case: `add_command`, `help_option`, `is_default` | Zig naming style |
| getter and setter methods: `.name('pm')` and `.name()` | a setter with the commander.js name and a getter with `get_` in front: `name("pm")` and `get_name()`, `usage(text)` and `get_usage(gpa)` | Zig has no overloading on argument count |
| private fields a public method shares a name with, such as `_name`, `_description` and `_allowUnknownOption` | fields with the commander.js private name in snake_case: `_name`, `_description`, `_allow_unknown_option` | Zig forbids a field and a method with the same name |
| the private methods `_findCommand` and `_findOption` | the public functions `find_command(name)` and `find_option(arg)` | so a program and its tests can look up a subcommand or an option |
| chained calls: `.option(...).option(...)` | the same chain, started with `_ =` when it is a statement. Each method that returns `this` in commander.js returns its receiver. A method that fails, from an allocation failure or a definition error commander.js throws, records the error in the receiver's `first_error` field instead. Only the first error is kept, and every later declaration method on that receiver does nothing. `parse` returns the recorded error before it reads the command line, and `check_definition()` returns it without parsing | Zig returns errors instead of throwing, and a method that returns an error union cannot be chained |
| `.command()` returns the new subcommand | `command(gpa, ...)` returns the new subcommand, or the shared `commander.inert_command` when it cannot make one, such as when it cannot allocate. The parent records the error, and every method called on `inert_command` does nothing | a chain needs a command to call the next method on |
| `.addOption()`, `.addArgument()`, `.addCommand()`, `.addHelpOption()` and `.addHelpCommand()` keep the object they are given | `add_option`, `add_argument`, `add_command`, `add_help_option` and `add_help_command` take ownership of the object whatever happens. When they refuse it, they record the error and free the object | the method returns its receiver, so the caller gets no error to free the object on |
| memory managed by the garbage collector | an allocator passed to each call that allocates, such as `command(gpa, ...)`, and `deinit(gpa)` | Zig has no garbage collector |
| exceptions, such as a thrown `CommanderError` | Zig errors, such as `error.CommanderError`, with the details in `exit_error` | Zig has no exceptions |
| `process.exit()` | `std.process.exit()`, or `exit_override` to return instead | the same behaviour |
| closures for actions | a function that takes no context, and reads the program's state from where the program keeps it, such as a global variable | Zig functions cannot capture variables |
| closures for hooks, parsers and listeners | a function pointer and a `context` pointer | Zig functions cannot capture variables |
| option objects: `{ isDefault: true }` | structs with defaults: `.{ .is_default = true }` | Zig has no untyped objects |
| subclassing `Help`, `Command`, `Option` and `Argument` | function-pointer fields and the factories `help_factory`, `command_factory`, `option_factory` and `argument_factory` | Zig has no classes |
| `.configureHelp()` and `.configureOutput()` | `configure_help(Help)` and `configure_output(OutputConfiguration)`, with the getters `get_configure_help()` and `get_configure_output()`, which return a pointer to the configuration | settings are typed structs |
| `.configureOutput(config)` merges the properties it is given into the configuration | `configure_output` replaces the whole configuration. Change single fields through `get_configure_output()`, as in `program.get_configure_output().err = &writer;` | a Zig struct literal fills every field the caller leaves out with its default, so `configure_output` cannot tell which fields were given |
| `.helpOption(false)` and `.helpCommand(false)` | `enable_help_option(gpa, false)` and `enable_help_command(gpa, false)` | Zig has no parameter that takes either a string or a boolean |
| `.description(str, argsDescription)`, the deprecated second parameter | `description(text)`, with the argument descriptions in the field `args_description` | Zig has no optional parameters |
| JavaScript values: strings, numbers, booleans, arrays | the `commander.Value` union | Zig is statically typed |
| `parseInt` and `parseFloat` as option parsers | `commander.parsers.integer` and `commander.parsers.float` | Zig has no JavaScript number parsing |
| EventEmitter methods: `.on()`, `.emit()` and the rest | the same methods, taking `.{ .context, .listener_fn }` | closures again |
| `parse(argv, { from: 'node' })` and `{ from: 'user' }` | `.from = .process` and `.from = .user` | Zig has no Node |
| options read their environment variable from `process.env` in the parse | the program reads each option's variable and sets the option's `env_value` before `parse`; the parse uses it at the same point and with the same rules | a shared library reads no environment: its inputs are passed in |
| `getOutHasColors` and `getErrHasColors` read `NO_COLOR`, `FORCE_COLOR`, `CLICOLOR_FORCE` and whether each output is a terminal that shows colour | the program sets `output.color` to `.never`, `.always` or `.when_terminal`; `read_terminal_output` records whether each output is a terminal | a shared library reads no environment: its inputs are passed in |

## Not supported

### Stand-alone executable subcommands

commander.js can run a subcommand as a separate program: `.command('install', 'description')` makes `pm install` start the program `pm-install`. This port does not support that. It was removed on purpose, and later upgrades must not add it back. Each subcommand is a `command` or `add_command` with an action handler instead.

Left out with it:

- `.command(nameAndArgs, description, opts)`, the form that takes a description;
- the `executableFile` option and `.executableDir()`;
- finding and starting the program, and passing signals on to it;
- the error code `commander.executeSubCommandAsync` and the error's `nestedError`;
- the commander.js tests of executable subcommands and their fixture programs;
- the examples `pm`, `pm-install` and `pm-list.js`.

The examples `configure-help.js`, `help-centered.mjs` and `man-style-help.mjs` declare executable subcommands only to show them in help. Their ports declare the same subcommands with `command` and a description, so their help is the same.

### Features Zig cannot support

- **`.parseAsync()`, `async` actions and `async` hooks:** Zig has no promises. Actions and hooks are ordinary functions, and one that does asynchronous work waits for it with `std.Io` before it returns.
- **`.storeOptionsAsProperties()`:** Zig structs cannot gain fields at run time. Read option values with `opts()` or `get_option_value`.
- **The RegExp parameter of `.option()`:** the Zig standard library has no regular expressions. Use the `.choices` or `.parser` setting.

### Features that do not apply to Zig

- Electron detection and `from: 'electron'`;
- Node options such as `--harmony`;
- TypeScript typings and `ts-node`;
- `npm run-script`.
