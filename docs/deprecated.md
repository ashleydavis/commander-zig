# Deprecated

These features are deprecated in commander.js, which means they may go away in a future major version of Commander. commander.js keeps them for backwards compatibility, but new code should not use them.

This library started from commander.js 15.1.0 and has each deprecated feature that version still supports, in the Zig form its entry below gives. The exceptions are the RegExp parameter of `.option()`, because the Zig standard library has no regular expressions, and `.storeOptionsAsProperties()`, because Zig structs cannot gain fields at run time.

- [Deprecated](#deprecated)
    - [RegExp cmd.option() parameter](#regexp-cmdoption-parameter)
    - [noHelp](#nohelp)
    - [Callback to cmd.help() and cmd.outputHelp()](#callback-to-cmdhelp-and-cmdoutputhelp)
    - [cmd.on('--help')](#cmdon--help)
    - [cmd.on('command:\*')](#cmdoncommand)
    - [cmd.command('\*')](#cmdcommand)
    - [cmd.description(cmdDescription, argDescriptions)](#cmddescriptioncmddescription-argdescriptions)
    - [cmd.\_args](#cmd_args)
    - [cmd.addHelpCommand(string|boolean|undefined)](#cmdaddhelpcommandstringbooleanundefined)
    - [cmd.storeOptionsAsProperties()](#cmdstoreoptionsasproperties)
    - [cmd.combineFlagAndOptionalValue(false)](#cmdcombineflagandoptionalvaluefalse)
  - [Removed](#removed)
    - [Short option flag longer than a single character](#short-option-flag-longer-than-a-single-character)
    - [Default import of global Command object](#default-import-of-global-command-object)
    - [Import from `commander/esm.mjs`](#import-from-commanderesmmjs)

### RegExp cmd.option() parameter

The `.option()` method allowed a RegExp as the third parameter to restrict what values were accepted.

```js
program.option('-c,--coffee <type>', 'coffee', /short-white|long-black/);
```

Removed from README in Commander v3. Deprecated from Commander v7.

The newer functionality is the Option `.choices()` method, or using a custom option processing function.

This library has no RegExp parameter, because the Zig standard library has no regular expressions. It has the replacements as the `.choices` and `.parser` settings of `option`:

```zig
_ = program.option(gpa, "-c, --coffee <type>", "coffee", .{
    .choices = &.{ "short-white", "long-black" },
});
```

### noHelp

This was an option passed to `.command()` to hide the command from the built-in help:

```js
program.command('example', 'example command', { noHelp: true });
```

The option was renamed `hidden` in Commander v5.1. Deprecated from Commander v7.

This library has it as the `.no_help` setting of `command` and `add_command`, which hides the subcommand as `.hidden` does. Stand-alone executable subcommands, the form in the example above, are [not supported](faithfulness.md#not-supported), so here it is set on a subcommand with an action handler:

```zig
const example = program.command(gpa, "example", .{ .no_help = true });
```

The replacement is the `.hidden` setting:

```zig
const example = program.command(gpa, "example", .{ .hidden = true });
```

### Callback to cmd.help() and cmd.outputHelp()

These routines allowed a callback parameter to process the built-in help before display.

```js
program.outputHelp((text) => {
  return colors.red(text);
});
```

The newer approach is to directly access the built-in help text using `.helpInformation()`.

```js
console.error(colors.red(program.helpInformation()));
```

Deprecated from Commander v7.

This library has them as `output_help_with_callback` and `help_with_callback`. Zig has no closures, so the callback is a `commander.HelpCallback`: a function and a `context` pointer. The function gets the help text and returns the text to write, owned by the caller:

```zig
fn make_red(gpa: std.mem.Allocator, context: ?*anyopaque, text: []const u8) anyerror![]u8 {
    _ = context;
    return std.fmt.allocPrint(gpa, "\x1b[31m{s}\x1b[39m", .{text});
}

try program.output_help_with_callback(gpa, .{ .callback_fn = make_red });
```

The replacement is `help_information`, which returns the help text, owned by the caller, for the program to change and write:

```zig
const text = try program.help_information(gpa, .{});
defer gpa.free(text);
try stderr.interface.writeAll(text);
```

### cmd.on('--help')

This was the way to add custom help after the built-in help. From Commander v3.0.0 this used the custom long help option flags, if changed.

```js
program.on('--help', function() {
  console.log('')
  console.log('Examples:');
  console.log('  $ custom-help --help');
  console.log('  $ custom-help -h');
});
```

The replacement is `.addHelpText()`:

```js
program.addHelpText('after', `
Examples:
  $ custom-help --help
  $ custom-help -h`
);
```

Deprecated from Commander v7.

This library has `on`, and `output_help` emits the help option's long flag after the built-in help, as commander.js does, so `on(gpa, "--help", listener)` works. The replacement is `add_help_text`:

```zig
_ = program.add_help_text(gpa, .after, .{
    .text =
    \\
    \\Examples:
    \\  $ custom-help --help
    \\  $ custom-help -h
    ,
});
```

### cmd.on('command:*')

This was emitted when the command argument did not match a known subcommand (as part of the implementation of `.command('*')`).

One use was for adding an error for an unknown subcommand. An error is the default built-in behaviour.

A second related use was for making a suggestion for an unknown subcommand. The replacement built-in support is `.showSuggestionAfterError()`, or for custom behaviour catch the `commander.unknownCommand` error.

Deprecated from Commander v8.3.

This library emits `command:*` as commander.js does: `on(gpa, "command:*", listener)` works, and with a listener an unknown subcommand calls it in place of the error. The listener gets the operands and unknown arguments in `event_args.command`. Without a listener, an unknown subcommand is an error. `show_suggestion_after_error` turns the suggestion on or off. For custom behaviour, set the exit override and check for the `.unknown_command` code after `parse` returns `error.CommanderError`:

```zig
_ = program.exit_override(null);

_ = program.parse(gpa, argv, .{}) catch |err| switch (err) {
    error.CommanderError => {
        if (program.exit_error.?.code == .unknown_command) {
            // Custom behaviour for an unknown subcommand.
        }
        std.process.exit(program.exit_error.?.exit_code);
    },
    else => return err,
};
```

### cmd.command('*')

This was used to add a default command to the program.

```js
program
  .command('*')
  .action(() => console.log('List files by default...'));
```

You may pass a configuration option of `isDefault: true` when adding a command, whether using a subcommand with an action handler or a stand-alone executable subcommand.

```js
program
  .command('list', { isDefault: true })
  .action(() => console.log('List files by default...'));
```

Removed from README in Commander v5. Deprecated from Commander v8.3.

This library has `command("*")`, as commander.js does: when the program has no action and the first command-argument names no subcommand, the parse passes the command-arguments to the subcommand named `*`. The replacement is the `.is_default` setting of `command`:

```zig
_ = program
    .command(gpa, "list", .{ .is_default = true })
    .action(.{ .action_fn = list_files });
```

### cmd.description(cmdDescription, argDescriptions)

This was used to add command argument descriptions for the help.

```js
program
  .command('price <book>')
  .description('show price of book', {
    book: 'ISBN number for book'
  });
```

The new approach is to use the `.argument()` method.

```js
program
  .command('price')
  .description('show price of book')
  .argument('<book>', 'ISBN number for book');
```

Deprecated from Commander v8.

In this library `description` takes the description alone, and the argument descriptions go in the command's `args_description` field. When help lists the arguments, each argument without a description of its own takes the one `args_description` names for it:

```zig
const price = program
    .command(gpa, "price <book>", .{})
    .description("show price of book");
price.args_description = &.{
    .{ .name = "book", .description = "ISBN number for book" },
};
```

The replacement is `argument`:

```zig
_ = program
    .command(gpa, "price", .{})
    .description("show price of book")
    .argument(gpa, "<book>", "ISBN number for book", .{});
```

### cmd._args

This was always private, but was previously the only way to access the command `Argument` array.

```js
const registeredArguments = program._args;
```

The registered command arguments are accessible via `.registeredArguments`.

```js
const registeredArguments = program.registeredArguments;
```

Deprecated from Commander v11.

This library has it as `_args()`, which returns the registered command arguments:

```zig
const registered_arguments = program._args();
```

The registered command arguments are in the `registered_arguments` field:

```zig
const registered_arguments = program.registered_arguments.items;
```

### cmd.addHelpCommand(string|boolean|undefined)

This was originally used with a variety of parameters, but not by passing a Command object despite the "add" name.

```js
program.addHelpCommand('assist  [command]');
program.addHelpCommand('assist', 'show assistance');
program.addHelpCommand(false);

```

In new code you configure the help command with `.helpCommand()`. Or use `.addHelpCommand()` which takes a Command object, like `.addCommand()`.

```js
program.helpCommand('assist [command]');
program.helpCommand('assist', 'show assistance');
program.helpCommand(false);

program.addHelpCommand(new Command('assist').argument('[command]').description('show assistance'));
```

- Removed from README in Commander v12.
- Deprecated from Commander v12.

This library has `add_help_command`, which takes a `commander.AddHelpCommandInput`: `.command` for a command you construct, or `.settings` and `.enable` for the deprecated forms:

```zig
_ = program.add_help_command(gpa, .{ .settings = .{ .name_and_args = "assist  [command]" } });
_ = program.add_help_command(gpa, .{
    .settings = .{ .name_and_args = "assist", .description = "show assistance" },
});
_ = program.add_help_command(gpa, .{ .enable = false });
```

In new code you configure the help command with `help_command` and turn it on or off with `enable_help_command`, or pass a command to `add_help_command`, which takes ownership of it:

```zig
_ = program.help_command(gpa, .{ .name_and_args = "assist [command]" });
_ = program.help_command(gpa, .{ .name_and_args = "assist", .description = "show assistance" });
_ = program.enable_help_command(gpa, false);

_ = program.add_help_command(gpa, .{ .command = (try commander.Command.create(gpa, "assist"))
    .argument(gpa, "[command]", "", .{})
    .description("show assistance") });
```

### cmd.storeOptionsAsProperties()

Before Commander 7, the option values were stored as properties on the command. The command was passed to the action handler after the command-arguments. You could revert to the old behaviour to run unmodified legacy code by using `.storeOptionsAsProperties()`.

```js
program.storeOptionsAsProperties();
program.option('-d, --debug');
program.parse();
// Legacy code
if (program.debug) showDiagnostics();
```

Since Commander 7, the properties are stored separately. The options are available from a command using `.opts()`. The action handler is passed the options after the command-arguments, followed by the command.

```js
// New code
const options = program.opts();
if (options.debug) showDiagnostics();
```

See more in the Migration Tips for Commander v7.0.0 in the [CHANGELOG](https://github.com/tj/commander.js/blob/HEAD/CHANGELOG.md#700-2021-01-15) or online in the [Release Notes](https://github.com/tj/commander.js/releases/tag/v7.0.0).

- Removed from README in Commander v15.
- Deprecated from Commander v15.

This library has no `storeOptionsAsProperties`, because Zig structs cannot gain fields at run time. A program reads option values with `opts()` or `get_option_value`. An action reads them from the command it is passed:

```zig
if (program.get_option_value("debug")) |debug| {
    if (debug.boolean) show_diagnostics();
}
```

### cmd.combineFlagAndOptionalValue(false)

This was added in Commander v6 to ease upgrade path from older versions of Commander.

- Deprecated from Commander v15.

This library has it as `combine_flag_and_optional_value`. The setting is `true` by default:

```zig
_ = program.combine_flag_and_optional_value(false);
```

## Removed

commander.js removed these features before 15.1.0, so this library never had them.

### Short option flag longer than a single character

Short option flags like `-ws` were never supported, but the old README did not make this clear. The README states that short options are a single character.

- README updated in Commander v3.
- Deprecated from Commander v9.
- Throws an exception in Commander v13. Deprecated and gone!
- Replacement added in Commander v13.1 with support for dual long options, like `--ws, --workspace`.

In this library `option` records `error.OptionShortFlagTooLong` for a short flag like `-ws`, and `check_definition` and `parse` return it. It accepts dual long options like `--ws, --workspace`.

### Default import of global Command object

The default import was a global Command object.

```js
const program = require('commander');
```

The global Command object is exported as `program` from Commander v5, or import the Command object.

```js
const { program } = require('commander');
// or
const { Command } = require('commander');
const program = new Command()
```

- Removed from README in Commander v5.
- Deprecated from Commander v7.
- Removed from TypeScript declarations in Commander v8.
- Removed from CommonJS in Commander v12. Deprecated and gone!

This library exports a global Command object as `program`, as commander.js does from v5, or a program declares its own `Command`:

```zig
const commander = @import("commander");

const program = &commander.program;
defer program.deinit(gpa);
// or

var program: commander.Command = .{};
defer program.deinit(gpa);
_ = program.name("my-utility");
```

### Import from `commander/esm.mjs`

The first support for named imports required an explicit entry file.

```js
import { Command } from 'commander/esm.mjs';
```

Importing directly from the module is enough.

```js
import { Command } from 'commander';
```

- README updated in Commander v9. Deprecated from Commander v9.
- Deleted in Command v15. Deprecated and gone!

This library has one entry file, which a program imports with `@import("commander")`.
