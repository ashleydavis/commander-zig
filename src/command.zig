//
// Declares a command (the program, or one of its subcommands) and parses a command line against
// it: options, command-arguments, subcommands, help, the version option, hooks and actions. It is
// the Zig form of the commander.js `Command` class, and keeps its behaviour and its messages.
//

const std = @import("std");
const builtin = @import("builtin");
const arg_parser_module = @import("arg_parser.zig");
const argument_module = @import("argument.zig");
const commander_error_module = @import("commander_error.zig");
const help_module = @import("help.zig");
const option_module = @import("option.zig");
const option_flags_module = @import("option_flags.zig");
const suggest_similar_module = @import("suggest_similar.zig");
const terminal_module = @import("terminal.zig");
const terminal_text_module = @import("terminal_text.zig");
const use_color_module = @import("use_color.zig");
const value_module = @import("value.zig");

const Allocator = std.mem.Allocator;
const ArgParser = arg_parser_module.ArgParser;
const Argument = argument_module.Argument;
const ArgumentConfig = argument_module.ArgumentConfig;
const CommanderError = commander_error_module.CommanderError;
const Diagnostic = arg_parser_module.Diagnostic;
const ErrorCode = commander_error_module.ErrorCode;
const Help = help_module.Help;
const Option = option_module.Option;
const OptionConfig = option_module.OptionConfig;
const Value = value_module.Value;
const ValueSource = value_module.ValueSource;
const assert = std.debug.assert;

//
// Mistakes in how a program declares its commands, found when the declaration is made, as
// commander.js throws them from its declaration methods. Zig errors carry no text, so the command
// whose function failed holds the commander.js message for it in `definition_error`, and writes
// it to its error output. `WriteFailed` is that write failing. The declaration methods return the
// command so calls chain, so they record the first of these errors in `Command.first_error`
// instead of returning it; `Command.check_definition` and `Command.parse` return it.
//
pub const DefinitionError = error{
    //
    // `command` could not make the subcommand it was asked for, and returned `inert_command`.
    // The parent's `first_error` says why.
    //
    CommandNotCreated,

    //
    // An option uses a flag another option of the same command already uses.
    //
    OptionFlagConflict,

    //
    // A subcommand name or alias is already used by another subcommand.
    //
    CommandNameConflict,

    //
    // A command passed to `add_command` has no name.
    //
    CommandNameMissing,

    //
    // An alias is the same as the command's own name.
    //
    CommandAliasSameAsName,

    //
    // An argument was added after a variadic argument, which takes every remaining operand.
    //
    ArgumentVariadicNotLast,

    //
    // A required argument has a default but no parser, so the default can never be used.
    //
    ArgumentDefaultNeverUsed,

    //
    // `pass_through_options` is on for a subcommand whose parent does not have
    // `enable_positional_options` on, so the parent would take the subcommand's options.
    //
    PassThroughWithoutPositionalOptions,
} || option_flags_module.OptionFlagsError || Allocator.Error || std.Io.Writer.Error;

//
// The error `parse` returns when it stops early, for help, the version or a user error, and the
// command has an exit override that returns it (see `Command.exit_override`). The details are in
// `Command.exit_error` of the command that was parsed.
//
pub const ParseError = error{CommanderError};

//
// The commander.js message for a subcommand with `pass_through_options` on under a parent
// without `enable_positional_options`, given the subcommand's name. `add_command` and
// `pass_through_options` both report it.
//
pub const pass_through_error_format = "passThroughOptions cannot be used for '{s}' without " ++
    "turning on enablePositionalOptions for parent command(s)";

//
// A map from option attribute name to value. Keys and lists are owned by the command.
//
pub const OptionValueMap = std.StringArrayHashMapUnmanaged(Value);

//
// A map from option attribute name to where its value came from. Keys are owned by the command.
//
pub const OptionSourceMap = std.StringArrayHashMapUnmanaged(?ValueSource);

//
// The function a command runs when it is the command the user chose. It gets the allocator the
// parse was given, for what it allocates and for calls such as `report_error`, the I/O the parse
// was given, and the command.
// It reads the command-arguments from `command.processed_args` and the options from
// `command.opts()` or `command.get_option_value`. It is the Zig form of `.action()`.
//
// Zig functions are not closures and an action takes no context, so an action that needs the
// program's state reads it from where the program keeps it, such as a global variable.
//
pub const Action = *const fn (gpa: Allocator, io: std.Io, command: *Command) anyerror!void;

//
// The points in a parse where a hook can run.
//
pub const HookEvent = enum {
    //
    // Before a subcommand of the hooked command is parsed and dispatched.
    //
    pre_subcommand,

    //
    // Before the action of the hooked command or one of its subcommands runs.
    //
    pre_action,

    //
    // After the action of the hooked command or one of its subcommands runs.
    //
    post_action,
};

//
// A hook: a function run at a point in the parse, and the context it reads. The function gets
// the command the hook was added to and the command being run (for `pre_subcommand`, the
// subcommand about to be dispatched), and the allocator the parse was given. It is the Zig form
// of `.hook()`.
//
pub const Hook = struct {
    //
    // Data the hook reads or fills in. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function to run.
    //
    hook_fn: *const fn (
        gpa: Allocator,
        io: std.Io,
        context: ?*anyopaque,
        this_command: *Command,
        action_command: *Command,
    ) anyerror!void,
};

//
// A hook added to a command, with the event it runs at.
//
pub const HookEntry = struct {
    //
    // When the hook runs.
    //
    event: HookEvent,

    //
    // What runs.
    //
    hook: Hook,
};

//
// The function a command calls in place of ending the process when a parse stops for help, the
// version or an error, with the context it reads. It gets the reason in `exit_error` after the
// output has been written. Returning an error stops the parse with that error; returning without
// one lets the process end with `exit_error.exit_code`, as commander.js calls `process.exit()`
// when its callback returns. It is the Zig form of the callback `.exitOverride()` takes.
//
pub const ExitCallback = struct {
    //
    // Data the callback reads or fills in. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function to call.
    //
    callback_fn: *const fn (
        gpa: Allocator,
        context: ?*anyopaque,
        exit_error: *const CommanderError,
    ) anyerror!void,
};

//
// Where extra help text is written, relative to the built-in help.
//
pub const HelpTextPosition = enum {
    //
    // Before the help of this command and of every subcommand.
    //
    before_all,

    //
    // Before the help of this command.
    //
    before,

    //
    // After the help of this command.
    //
    after,

    //
    // After the help of this command and of every subcommand.
    //
    after_all,
};

//
// What a help text function and a help event listener are told: whether help is going to the
// error output, whether that output shows colour, and which command's help is being shown. It is
// the commander.js `HelpTextEventContext`, with `has_colors` holding what its `write` closure
// captures.
//
pub const HelpTextContext = struct {
    //
    // Help is written to the error output because of an error.
    //
    is_error: bool,

    //
    // The output help goes to shows colour, as its `get_out_has_colors` or `get_err_has_colors`
    // returned when help output started. When false, `write` removes colour codes.
    //
    has_colors: bool,

    //
    // The command whose help is shown.
    //
    command: *Command,

    //
    // Writes `text` where the help goes, and flushes it: the command's error output when
    // `is_error` is set, its standard output otherwise. Colour codes are removed with the
    // output's `strip_color` when `has_colors` is false. A help event listener calls it to add
    // text to the help, as a commander.js listener calls `context.write`.
    //
    pub fn write(help_context: HelpTextContext, gpa: Allocator, text: []const u8) anyerror!void {
        const command_value = help_context.command;
        var writer = command_value.output.out.?;
        if (help_context.is_error) {
            writer = command_value.output.err.?;
        }
        if (help_context.has_colors) {
            try writer.writeAll(text);
        } else {
            const stripped = try command_value.__strip_color(gpa, text);
            defer gpa.free(stripped);

            try writer.writeAll(stripped);
        }
        try writer.flush();
    }
};

//
// Extra help text: fixed text, or a function that returns text built when help is shown.
//
pub const HelpText = union(enum) {
    //
    // Text written as given.
    //
    text: []const u8,

    //
    // A function returning the text, with its context. The returned text is borrowed and must
    // stay valid until help is written; an empty string writes nothing.
    //
    generator: struct {
        context: ?*anyopaque = null,
        text_fn: *const fn (context: ?*anyopaque, help_context: HelpTextContext) []const u8,
    },
};

//
// The operands and unknown arguments a `command:<name>` or `command:*` event carries, as
// commander.js emits them. Both lists are borrowed for the length of the call.
//
pub const CommandEventArgs = struct {
    //
    // The operands the command was left with: its command-arguments, or for `command:*` the
    // unknown subcommand name and what follows it.
    //
    operands: []const []const u8,

    //
    // The first unknown option and everything after it.
    //
    unknown: []const []const u8,
};

//
// The arguments an event is emitted with. commander.js passes a varying number of arguments to
// `emit`; Zig has no varargs, so each argument list commander.js emits is one case.
//
pub const EventArgs = union(enum) {
    //
    // No arguments. commander.js emits `option:<name>` and `optionEnv:<name>` this way for an
    // option that takes no value, and the deprecated help flag event, such as `--help`.
    //
    none,

    //
    // One option value: the option-argument text, or null for an option with an optional value
    // given without one, as commander.js passes `null`.
    //
    option_value: ?[]const u8,

    //
    // The operands and unknown arguments, for `command:<name>` and `command:*`.
    //
    command: CommandEventArgs,

    //
    // The help context, for `beforeAllHelp`, `beforeHelp`, `afterHelp` and `afterAllHelp`.
    //
    help: HelpTextContext,
};

//
// A function `on` adds to a command, with the context it reads. It gets the allocator the
// emitting call was given, its context, the command that emitted the event (the `this` of a
// commander.js listener) and the event's arguments. An error it returns stops the emitting call,
// as a listener's `throw` does in commander.js.
//
pub const EventListener = struct {
    //
    // Data the listener reads or fills in. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function to call.
    //
    listener_fn: *const fn (
        gpa: Allocator,
        context: ?*anyopaque,
        command: *Command,
        event_args: EventArgs,
    ) anyerror!void,
};

//
// A listener on a command's event list: one added with `on`, or one of those commander.js adds
// itself. commander.js adds its own as closures; each case here holds what that closure
// captures, so the listeners keep the order they were added in.
//
pub const Listener = union(enum) {
    //
    // A function added with `on`.
    //
    event_listener: EventListener,

    //
    // The `option:<name>` listener `add_option` adds: stores the option's value from the command
    // line.
    //
    option_value: *Option,

    //
    // The `optionEnv:<name>` listener `add_option` adds for an option with an environment
    // variable: stores the option's value from the environment.
    //
    option_env_value: *Option,

    //
    // The `option:<name>` listener `version` adds: writes this version text and stops the parse.
    //
    version_output: []const u8,

    //
    // The `<position>Help` listener `add_help_text` adds: writes this text.
    //
    help_text: HelpText,
};

//
// A listener added to a command, with the name of the event it listens to.
//
pub const ListenerEntry = struct {
    //
    // The event name, such as `option:verbose`. Owned.
    //
    event_name: []u8,

    //
    // What is called when the event is emitted.
    //
    listener: Listener,

    //
    // For a listener added with `once`, a number no other listener of the command has, so
    // `emit` removes this entry and no other before calling it, as each EventEmitter `.once()`
    // wraps the listener in a function of its own. Null for other listeners.
    //
    once_id: ?u64 = null,
};

//
// Writes an error message to the error output. The default, `default_output_error`, writes it
// unchanged; a program can colour it, as `outputError` does in commander.js.
//
pub const ErrorWriter = struct {
    //
    // Data the function reads. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function that writes `message` to `writer`.
    //
    write_fn: *const fn (
        context: ?*anyopaque,
        message: []const u8,
        writer: *std.Io.Writer,
    ) std.Io.Writer.Error!void,
};

//
// Writes `message` to `writer` unchanged. It is the commander.js default `outputError`, and the
// default `output_error`; a replacement can call it to write its own text.
//
pub fn default_output_error(
    context: ?*anyopaque,
    message: []const u8,
    writer: *std.Io.Writer,
) std.Io.Writer.Error!void {
    _ = context;
    try writer.writeAll(message);
}

//
// Returns the width help wraps to on one output, or null when the output has none of its own,
// with the context it reads. It gets the output configuration it belongs to, as a commander.js
// `getOutHelpWidth` is called on the configuration object. It is the Zig form of
// `getOutHelpWidth` and `getErrHelpWidth`.
//
pub const HelpWidthGetter = struct {
    //
    // Data the function reads. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function that returns the width.
    //
    get_fn: *const fn (
        context: ?*anyopaque,
        output: *const OutputConfiguration,
    ) anyerror!?usize,
};

//
// Returns whether one output shows colour, with the context it reads. It gets the output
// configuration it belongs to, as `HelpWidthGetter` does. It is the Zig form of
// `getOutHasColors` and `getErrHasColors`.
//
pub const HasColorsGetter = struct {
    //
    // Data the function reads. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function that returns whether the output shows colour.
    //
    get_fn: *const fn (
        context: ?*anyopaque,
        output: *const OutputConfiguration,
    ) anyerror!bool,
};

//
// Removes colour codes from text written to an output without colour, with the context it reads.
// It returns the text owned by the caller. It is the Zig form of `stripColor`.
//
pub const ColorStripper = struct {
    //
    // Data the function reads. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function that returns `text` without colour codes.
    //
    strip_fn: *const fn (
        gpa: Allocator,
        context: ?*anyopaque,
        text: []const u8,
    ) anyerror![]u8,
};

//
// Where a command writes help, the version and errors, and how. Each function field holds the
// commander.js default, a public `default_...` function, until a program replaces it, as
// `.configureOutput()` replaces the functions it is given. Subcommands copy it when they are
// created, so configure it on the program before adding subcommands. It is the Zig form of
// `.configureOutput()`.
//
pub const OutputConfiguration = struct {
    //
    // Where help and the version go: commander.js `writeOut`. Required before parsing.
    //
    out: ?*std.Io.Writer = null,

    //
    // Where errors, and help shown because of an error, go: commander.js `writeErr`. Required
    // before parsing.
    //
    err: ?*std.Io.Writer = null,

    //
    // Writes error messages to `err`.
    //
    output_error: ErrorWriter = .{
        .write_fn = default_output_error,
    },

    //
    // Returns the width help wraps to on `out`.
    //
    get_out_help_width: HelpWidthGetter = .{
        .get_fn = default_get_out_help_width,
    },

    //
    // Returns the width help wraps to on `err`.
    //
    get_err_help_width: HelpWidthGetter = .{
        .get_fn = default_get_err_help_width,
    },

    //
    // Returns whether `out` shows colour. When it does not, colour codes are removed from help.
    //
    get_out_has_colors: HasColorsGetter = .{
        .get_fn = default_get_out_has_colors,
    },

    //
    // Returns whether `err` shows colour. When it does not, colour codes are removed from help.
    //
    get_err_has_colors: HasColorsGetter = .{
        .get_fn = default_get_err_has_colors,
    },

    //
    // Removes colour codes from help written to an output without colour.
    //
    strip_color: ColorStripper = .{
        .strip_fn = default_strip_color,
    },

    //
    // The column count of the program's standard output when it is a terminal, which the default
    // `get_out_help_width` returns. Null when it is not a terminal. `read_terminal_output` fills
    // it in.
    //
    out_columns: ?usize = null,

    //
    // The column count of the program's error output when it is a terminal, which the default
    // `get_err_help_width` returns. Null when it is not a terminal.
    //
    err_columns: ?usize = null,

    //
    // Whether the program's standard output is a terminal, which the default
    // `get_out_has_colors` reads.
    //
    out_is_terminal: bool = false,

    //
    // Whether the program's error output is a terminal, which the default `get_err_has_colors`
    // reads.
    //
    err_is_terminal: bool = false,

    //
    // The environment the default colour functions read, such as `init.environ_map` in `main`.
    // Null makes them read no variables.
    //
    environ_map: ?*const std.process.Environ.Map = null,
};

//
// Fills in what `output` records about the program's standard output and error output: whether
// each is a terminal and, when it is, its column count. The default width and colour functions
// read them, as commander.js reads `process.stdout.columns` and `isTTY`.
//
pub fn read_terminal_output(io: std.Io, output: *OutputConfiguration) std.Io.Cancelable!void {
    output.out_is_terminal = try std.Io.File.stdout().isTty(io);
    output.err_is_terminal = try std.Io.File.stderr().isTty(io);
    output.out_columns = try terminal_module.terminal_columns(io, std.Io.File.stdout());
    output.err_columns = try terminal_module.terminal_columns(io, std.Io.File.stderr());
}

//
// Returns the column count of the program's standard output when it is a terminal, otherwise
// null, from `output.out_columns`. It is the commander.js default `getOutHelpWidth`.
//
pub fn default_get_out_help_width(
    context: ?*anyopaque,
    output: *const OutputConfiguration,
) anyerror!?usize {
    _ = context;
    return output.out_columns;
}

//
// Returns the column count of the program's error output when it is a terminal, otherwise null,
// from `output.err_columns`. It is the commander.js default `getErrHelpWidth`.
//
pub fn default_get_err_help_width(
    context: ?*anyopaque,
    output: *const OutputConfiguration,
) anyerror!?usize {
    _ = context;
    return output.err_columns;
}

//
// Returns whether the program's standard output shows colour: what the colour environment
// variables force (see `use_color`), otherwise whether it is a terminal with colour (see
// `terminal.has_colors`). It is the commander.js default `getOutHasColors`. It reads
// `output.environ_map` and `output.out_is_terminal`.
//
pub fn default_get_out_has_colors(
    context: ?*anyopaque,
    output: *const OutputConfiguration,
) anyerror!bool {
    _ = context;
    return output_has_colors(output, output.out_is_terminal);
}

//
// Returns whether the program's error output shows colour, as `default_get_out_has_colors` does
// for the standard output. It is the commander.js default `getErrHasColors`.
//
pub fn default_get_err_has_colors(
    context: ?*anyopaque,
    output: *const OutputConfiguration,
) anyerror!bool {
    _ = context;
    return output_has_colors(output, output.err_is_terminal);
}

//
// Returns whether an output shows colour, for the default colour functions: commander.js
// `useColor() ?? (stream.isTTY && stream.hasColors())`, reading `output.environ_map`, with
// `is_terminal` saying whether the output is a terminal.
//
pub fn output_has_colors(output: *const OutputConfiguration, is_terminal: bool) bool {
    if (output.environ_map) |environ_map| {
        if (use_color_module.use_color(environ_map)) |is_color_forced| {
            return is_color_forced;
        }
    }
    if (!is_terminal) {
        return false;
    }
    return terminal_module.has_colors(output.environ_map, builtin.os.tag);
}

//
// Returns `text` without ANSI escape sequences. It is the commander.js default `stripColor`,
// which uses Node's `stripVTControlCharacters`. Returns a string owned by the caller.
//
pub fn default_strip_color(gpa: Allocator, context: ?*anyopaque, text: []const u8) anyerror![]u8 {
    _ = context;
    return terminal_text_module.strip_vt_control_characters(gpa, text);
}

//
// Makes the command `create_command` returns, with the context it reads. It gets the command
// `create_command` was called on, as a commander.js `createCommand` override gets `this`. It
// returns a command made with `Command.create`, owned by the caller. It is the Zig form of
// overriding `createCommand`.
//
pub const CommandFactory = struct {
    //
    // Data the function reads. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function that makes the command.
    //
    create_fn: *const fn (
        gpa: Allocator,
        context: ?*anyopaque,
        command: *Command,
        name: []const u8,
    ) DefinitionError!*Command,
};

//
// Makes a command with `Command.create`. It is the commander.js default `createCommand`.
//
pub fn default_create_command(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    name: []const u8,
) DefinitionError!*Command {
    _ = context;
    _ = command;
    return Command.create(gpa, name);
}

//
// Makes the option `create_option` returns, with the context it reads. It gets the command
// `create_option` was called on. It returns an option made with `Option.create`, owned by the
// caller. It is the Zig form of overriding `createOption`.
//
pub const OptionFactory = struct {
    //
    // Data the function reads. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function that makes the option.
    //
    create_fn: *const fn (
        gpa: Allocator,
        context: ?*anyopaque,
        command: *Command,
        flags: []const u8,
        description: []const u8,
    ) DefinitionError!*Option,
};

//
// Makes an option with `Option.create`. It is the commander.js default `createOption`.
//
pub fn default_create_option(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    flags: []const u8,
    description: []const u8,
) DefinitionError!*Option {
    _ = context;
    _ = command;
    return Option.create(gpa, flags, description);
}

//
// Makes the argument `create_argument` returns, with the context it reads. It gets the command
// `create_argument` was called on. It returns an argument made with `Argument.create`, owned by
// the caller. It is the Zig form of overriding `createArgument`.
//
pub const ArgumentFactory = struct {
    //
    // Data the function reads. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function that makes the argument.
    //
    create_fn: *const fn (
        gpa: Allocator,
        context: ?*anyopaque,
        command: *Command,
        name: []const u8,
        description: []const u8,
    ) DefinitionError!*Argument,
};

//
// Makes an argument with `Argument.create`. It is the commander.js default `createArgument`.
//
pub fn default_create_argument(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    name: []const u8,
    description: []const u8,
) DefinitionError!*Argument {
    _ = context;
    _ = command;
    return Argument.create(gpa, name, description);
}

//
// Makes the `Help` that `create_help` returns, with the context it reads. It gets the command
// `create_help` was called on. It is the Zig form of overriding `createHelp`, which a program
// uses to lay out the help of every command it makes the same way.
//
pub const HelpFactory = struct {
    //
    // Data the function reads. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The function that makes the `Help`.
    //
    create_fn: *const fn (context: ?*anyopaque, command: *const Command) Help,
};

//
// Returns a copy of the command's `help_configuration`. It is the commander.js default
// `createHelp`, which copies the `configureHelp()` settings onto a new `Help`.
//
pub fn default_create_help(context: ?*anyopaque, command: *const Command) Help {
    _ = context;
    return command.help_configuration;
}

//
// What a command writes to an output, worked out once for each piece of output: whether it is
// the error output, whether that shows colour, and its width. It is the commander.js
// `_getOutputContext` result, without the `write` closure, which `HelpTextContext.write` is.
//
pub const OutputContext = struct {
    //
    // The output is the error output.
    //
    is_error: bool,

    //
    // The output shows colour.
    //
    has_colors: bool,

    //
    // The output's width, or null when it has none.
    //
    help_width: ?usize,
};

//
// What to write after an error message.
//
pub const ShowHelpAfterError = union(enum) {
    //
    // Only the error message.
    //
    disabled,

    //
    // The error message, then the command's help.
    //
    help,

    //
    // The error message, then this text, such as "(add --help for additional information)".
    //
    message: []const u8,
};

//
// The settings `help_option` makes a help option from, as commander.js `helpOption(flags,
// description)` takes them.
//
pub const HelpOptionSettings = struct {
    //
    // Its flags. Null uses `-h, --help`.
    //
    flags: ?[]const u8 = null,

    //
    // Its description in help. Null uses "display help for command".
    //
    description: ?[]const u8 = null,

    //
    // The heading it is listed under in help, as an option passed to commander.js
    // `addHelpOption` can carry. Null lists it under the command's options group when `flags` or
    // `description` is given, and under "Options:" otherwise, as commander.js does.
    //
    help_group: ?[]const u8 = null,
};

//
// A command's help option, as commander.js keeps it in `_helpOption`.
//
pub const HelpOptionState = union(enum) {
    //
    // The default help option, made the first time it is needed.
    //
    lazy,

    //
    // Turned off with `enable_help_option(false)`.
    //
    disabled,

    //
    // The help option made by `help_option` or when first needed. Borrowed: the command that
    // made it keeps it in `made_help_options`, and subcommands that copied this command's
    // settings share it, as they share the commander.js object.
    //
    made: *Option,
};

//
// The settings `help_command` makes a help command from, as commander.js `helpCommand(nameAndArgs,
// description)` takes them.
//
pub const HelpCommandSettings = struct {
    //
    // Its name and arguments. Null uses `help [command]`.
    //
    name_and_args: ?[]const u8 = null,

    //
    // Its description in help. Null uses "display help for command".
    //
    description: ?[]const u8 = null,

    //
    // The heading it is listed under in help, as a command passed to commander.js
    // `addHelpCommand` can carry. Null lists it under the command's commands group when
    // `name_and_args` or `description` is given, and under "Commands:" otherwise, as commander.js
    // does.
    //
    help_group: ?[]const u8 = null,
};

//
// What `add_help_command` takes, as commander.js `.addHelpCommand()` takes a `Command`, or in its
// deprecated forms a boolean or a name with a description.
//
pub const AddHelpCommandInput = union(enum) {
    //
    // The help command, made with `create_command` or `Command.create`. The command takes
    // ownership of it.
    //
    command: *Command,

    //
    // Turns the help command on or off, as the deprecated `.addHelpCommand(boolean)` does.
    //
    enable: bool,

    //
    // Makes the help command from a name and description, as the deprecated
    // `.addHelpCommand(nameAndArgs, description)` and `.addHelpCommand()` do.
    //
    settings: HelpCommandSettings,
};

//
// A function that changes the help text before `output_help_with_callback` writes it, with the
// context it reads, as the deprecated callback passed to commander.js `.outputHelp(cb)` and
// `.help(cb)`.
//
pub const HelpCallback = struct {
    //
    // Data the function reads. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // Returns the text to write in place of `text`, which it borrows. Returns a string owned by
    // the caller.
    //
    callback_fn: *const fn (
        gpa: Allocator,
        context: ?*anyopaque,
        text: []const u8,
    ) anyerror![]u8,
};

//
// One entry of `Command.args_description`: the description help shows for the command-argument
// named `name`, as one property of the object commander.js `.description(str, argsDescription)`
// takes.
//
pub const ArgumentDescription = struct {
    //
    // The argument's name without brackets or dots, such as `file` for `<file...>`. Borrowed.
    //
    name: []const u8,

    //
    // The argument's description in help. Borrowed.
    //
    description: []const u8,
};

//
// Settings for a subcommand, applied when it is added.
//
pub const CommandConfig = struct {
    //
    // The subcommand runs when no subcommand is named.
    //
    is_default: bool = false,

    //
    // The subcommand is left out of help.
    //
    hidden: bool = false,

    //
    // The subcommand is left out of help, as `hidden` does. It is the commander.js `noHelp`
    // setting, the deprecated name of `hidden`, kept so programs ported from older commander.js
    // code keep working.
    //
    no_help: bool = false,
};

//
// Settings for the version option.
//
pub const VersionConfig = struct {
    //
    // Its flags.
    //
    flags: []const u8 = "-V, --version",

    //
    // Its description in help.
    //
    description: []const u8 = "output the version number",
};

//
// How `parse` reads the argument list.
//
pub const ParseFrom = enum {
    //
    // The list is the program's own argument list: the first entry is the program path, and
    // the user's arguments follow. This is the Zig form of commander.js `from: 'node'`.
    //
    process,

    //
    // The list holds only the user's arguments.
    //
    user,
};

//
// Options for `parse`.
//
pub const ParseOptions = struct {
    //
    // How to read the argument list.
    //
    from: ParseFrom = .process,

    //
    // The environment that options with `env` read. Null reads no environment variables.
    //
    environ_map: ?*const std.process.Environ.Map = null,
};

//
// Options for `report_error`.
//
pub const ErrorOptions = struct {
    //
    // The exit code to report. Zero reports 1, as commander.js `exitCode || 1` does.
    //
    exit_code: u8 = 1,

    //
    // The reason to report.
    //
    code: ErrorCode = .@"error",

    //
    // A code of the program's own, such as `my.custom.error`, reported in `exit_error` as
    // `custom_code`. Borrowed: it must outlive the error.
    //
    custom_code: ?[]const u8 = null,
};

//
// The result of `parse_options`: the operands and the unknown arguments, in order. Both lists
// are owned; the strings are borrowed from the argument list.
//
pub const ParsedArguments = struct {
    //
    // Arguments that are not options or option values.
    //
    operands: std.ArrayList([]const u8) = .empty,

    //
    // The first unknown option and everything after it.
    //
    unknown: std.ArrayList([]const u8) = .empty,

    //
    // Frees both lists.
    //
    pub fn deinit(parsed: *ParsedArguments, gpa: Allocator) void {
        parsed.operands.deinit(gpa);
        parsed.unknown.deinit(gpa);
    }
};

//
// The option values and the name a command had before its first parse, so a second parse starts
// from the same place.
//
pub const SavedState = struct {
    //
    // The command name.
    //
    name: []const u8,

    //
    // The option values. Owned.
    //
    option_values: OptionValueMap,

    //
    // The option value sources. Owned.
    //
    option_value_sources: OptionSourceMap,
};

//
// How a value reaches `__handle_option_value`.
//
pub const RawOptionValue = union(enum) {
    //
    // The option takes no value. A parser is still called, as commander.js calls it with
    // `undefined`, which is how a counter such as `-vvv` works.
    //
    flag,

    //
    // The option takes an optional value and none was given.
    //
    missing,

    //
    // The option-argument text.
    //
    text: []const u8,
};

//
// The parse settings passed down while a command line is parsed.
//
pub const ParseContext = struct {
    //
    // The environment that options with `env` read.
    //
    environ_map: ?*const std.process.Environ.Map,
};

//
// A command. Declare the program as a `Command` value, add options, arguments and subcommands,
// configure its output, then call `parse`. The declaration methods return the command, or
// `command` the new subcommand, so calls chain as in commander.js; a method that fails records
// the error in `first_error`, which `check_definition` and `parse` return. Strings given to a
// command (names, descriptions, flags and the argument list) are borrowed and must outlive it.
// Free it with `deinit`, which frees its subcommands, options and arguments.
//
pub const Command = struct {
    //
    // The command's name, shown in usage and used to match a subcommand on the command line.
    // The program's name defaults to the file name of its executable.
    // Set it with `name`; read it with `get_name`. The field has commander.js's own private
    // name because the method takes the public one.
    //
    _name: []const u8 = "",

    //
    // What the command does, shown in its help.
    // Set it with `description`; read it with `get_description`.
    //
    _description: []const u8 = "",

    //
    // Descriptions of command-arguments by argument name, the second parameter of the
    // deprecated commander.js `.description(str, argsDescription)`. When help lists the
    // arguments, each argument without a description of its own takes the one named here, as
    // commander.js `visibleArguments` does. Borrowed. The `argument` description parameter
    // replaces it.
    //
    args_description: []const ArgumentDescription = &.{},

    //
    // A short description, shown in its parent's list of subcommands instead of the description.
    // Set it with `summary`; read it with `get_summary`.
    //
    _summary: []const u8 = "",

    //
    // Usage text that replaces the generated `[options] [command] <args>`.
    // Set it with `usage`.
    //
    custom_usage: ?[]const u8 = null,

    //
    // The version text written by the version option.
    //
    version_text: ?[]const u8 = null,

    //
    // The version option, owned through `options`.
    //
    version_option: ?*Option = null,

    //
    // Other names the command is known by. Owned list of borrowed names.
    //
    _aliases: std.ArrayList([]const u8) = .empty,

    //
    // The command is left out of its parent's help.
    //
    hidden: bool = false,

    //
    // The heading the command is listed under in its parent's help.
    //
    help_group_heading: ?[]const u8 = null,

    //
    // The heading given to subcommands added from now on that do not set their own.
    //
    commands_group_heading: ?[]const u8 = null,

    //
    // The heading given to options added from now on that do not set their own.
    //
    options_group_heading: ?[]const u8 = null,

    //
    // The subcommands. Owned.
    //
    commands: std.ArrayList(*Command) = .empty,

    //
    // The options. Owned.
    //
    options: std.ArrayList(*Option) = .empty,

    //
    // The declared command-arguments. Owned.
    //
    registered_arguments: std.ArrayList(*Argument) = .empty,

    //
    // The command this is a subcommand of.
    //
    parent: ?*Command = null,

    //
    // The subcommand run when no subcommand is named.
    //
    default_command_name: ?[]const u8 = null,

    //
    // The function run when this command is chosen.
    //
    action_handler: ?Action = null,

    //
    // The hooks. Owned.
    //
    hooks: std.ArrayList(HookEntry) = .empty,

    //
    // The event listeners, in the order they were added: those added with `on`, and those
    // `add_option`, `version` and `add_help_text` add, as commander.js keeps them all on its
    // EventEmitter. Owned.
    //
    listeners: std.ArrayList(ListenerEntry) = .empty,

    //
    // How many listeners `once` has added, which gives each its `once_id`.
    //
    once_count: u64 = 0,

    //
    // Unknown options are treated as operands instead of being an error.
    // Set it with `allow_unknown_option`.
    //
    _allow_unknown_option: bool = false,

    //
    // More operands than declared arguments is allowed instead of being an error.
    // Set it with `allow_excess_arguments`.
    //
    _allow_excess_arguments: bool = false,

    //
    // A short flag with an optional value takes the rest of its word as the value: `-d80`.
    // Set it with `combine_flag_and_optional_value`.
    //
    _combine_flag_and_optional_value: bool = true,

    //
    // Program options are recognised only before the subcommand, so subcommands can reuse them.
    // Set it with `enable_positional_options`.
    //
    _enable_positional_options: bool = false,

    //
    // Options after the first operand are passed on as operands, for programs that run another
    // program with its own options. Set it with `pass_through_options`.
    //
    _pass_through_options: bool = false,

    //
    // What to write after an error message.
    // Set it with `show_help_after_error`.
    //
    _show_help_after_error: ShowHelpAfterError = .disabled,

    //
    // Unknown options and commands get a "(Did you mean ...?)" suggestion.
    // Set it with `show_suggestion_after_error`.
    //
    _show_suggestion_after_error: bool = true,

    //
    // Where and how output is written.
    //
    output: OutputConfiguration = .{},

    //
    // How help is laid out, and the functions that lay it out. It is the Zig form of
    // `.configureHelp()`; `create_help` copies it for each help output.
    //
    help_configuration: Help = .{},

    //
    // Makes the commands `create_command` returns: subcommands added with `command` and the help
    // command. It is not copied to subcommands; a replacement sets it on the commands it makes,
    // as a commander.js subclass's `createCommand` returns the subclass.
    //
    command_factory: CommandFactory = .{
        .create_fn = default_create_command,
    },

    //
    // Makes the options `create_option` returns: options added with `option` and
    // `required_option`, the version option and the help option.
    //
    option_factory: OptionFactory = .{
        .create_fn = default_create_option,
    },

    //
    // Makes the arguments `create_argument` returns: arguments added with `argument` and
    // `arguments`, including those named in `command`.
    //
    argument_factory: ArgumentFactory = .{
        .create_fn = default_create_argument,
    },

    //
    // Makes the `Help` that `create_help` returns, for help output and for the suggestions after
    // an unknown option or command.
    //
    help_factory: HelpFactory = .{
        .create_fn = default_create_help,
    },

    //
    // The help option: made when first needed, turned off, or made. Subcommands copy it, so a
    // made help option is shared.
    //
    help_option_state: HelpOptionState = .lazy,

    //
    // The help options this command made. Owned, and kept until `deinit` even when replaced,
    // because subcommands can share them.
    //
    made_help_options: std.ArrayList(*Option) = .empty,

    //
    // Whether the command has a help command. Null decides from whether it has subcommands.
    //
    add_implicit_help_command: ?bool = null,

    //
    // The help command, or null until it is made by `help_command` or when first needed.
    // Borrowed, as `HelpOptionState.made` is: subcommands copy it and share it.
    //
    help_command_instance: ?*Command = null,

    //
    // The help commands this command made. Owned, and kept until `deinit` as
    // `made_help_options` is.
    //
    made_help_commands: std.ArrayList(*Command) = .empty,

    //
    // The commander.js message for the last `DefinitionError` a function of this command
    // found, such as "Command alias can't be the same as its name", as commander.js puts it in
    // the `Error` it throws. Owned.
    //
    definition_error: ?[]u8 = null,

    //
    // The first `DefinitionError` a declaration method of this command found, or null when there
    // was none. commander.js throws the error from the method; the methods here return the
    // command so calls chain, so they record it here instead, and every later declaration method
    // does nothing. `check_definition` and `parse` return it.
    //
    first_error: ?DefinitionError = null,

    //
    // The operands and unknown options left after parsing. Owned list of borrowed strings.
    //
    args: std.ArrayList([]const u8) = .empty,

    //
    // The whole argument list given to `parse`. Owned list of borrowed strings.
    //
    raw_args: std.ArrayList([]const u8) = .empty,

    //
    // The value of each declared argument after defaults and parsers, in declaration order. Null
    // for an optional argument that was not given and has no default. Owned.
    //
    processed_args: std.ArrayList(?Value) = .empty,

    //
    // Arguments the parser made by splitting groups of short options such as `-abc`. Owned, and
    // kept until the next parse because `args` and option values can borrow from them.
    //
    generated_args: std.ArrayList([]u8) = .empty,

    //
    // The program path, the first entry of the argument list when parsing `.from = .process`.
    //
    script_path: ?[]const u8 = null,

    //
    // The option values by attribute name. Owned.
    //
    option_values: OptionValueMap = .empty,

    //
    // Where each option value came from. Owned.
    //
    option_value_sources: OptionSourceMap = .empty,

    //
    // The state before the first parse.
    //
    saved_state: ?SavedState = null,

    //
    // Why the last parse of this command stopped early. Its message is owned.
    //
    exit_error: ?CommanderError = null,

    //
    // What the command calls in place of ending the process when a parse stops early. Null ends
    // the process with the exit code, as commander.js calls `process.exit()`. Set it with
    // `exit_override`.
    //
    exit_callback: ?ExitCallback = null,

    //
    // Makes a subcommand on the heap, for `add_command`. Returns it owned by the caller until
    // added; free it with `destroy`.
    //
    pub fn create(gpa: Allocator, command_name: []const u8) Allocator.Error!*Command {
        const command_value = try gpa.create(Command);
        command_value.* = .{
            ._name = command_name,
        };
        assert(command_value.parent == null);
        return command_value;
    }

    //
    // Frees a command made by `create`, with everything it owns.
    //
    pub fn destroy(command_value: *Command, gpa: Allocator) void {
        command_value.deinit(gpa);
        gpa.destroy(command_value);
    }

    //
    // Frees everything the command owns: subcommands, options, arguments, parse results and the
    // last error.
    //
    pub fn deinit(command_value: *Command, gpa: Allocator) void {
        assert(command_value != inert_command);
        for (command_value.commands.items) |subcommand| {
            subcommand.destroy(gpa);
        }
        command_value.commands.deinit(gpa);
        for (command_value.options.items) |each_option| {
            each_option.destroy(gpa);
        }
        command_value.options.deinit(gpa);
        for (command_value.registered_arguments.items) |each_argument| {
            each_argument.destroy(gpa);
        }
        command_value.registered_arguments.deinit(gpa);
        command_value._aliases.deinit(gpa);
        command_value.hooks.deinit(gpa);
        for (command_value.listeners.items) |entry| {
            gpa.free(entry.event_name);
        }
        command_value.listeners.deinit(gpa);
        for (command_value.made_help_commands.items) |made| {
            made.destroy(gpa);
        }
        command_value.made_help_commands.deinit(gpa);
        for (command_value.made_help_options.items) |made| {
            made.destroy(gpa);
        }
        command_value.made_help_options.deinit(gpa);
        if (command_value.definition_error) |message| {
            gpa.free(message);
        }
        command_value.__clear_parse_results(gpa);
        command_value.args.deinit(gpa);
        command_value.raw_args.deinit(gpa);
        command_value.processed_args.deinit(gpa);
        command_value.generated_args.deinit(gpa);
        free_option_maps(gpa, &command_value.option_values, &command_value.option_value_sources);
        if (command_value.saved_state) |*saved_state| {
            free_option_maps(gpa, &saved_state.option_values, &saved_state.option_value_sources);
        }
        command_value.__clear_exit_error(gpa);
        command_value.* = undefined;
    }

    //
    // Copies the settings a subcommand takes from its parent: output, help settings, the exit
    // override and the parsing settings commander.js copies. `command` calls it on new
    // subcommands; `add_command` does not, as in commander.js. A help option or help command
    // `source` has made is shared, not copied, as commander.js shares the object, so `source`
    // must outlive this command; a parent does. Returns the command so calls chain.
    //
    pub fn copy_inherited_settings(command_value: *Command, source: *const Command) *Command {
        assert(command_value != source);
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.output = source.output;
        command_value.help_option_state = source.help_option_state;
        command_value.help_command_instance = source.help_command_instance;
        command_value.help_configuration = source.help_configuration;
        command_value.exit_callback = source.exit_callback;
        command_value._combine_flag_and_optional_value = source._combine_flag_and_optional_value;
        command_value._allow_excess_arguments = source._allow_excess_arguments;
        command_value._enable_positional_options = source._enable_positional_options;
        command_value._show_help_after_error = source._show_help_after_error;
        command_value._show_suggestion_after_error = source._show_suggestion_after_error;
        return command_value;
    }

    //
    // Records `err` as the command's `first_error`, for a declaration method that failed. Every
    // declaration method returns at once when the command already has one, so this is only
    // reached for the first. The methods call it in place of returning the error, so calls can
    // chain.
    //
    pub fn __record_error(command_value: *Command, err: DefinitionError) void {
        assert(command_value != inert_command);
        assert(command_value.first_error == null);
        command_value.first_error = err;
        assert(command_value.first_error != null);
    }

    //
    // Returns the first error a declaration method recorded on this command, its options, its
    // help options or any of its subcommands and help commands, searched in that order and depth
    // first, or nothing when there is none. It lets a program or a test check its declaration
    // without parsing; `parse` calls it first.
    //
    pub fn check_definition(command_value: *const Command) DefinitionError!void {
        if (command_value.first_error) |err| {
            return err;
        }
        for (command_value.options.items) |each_option| {
            if (each_option.first_error) |err| {
                return err;
            }
        }
        for (command_value.made_help_options.items) |made| {
            if (made.first_error) |err| {
                return err;
            }
        }
        for (command_value.commands.items) |subcommand| {
            assert(subcommand != command_value);
            try subcommand.check_definition();
        }
        for (command_value.made_help_commands.items) |made| {
            assert(made != command_value);
            try made.check_definition();
        }
    }

    //
    // Makes a command that is not added to any command, with `command_factory`. `command` and
    // the help command use it for their subcommands. Returns the command owned by the caller;
    // free it with `destroy` unless it is added with `add_command`. It is the Zig form of
    // `.createCommand()`.
    //
    pub fn create_command(
        command_value: *Command,
        gpa: Allocator,
        command_name: []const u8,
    ) DefinitionError!*Command {
        const factory = command_value.command_factory;
        const created = try factory.create_fn(gpa, factory.context, command_value, command_name);
        assert(created != command_value);
        return created;
    }

    //
    // Makes an option that is not added to any command, with `option_factory`. Returns the
    // option owned by the caller; free it with `destroy` unless it is added with `add_option`.
    // When the flags are refused, `definition_error` holds the commander.js message. It is the
    // Zig form of `.createOption()`.
    //
    pub fn create_option(
        command_value: *Command,
        gpa: Allocator,
        flags: []const u8,
        description_text: []const u8,
    ) DefinitionError!*Option {
        const factory = command_value.option_factory;
        const context = factory.context;
        return factory.create_fn(gpa, context, command_value, flags, description_text) catch |err| {
            switch (err) {
                error.OptionShortFlagTooLong,
                error.OptionTooManyShortFlags,
                error.OptionTooManyLongFlags,
                error.OptionFlagUnrecognised,
                error.OptionNoFlags,
                => {
                    var message: std.Io.Writer.Allocating = .init(gpa);
                    errdefer message.deinit();

                    option_flags_module.write_option_flags_error(&message.writer, flags) catch {
                        return error.OutOfMemory;
                    };
                    try command_value.__set_definition_error(gpa, try message.toOwnedSlice());
                    return err;
                },
                else => {
                    return err;
                },
            }
        };
    }

    //
    // Stores `message`, which the command takes ownership of, as `definition_error`, freeing the
    // message it replaces, and writes it as `Error: <message>` and a line break to the error
    // output when the command has one. node writes that line for the `Error` commander.js
    // throws when the program does not catch it; a Zig program that lets the error end `main`
    // gets only the error name from Zig, so the line is what tells the user what went wrong.
    //
    pub fn __set_definition_error(
        command_value: *Command,
        gpa: Allocator,
        message: []u8,
    ) std.Io.Writer.Error!void {
        if (command_value.definition_error) |previous| {
            gpa.free(previous);
        }
        command_value.definition_error = message;
        assert(command_value.definition_error != null);
        if (command_value.output.err) |err_writer| {
            try err_writer.print("Error: {s}\n", .{message});
            try err_writer.flush();
        }
    }

    //
    // Stores the message formatted from `format` and `format_arguments` as `definition_error` and
    // returns `err`, as commander.js throws an `Error` with that message.
    //
    pub fn __fail_definition(
        command_value: *Command,
        gpa: Allocator,
        err: DefinitionError,
        comptime format: []const u8,
        format_arguments: anytype,
    ) DefinitionError {
        const message = try std.fmt.allocPrint(gpa, format, format_arguments);
        try command_value.__set_definition_error(gpa, message);
        return err;
    }

    //
    // Makes an argument that is not added to any command, with `argument_factory`. Returns the
    // argument owned by the caller; free it with `destroy` unless it is added with
    // `add_argument`. It is the Zig form of `.createArgument()`.
    //
    pub fn create_argument(
        command_value: *Command,
        gpa: Allocator,
        argument_name: []const u8,
        description_text: []const u8,
    ) DefinitionError!*Argument {
        const factory = command_value.argument_factory;
        const context = factory.context;
        return factory.create_fn(gpa, context, command_value, argument_name, description_text);
    }

    //
    // Returns the `Help` that lays out this command's help, made with `help_factory`. It is the
    // Zig form of `.createHelp()`.
    //
    pub fn create_help(command_value: *const Command) Help {
        const factory = command_value.help_factory;
        return factory.create_fn(factory.context, command_value);
    }

    //
    // Adds a subcommand from a name with optional arguments, such as `clone <source>
    // [destination]`, and returns it so its options and action can be declared, as commander.js
    // `.command()` returns the new command. The subcommand copies this command's inherited
    // settings. When this command already has a `first_error`, or the subcommand cannot be made,
    // it records the error on this command and returns `inert_command`, so the rest of the chain
    // does nothing.
    //
    pub fn command(
        parent_command: *Command,
        gpa: Allocator,
        name_and_args: []const u8,
        config: CommandConfig,
    ) *Command {
        if (parent_command.first_error != null) {
            return inert_command;
        }
        const subcommand = parent_command.__command_fallible(
            gpa,
            name_and_args,
            config,
        ) catch |err| {
            parent_command.__record_error(err);
            return inert_command;
        };
        assert(subcommand != inert_command);
        return subcommand;
    }

    //
    // Does the work of `command`, returning the error instead of recording it. On error nothing
    // is added and the subcommand is freed.
    //
    pub fn __command_fallible(
        parent_command: *Command,
        gpa: Allocator,
        name_and_args: []const u8,
        config: CommandConfig,
    ) DefinitionError!*Command {
        const split = split_name_and_args(name_and_args);
        const subcommand = try parent_command.create_command(gpa, split.name);
        errdefer subcommand.destroy(gpa);

        subcommand.hidden = config.hidden;
        if (config.no_help) {
            subcommand.hidden = true;
        }
        if (split.args.len > 0) {
            try subcommand.__arguments_fallible(gpa, split.args);
        }
        try parent_command.__register_command(gpa, subcommand);
        subcommand.parent = parent_command;
        _ = subcommand.copy_inherited_settings(parent_command);
        if (config.is_default) {
            parent_command.default_command_name = subcommand._name;
        }
        return subcommand;
    }

    //
    // Adds a subcommand made with `create` and returns this command, as commander.js
    // `.addCommand()` does. Unlike `command`, the subcommand keeps its own settings. The command
    // takes ownership of the subcommand whatever happens: when this command already has a
    // `first_error`, or the subcommand is refused, it records the error and frees the
    // subcommand, so the caller must not use the subcommand afterwards unless
    // `check_definition` reports no error.
    //
    pub fn add_command(
        parent_command: *Command,
        gpa: Allocator,
        subcommand: *Command,
        config: CommandConfig,
    ) *Command {
        assert(subcommand != inert_command);
        assert(subcommand != parent_command);
        if (parent_command.first_error != null) {
            subcommand.destroy(gpa);
            return parent_command;
        }
        parent_command.__add_command_fallible(gpa, subcommand, config) catch |err| {
            subcommand.destroy(gpa);
            parent_command.__record_error(err);
        };
        return parent_command;
    }

    //
    // Does the work of `add_command`, returning the error instead of recording it. On error the
    // caller still owns the subcommand.
    //
    pub fn __add_command_fallible(
        parent_command: *Command,
        gpa: Allocator,
        subcommand: *Command,
        config: CommandConfig,
    ) DefinitionError!void {
        if (subcommand._name.len == 0) {
            return parent_command.__fail_definition(
                gpa,
                error.CommandNameMissing,
                "Command passed to .addCommand() must have a name\n" ++
                    "- specify the name in Command constructor or using .name()",
                .{},
            );
        }
        if (subcommand._pass_through_options) {
            if (!parent_command._enable_positional_options) {
                return parent_command.__fail_definition(
                    gpa,
                    error.PassThroughWithoutPositionalOptions,
                    pass_through_error_format,
                    .{subcommand._name},
                );
            }
        }
        try parent_command.__register_command(gpa, subcommand);
        subcommand.parent = parent_command;
        if (config.hidden) {
            subcommand.hidden = true;
        }
        if (config.no_help) {
            subcommand.hidden = true;
        }
        if (config.is_default) {
            parent_command.default_command_name = subcommand._name;
        }
    }

    //
    // Sets whether options after the first operand are passed on as operands, checking it as
    // commander.js `.passThroughOptions()` does: a subcommand can pass options through only when
    // its parent has positional options on, or the parent would take the subcommand's options.
    // The setting stays changed when the check fails, as in commander.js, and the failure is
    // recorded in `first_error`. Returns the command so calls chain.
    //
    pub fn pass_through_options(
        command_value: *Command,
        gpa: Allocator,
        pass_through: bool,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__pass_through_options_fallible(gpa, pass_through) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `pass_through_options`, returning the error instead of recording it.
    //
    pub fn __pass_through_options_fallible(
        command_value: *Command,
        gpa: Allocator,
        pass_through: bool,
    ) DefinitionError!void {
        command_value._pass_through_options = pass_through;
        if (!pass_through) {
            return;
        }
        const parent_command = command_value.parent orelse {
            return;
        };
        if (!parent_command._enable_positional_options) {
            return command_value.__fail_definition(
                gpa,
                error.PassThroughWithoutPositionalOptions,
                pass_through_error_format,
                .{command_value._name},
            );
        }
    }

    //
    // Adds a command-argument, such as `<file>`, `[destination]` or `<files...>`, made with
    // `create_argument` and set up from `config`, and returns this command, as commander.js
    // `.argument()` does. A failure is recorded in `first_error`.
    //
    pub fn argument(
        command_value: *Command,
        gpa: Allocator,
        argument_name: []const u8,
        description_text: []const u8,
        config: ArgumentConfig,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__argument_fallible(
            gpa,
            argument_name,
            description_text,
            config,
        ) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `argument`, returning the error instead of recording it. On error the
    // argument is freed.
    //
    pub fn __argument_fallible(
        command_value: *Command,
        gpa: Allocator,
        argument_name: []const u8,
        description_text: []const u8,
        config: ArgumentConfig,
    ) DefinitionError!void {
        const new_argument = try command_value.create_argument(
            gpa,
            argument_name,
            description_text,
        );
        errdefer new_argument.destroy(gpa);

        new_argument.configure(config);
        try command_value.__add_argument_fallible(gpa, new_argument);
    }

    //
    // Adds several command-arguments from one space-separated string, such as `<source>
    // [destination]`, and returns this command, as commander.js `.arguments()` does. A failure
    // is recorded in `first_error`.
    //
    pub fn arguments(
        command_value: *Command,
        gpa: Allocator,
        names: []const u8,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__arguments_fallible(gpa, names) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `arguments`, returning the error instead of recording it. The arguments
    // added before the one that failed stay added.
    //
    pub fn __arguments_fallible(
        command_value: *Command,
        gpa: Allocator,
        names: []const u8,
    ) DefinitionError!void {
        var iterator = std.mem.tokenizeScalar(u8, names, ' ');
        while (iterator.next()) |argument_name| {
            try command_value.__argument_fallible(gpa, argument_name, "", .{});
        }
    }

    //
    // Adds a command-argument made with `Argument.create` or `create_argument` and returns this
    // command, as commander.js `.addArgument()` does. The command takes ownership of the
    // argument whatever happens: when this command already has a `first_error`, or the argument
    // is refused, it records the error and frees the argument.
    //
    pub fn add_argument(
        command_value: *Command,
        gpa: Allocator,
        new_argument: *Argument,
    ) *Command {
        if (command_value.first_error != null) {
            new_argument.destroy(gpa);
            return command_value;
        }
        command_value.__add_argument_fallible(gpa, new_argument) catch |err| {
            new_argument.destroy(gpa);
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `add_argument`, returning the error instead of recording it. On error the
    // caller still owns the argument.
    //
    pub fn __add_argument_fallible(
        command_value: *Command,
        gpa: Allocator,
        new_argument: *Argument,
    ) DefinitionError!void {
        const items = command_value.registered_arguments.items;
        if (items.len > 0) {
            const previous_argument = items[items.len - 1];
            if (previous_argument.variadic) {
                return command_value.__fail_definition(
                    gpa,
                    error.ArgumentVariadicNotLast,
                    "only the last argument can be variadic '{s}'",
                    .{previous_argument.name},
                );
            }
        }
        if (new_argument.required) {
            if (new_argument.default_value != null) {
                if (new_argument.parser == null) {
                    if (!new_argument.arg_choices_checked) {
                        return command_value.__fail_definition(
                            gpa,
                            error.ArgumentDefaultNeverUsed,
                            "a default value for a required argument is never used: '{s}'",
                            .{new_argument.name},
                        );
                    }
                }
            }
        }
        try command_value.registered_arguments.append(gpa, new_argument);
    }

    //
    // Returns the registered command-arguments, borrowed from `registered_arguments`. It is the
    // deprecated commander.js `_args`, the old name of `registeredArguments`, kept so programs
    // ported from older commander.js code keep working.
    //
    pub fn _args(command_value: *const Command) []const *Argument {
        return command_value.registered_arguments.items;
    }

    //
    // Turns the help command on or off and returns this command, as commander.js
    // `.helpCommand(true)` and `.helpCommand(false)` do. Without this call a command has a help
    // command when it has subcommands, no action and no subcommand named `help`. Turning it on
    // when the command has a commands group heading makes the help command now and lists it
    // under `commands_group_heading`. A failure is recorded in `first_error`.
    //
    pub fn enable_help_command(
        command_value: *Command,
        gpa: Allocator,
        enable: bool,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__enable_help_command_fallible(gpa, enable) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `enable_help_command`, returning the error instead of recording it.
    //
    pub fn __enable_help_command_fallible(
        command_value: *Command,
        gpa: Allocator,
        enable: bool,
    ) DefinitionError!void {
        command_value.add_implicit_help_command = enable;
        if (enable) {
            if (is_text_set(command_value.commands_group_heading)) {
                const made = (try command_value.__get_help_command(gpa)).?;
                command_value.__init_command_group(made);
            }
        }
    }

    //
    // Makes the help command from its name, arguments and description, made with
    // `create_command`, turns it on and returns this command, as commander.js
    // `.helpCommand(nameAndArgs, description)` does. When a name or description is given, or a
    // `help_group`, the help command is listed under `commands_group_heading` as it is when this
    // is called; a later heading leaves it. A failure is recorded in `first_error`.
    //
    pub fn help_command(
        command_value: *Command,
        gpa: Allocator,
        settings: HelpCommandSettings,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__help_command_fallible(gpa, settings) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `help_command`, returning the error instead of recording it. On error
    // the help command is not changed.
    //
    pub fn __help_command_fallible(
        command_value: *Command,
        gpa: Allocator,
        settings: HelpCommandSettings,
    ) DefinitionError!void {
        const split = split_name_and_args(settings.name_and_args orelse "help [command]");
        try command_value.made_help_commands.ensureUnusedCapacity(gpa, 1);
        const made = try command_value.create_command(gpa, split.name);
        errdefer made.destroy(gpa);

        made.help_option_state = .disabled;
        if (split.args.len > 0) {
            try made.__arguments_fallible(gpa, split.args);
        }
        const description_text = settings.description orelse "display help for command";
        if (description_text.len > 0) {
            made._description = description_text;
        }
        if (settings.help_group) |heading| {
            made.help_group_heading = heading;
        }
        command_value.made_help_commands.appendAssumeCapacity(made);
        command_value.add_implicit_help_command = true;
        command_value.help_command_instance = made;

        var is_group_set = settings.help_group != null;
        if (is_text_set(settings.name_and_args)) {
            is_group_set = true;
        }
        if (is_text_set(settings.description)) {
            is_group_set = true;
        }
        if (is_group_set) {
            command_value.__init_command_group(made);
        }
    }

    //
    // Sets the help command from `input` and returns this command, as commander.js
    // `.addHelpCommand()` does: a command the program made becomes the help command, turned on
    // and listed under `commands_group_heading` unless it has a heading of its own; a boolean
    // calls `enable_help_command`; settings call `help_command`. The command takes ownership of
    // a command passed in `input` whatever happens: when this command already has a
    // `first_error`, or the help command cannot be kept, it records the error and frees it.
    //
    pub fn add_help_command(
        command_value: *Command,
        gpa: Allocator,
        input: AddHelpCommandInput,
    ) *Command {
        switch (input) {
            .enable => |enable| {
                return command_value.enable_help_command(gpa, enable);
            },
            .settings => |settings| {
                return command_value.help_command(gpa, settings);
            },
            .command => |made| {
                assert(made != command_value);
                assert(made != inert_command);
                if (command_value.first_error != null) {
                    made.destroy(gpa);
                    return command_value;
                }
                const made_commands = command_value.made_help_commands.items;
                assert(std.mem.indexOfScalar(*Command, made_commands, made) == null);
                command_value.made_help_commands.append(gpa, made) catch |err| {
                    made.destroy(gpa);
                    command_value.__record_error(err);
                    return command_value;
                };
                command_value.add_implicit_help_command = true;
                command_value.help_command_instance = made;
                command_value.__init_command_group(made);
                return command_value;
            },
        }
    }

    //
    // Returns the help command, making it with `help_command` and its default name and
    // description the first time, or null when the command has none. As in commander.js, making
    // it turns the help command on for later calls.
    //
    pub fn __get_help_command(command_value: *Command, gpa: Allocator) DefinitionError!?*Command {
        var has_help_command = false;
        if (command_value.add_implicit_help_command) |is_added| {
            has_help_command = is_added;
        } else {
            if (command_value.commands.items.len > 0) {
                if (command_value.action_handler == null) {
                    has_help_command = command_value.find_command("help") == null;
                }
            }
        }
        if (!has_help_command) {
            return null;
        }
        if (command_value.help_command_instance == null) {
            try command_value.__help_command_fallible(gpa, .{});
        }
        return command_value.help_command_instance.?;
    }

    //
    // Adds a hook that runs at `event` and returns this command, as commander.js `.hook()` does.
    // A failure to allocate is recorded in `first_error`.
    //
    pub fn hook(
        command_value: *Command,
        gpa: Allocator,
        event: HookEvent,
        new_hook: Hook,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.hooks.append(gpa, .{
            .event = event,
            .hook = new_hook,
        }) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Sets the function run when this command is chosen and returns this command, as
    // commander.js `.action()` does.
    //
    pub fn action(command_value: *Command, action_fn: Action) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.action_handler = action_fn;
        assert(command_value.action_handler != null);
        return command_value;
    }

    //
    // Makes a parse that stops for help, the version or an error call `callback` in place of
    // ending the process, and returns this command. A null `callback` makes the parse return
    // `error.CommanderError`, as commander.js throws the `CommanderError` by default. It is the
    // Zig form of `.exitOverride()`.
    //
    pub fn exit_override(command_value: *Command, callback: ?ExitCallback) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.exit_callback = callback orelse .{
            .callback_fn = __exit_override_callback,
        };
        assert(command_value.exit_callback != null);
        return command_value;
    }

    //
    // Returns `error.CommanderError` for every exit, so the parse returns it with the reason in
    // `exit_error`. `exit_override` sets it when given no callback.
    //
    pub fn __exit_override_callback(
        gpa: Allocator,
        context: ?*anyopaque,
        exit_error: *const CommanderError,
    ) anyerror!void {
        _ = gpa;
        _ = context;
        _ = exit_error;
        return error.CommanderError;
    }

    //
    // Adds an option declared by its flags, such as `-p, --port <number>`, made with
    // `create_option`, and returns this command, as commander.js `.option()` does. The settings
    // in `config` cover default, parser, choices, environment variable and the rest. A failure
    // is recorded in `first_error`.
    //
    pub fn option(
        command_value: *Command,
        gpa: Allocator,
        flags: []const u8,
        description_text: []const u8,
        config: OptionConfig,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__option_fallible(gpa, flags, description_text, config) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `option`, returning the error instead of recording it. On error the
    // option is freed.
    //
    pub fn __option_fallible(
        command_value: *Command,
        gpa: Allocator,
        flags: []const u8,
        description_text: []const u8,
        config: OptionConfig,
    ) DefinitionError!void {
        const new_option = try command_value.create_option(gpa, flags, description_text);
        errdefer new_option.destroy(gpa);

        new_option.configure(gpa, config);
        try command_value.__add_option_fallible(gpa, new_option);
    }

    //
    // Adds an option that must have a value after parsing, from the command line, its default or
    // the environment, and returns this command, as commander.js `.requiredOption()` does.
    //
    pub fn required_option(
        command_value: *Command,
        gpa: Allocator,
        flags: []const u8,
        description_text: []const u8,
        config: OptionConfig,
    ) *Command {
        var mandatory_config = config;
        mandatory_config.mandatory = true;
        return command_value.option(gpa, flags, description_text, mandatory_config);
    }

    //
    // Adds an option made with `Option.create` or `create_option` and returns this command, as
    // commander.js `.addOption()` does. It stores the option's default value and adds the
    // listeners that store its value: `option:<name>` for the command line, and
    // `optionEnv:<name>` when it has an environment variable. A listener added with `on` before
    // this runs before the value is stored; one added after runs after. The command takes
    // ownership of the option whatever happens: when this command already has a `first_error`,
    // or the option has one or is refused, it records the error and frees the option, so the
    // caller must not use the option afterwards unless `check_definition` reports no error.
    //
    pub fn add_option(command_value: *Command, gpa: Allocator, new_option: *Option) *Command {
        if (command_value.first_error != null) {
            new_option.destroy(gpa);
            return command_value;
        }
        command_value.__add_option_fallible(gpa, new_option) catch |err| {
            new_option.destroy(gpa);
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `add_option`, returning the error instead of recording it: the option's
    // own `first_error`, or why it could not be added. On error the caller still owns the option.
    //
    pub fn __add_option_fallible(
        command_value: *Command,
        gpa: Allocator,
        new_option: *Option,
    ) DefinitionError!void {
        if (new_option.first_error) |err| {
            return err;
        }
        const option_event_name = try std.fmt.allocPrint(gpa, "option:{s}", .{new_option.name()});
        errdefer gpa.free(option_event_name);

        var env_event_name: ?[]u8 = null;
        if (new_option.env_var != null) {
            env_event_name = try std.fmt.allocPrint(gpa, "optionEnv:{s}", .{new_option.name()});
        }
        errdefer {
            if (env_event_name) |event_name| {
                gpa.free(event_name);
            }
        }

        try command_value.listeners.ensureUnusedCapacity(gpa, 2);
        try command_value.__register_option(gpa, new_option);
        errdefer _ = command_value.options.pop();

        if (new_option.default_value) |default_value| {
            try command_value.__set_option_value_fallible(
                gpa,
                new_option.attribute_name,
                default_value,
                .default,
            );
        }
        command_value.listeners.appendAssumeCapacity(.{
            .event_name = option_event_name,
            .listener = .{
                .option_value = new_option,
            },
        });
        if (env_event_name) |event_name| {
            command_value.listeners.appendAssumeCapacity(.{
                .event_name = event_name,
                .listener = .{
                    .option_env_value = new_option,
                },
            });
        }
    }

    //
    // Adds `listener` for the event named `event_name` and returns this command. Listeners run in
    // the order they were added, with those `add_option`, `version` and `add_help_text` add. The
    // name is copied. A failure to allocate is recorded in `first_error`. It is the Zig form of
    // `.on()`, which commander.js inherits from EventEmitter and which returns the emitter.
    //
    pub fn on(
        command_value: *Command,
        gpa: Allocator,
        event_name: []const u8,
        listener: EventListener,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__add_listener(gpa, "{s}", .{event_name}, .{
            .event_listener = listener,
        }) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Adds `listener` for the event named `event_name` to run the next time the event is emitted
    // only: it is removed just before it is called. The name is copied. Returns this command; a
    // failure to allocate is recorded in `first_error`. It is the Zig form of EventEmitter
    // `.once()`.
    //
    pub fn once(
        command_value: *Command,
        gpa: Allocator,
        event_name: []const u8,
        listener: EventListener,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__add_listener(gpa, "{s}", .{event_name}, .{
            .event_listener = listener,
        }) catch |err| {
            command_value.__record_error(err);
            return command_value;
        };
        const items = command_value.listeners.items;
        command_value.once_count += 1;
        items[items.len - 1].once_id = command_value.once_count;
        return command_value;
    }

    //
    // Adds `listener` for the event named `event_name` before the event's other listeners, so it
    // runs first. The name is copied. Returns this command; a failure to allocate is recorded in
    // `first_error`. It is the Zig form of EventEmitter `.prependListener()`.
    //
    pub fn prepend_listener(
        command_value: *Command,
        gpa: Allocator,
        event_name: []const u8,
        listener: EventListener,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.listeners.ensureUnusedCapacity(gpa, 1) catch |err| {
            command_value.__record_error(err);
            return command_value;
        };
        const owned_name = gpa.dupe(u8, event_name) catch |err| {
            command_value.__record_error(err);
            return command_value;
        };
        command_value.listeners.insertAssumeCapacity(0, .{
            .event_name = owned_name,
            .listener = .{
                .event_listener = listener,
            },
        });
        assert(command_value.listeners.items.len > 0);
        return command_value;
    }

    //
    // Removes the most recently added `listener` for the event named `event_name`, one added
    // with `on`, `once` or `prepend_listener`, as EventEmitter `.removeListener()` removes one
    // copy, and returns this command. A listener that is not there is left alone. A listener
    // removed while the event is emitted still runs in that emit, as EventEmitter calls a copy of
    // its listener list.
    //
    pub fn remove_listener(
        command_value: *Command,
        gpa: Allocator,
        event_name: []const u8,
        listener: EventListener,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        var index = command_value.listeners.items.len;
        while (index > 0) {
            index -= 1;
            const entry = command_value.listeners.items[index];
            if (!std.mem.eql(u8, entry.event_name, event_name)) {
                continue;
            }
            if (!is_same_listener(entry.listener, listener)) {
                continue;
            }
            const removed = command_value.listeners.orderedRemove(index);
            gpa.free(removed.event_name);
            return command_value;
        }
        return command_value;
    }

    //
    // Removes `listener` as `remove_listener` does and returns this command. It is the Zig form
    // of EventEmitter `.off()`, the other name EventEmitter gives `.removeListener()`.
    //
    pub fn off(
        command_value: *Command,
        gpa: Allocator,
        event_name: []const u8,
        listener: EventListener,
    ) *Command {
        return command_value.remove_listener(gpa, event_name, listener);
    }

    //
    // Removes every listener for the event named `event_name`, or for every event when it is
    // null, including those commander.js adds itself, as EventEmitter `.removeAllListeners()`
    // does, and returns this command. Removing the `option:<name>` listeners of an option stops
    // its value being stored.
    //
    pub fn remove_all_listeners(
        command_value: *Command,
        gpa: Allocator,
        event_name: ?[]const u8,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        var kept_count: usize = 0;
        for (command_value.listeners.items) |entry| {
            var is_removed = true;
            if (event_name) |removed_name| {
                is_removed = std.mem.eql(u8, entry.event_name, removed_name);
            }
            if (is_removed) {
                gpa.free(entry.event_name);
            } else {
                command_value.listeners.items[kept_count] = entry;
                kept_count += 1;
            }
        }
        assert(kept_count <= command_value.listeners.items.len);
        command_value.listeners.shrinkRetainingCapacity(kept_count);
        return command_value;
    }

    //
    // Returns the listeners for the event named `event_name`, in the order they run, including
    // those commander.js adds itself, as EventEmitter `.listeners()` returns them. Returns a list
    // owned by the caller.
    //
    pub fn event_listeners(
        command_value: *const Command,
        gpa: Allocator,
        event_name: []const u8,
    ) Allocator.Error![]Listener {
        var result: std.ArrayList(Listener) = .empty;
        errdefer result.deinit(gpa);

        for (command_value.listeners.items) |entry| {
            if (std.mem.eql(u8, entry.event_name, event_name)) {
                try result.append(gpa, entry.listener);
            }
        }
        assert(result.items.len <= command_value.listeners.items.len);
        return result.toOwnedSlice(gpa);
    }

    //
    // Adds `listener` for the event named by formatting `event_name_args` with
    // `event_name_format`, for `on` and for the listeners commander.js adds itself, whose names
    // are built from an option name or a help position.
    //
    pub fn __add_listener(
        command_value: *Command,
        gpa: Allocator,
        comptime event_name_format: []const u8,
        event_name_args: anytype,
        listener: Listener,
    ) Allocator.Error!void {
        try command_value.listeners.ensureUnusedCapacity(gpa, 1);
        const event_name = try std.fmt.allocPrint(gpa, event_name_format, event_name_args);
        command_value.listeners.appendAssumeCapacity(.{
            .event_name = event_name,
            .listener = listener,
        });
        assert(command_value.listeners.items.len > 0);
    }

    //
    // Calls every listener for the event named `event_name` with `event_args`, in the order they
    // were added, and returns whether there was one. An error a listener returns stops the call
    // and is returned. The listeners called are those the event had when `emit` was called, as
    // EventEmitter calls a copy of its listener list: one added during the call runs from the
    // next emit, and one removed during the call still runs. A listener added with `once` is
    // removed just before it is called. It is the Zig form of `.emit()`.
    //
    pub fn emit(
        command_value: *Command,
        gpa: Allocator,
        event_name: []const u8,
        event_args: EventArgs,
    ) anyerror!bool {
        var called: std.ArrayList(ListenerEntry) = .empty;
        defer called.deinit(gpa);

        for (command_value.listeners.items) |entry| {
            if (std.mem.eql(u8, entry.event_name, event_name)) {
                try called.append(gpa, entry);
            }
        }
        for (called.items) |entry| {
            if (entry.once_id) |once_id| {
                command_value.__remove_once_listener(gpa, once_id);
            }
            try command_value.__call_listener(gpa, entry.listener, event_args);
        }
        return called.items.len > 0;
    }

    //
    // Removes the listener added with `once` whose `once_id` is `once_id`, before `emit` calls
    // it. One already removed is left alone.
    //
    pub fn __remove_once_listener(command_value: *Command, gpa: Allocator, once_id: u64) void {
        assert(once_id > 0);
        for (command_value.listeners.items, 0..) |entry, index| {
            if (entry.once_id != once_id) {
                continue;
            }
            assert(entry.listener == .event_listener);
            const removed = command_value.listeners.orderedRemove(index);
            gpa.free(removed.event_name);
            return;
        }
    }

    //
    // Returns how many listeners the event named `event_name` has, counting those commander.js
    // adds itself. It is the Zig form of `.listenerCount()`.
    //
    pub fn listener_count(command_value: *const Command, event_name: []const u8) u32 {
        var count: u32 = 0;
        for (command_value.listeners.items) |entry| {
            if (std.mem.eql(u8, entry.event_name, event_name)) {
                count += 1;
            }
        }
        assert(count <= command_value.listeners.items.len);
        return count;
    }

    //
    // Calls one listener for an event this command emitted: the program's function, or what the
    // commander.js closure for that listener does.
    //
    pub fn __call_listener(
        command_value: *Command,
        gpa: Allocator,
        listener: Listener,
        event_args: EventArgs,
    ) anyerror!void {
        switch (listener) {
            .event_listener => |event_listener| {
                return event_listener.listener_fn(
                    gpa,
                    event_listener.context,
                    command_value,
                    event_args,
                );
            },
            .option_value => |found| {
                const raw = raw_option_value(event_args);
                return command_value.__handle_option_value(gpa, found, raw, .cli);
            },
            .option_env_value => |found| {
                const raw = raw_option_value(event_args);
                return command_value.__handle_option_value(gpa, found, raw, .env);
            },
            .version_output => |text| {
                try command_value.__write_out_line(text);
                return command_value.__exit(gpa, 0, .version, null, try gpa.dupe(u8, text));
            },
            .help_text => |help_text| {
                return write_help_text(gpa, help_text, event_args);
            },
        }
    }

    //
    // Adds `new_option` to the option list after checking its flags are not taken, and gives it
    // the default options group.
    //
    pub fn __register_option(
        command_value: *Command,
        gpa: Allocator,
        new_option: *Option,
    ) DefinitionError!void {
        var matching_option: ?*Option = null;
        if (new_option.short) |short| {
            matching_option = command_value.find_option(short);
        }
        var matching_flag = new_option.short;
        if (new_option.long) |long| {
            if (command_value.find_option(long)) |long_match| {
                matching_flag = long;
                if (matching_option == null) {
                    matching_option = long_match;
                }
            }
        }
        if (matching_option) |matching| {
            //
            // commander.js names the command only when it has a name.
            //
            if (command_value._name.len == 0) {
                return command_value.__fail_definition(
                    gpa,
                    error.OptionFlagConflict,
                    "Cannot add option '{s}' due to conflicting flag '{s}'\n" ++
                        "-  already used by option '{s}'",
                    .{ new_option.flags, matching_flag.?, matching.flags },
                );
            }
            return command_value.__fail_definition(
                gpa,
                error.OptionFlagConflict,
                "Cannot add option '{s}' to command '{s}' due to conflicting flag '{s}'\n" ++
                    "-  already used by option '{s}'",
                .{ new_option.flags, command_value._name, matching_flag.?, matching.flags },
            );
        }
        command_value.__init_option_group(new_option);
        try command_value.options.append(gpa, new_option);
    }

    //
    // Adds `subcommand` to the command list after checking its name and aliases are not taken,
    // and gives it the default commands group.
    //
    pub fn __register_command(
        command_value: *Command,
        gpa: Allocator,
        subcommand: *Command,
    ) DefinitionError!void {
        var existing = command_value.find_command(subcommand._name);
        for (subcommand._aliases.items) |alias_name| {
            if (existing == null) {
                existing = command_value.find_command(alias_name);
            }
        }
        if (existing) |existing_command| {
            const new_names = try known_names(gpa, subcommand);
            defer gpa.free(new_names);

            const existing_names = try known_names(gpa, existing_command);
            defer gpa.free(existing_names);

            return command_value.__fail_definition(
                gpa,
                error.CommandNameConflict,
                "cannot add command '{s}' as already have command '{s}'",
                .{ new_names, existing_names },
            );
        }
        command_value.__init_command_group(subcommand);
        try command_value.commands.append(gpa, subcommand);
    }

    //
    // Adds the version option, made with `create_option`, and its `option:<name>` listener, which
    // writes `text` and stops the parse with exit code 0, and returns this command, as
    // commander.js `.version(str, flags, description)` does. A failure is recorded in
    // `first_error`. `get_version` returns the text.
    //
    pub fn version(
        command_value: *Command,
        gpa: Allocator,
        text: []const u8,
        config: VersionConfig,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__version_fallible(gpa, text, config) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `version`, returning the error instead of recording it. On error the
    // version option is freed and nothing is changed.
    //
    pub fn __version_fallible(
        command_value: *Command,
        gpa: Allocator,
        text: []const u8,
        config: VersionConfig,
    ) DefinitionError!void {
        const version_option_value = try command_value.create_option(
            gpa,
            config.flags,
            config.description,
        );
        errdefer version_option_value.destroy(gpa);

        try command_value.__register_option(gpa, version_option_value);
        errdefer _ = command_value.options.pop();

        try command_value.__add_listener(gpa, "option:{s}", .{version_option_value.name()}, .{
            .version_output = text,
        });
        command_value.version_text = text;
        command_value.version_option = version_option_value;
    }

    //
    // Returns the version text `version` set, or null when it was not called, as commander.js
    // `.version()` with no argument does.
    //
    pub fn get_version(command_value: *const Command) ?[]const u8 {
        return command_value.version_text;
    }

    //
    // Sets the command's name, shown in usage and matched against the command line, and returns
    // this command, as commander.js `.name(str)` does. The name is borrowed.
    //
    pub fn name(command_value: *Command, command_name: []const u8) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value._name = command_name;
        assert(command_value._name.ptr == command_name.ptr);
        return command_value;
    }

    //
    // Returns the command's name, as commander.js `.name()` with no argument does.
    //
    pub fn get_name(command_value: *const Command) []const u8 {
        return command_value._name;
    }

    //
    // Sets what the command does, shown in its help, and returns this command, as commander.js
    // `.description(str)` does. The text is borrowed. The deprecated second parameter of
    // commander.js, the argument descriptions, is the field `args_description`.
    //
    pub fn description(command_value: *Command, text: []const u8) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value._description = text;
        assert(command_value._description.ptr == text.ptr);
        return command_value;
    }

    //
    // Returns what the command does, as commander.js `.description()` with no argument does.
    //
    pub fn get_description(command_value: *const Command) []const u8 {
        return command_value._description;
    }

    //
    // Sets the short description shown in the parent's list of subcommands instead of the
    // description, and returns this command, as commander.js `.summary(str)` does. The text is
    // borrowed.
    //
    pub fn summary(command_value: *Command, text: []const u8) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value._summary = text;
        assert(command_value._summary.ptr == text.ptr);
        return command_value;
    }

    //
    // Returns the short description, as commander.js `.summary()` with no argument does.
    //
    pub fn get_summary(command_value: *const Command) []const u8 {
        return command_value._summary;
    }

    //
    // Adds another name the command is known by and returns this command, as commander.js
    // `.alias(alias)` does. The name is borrowed. A refused alias is recorded in `first_error`.
    //
    pub fn alias(
        command_value: *Command,
        gpa: Allocator,
        alias_name: []const u8,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__alias_fallible(gpa, alias_name) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `alias`, returning the error instead of recording it.
    //
    pub fn __alias_fallible(
        command_value: *Command,
        gpa: Allocator,
        alias_name: []const u8,
    ) DefinitionError!void {
        if (std.mem.eql(u8, alias_name, command_value._name)) {
            return command_value.__fail_definition(
                gpa,
                error.CommandAliasSameAsName,
                "Command alias can't be the same as its name",
                .{},
            );
        }
        if (command_value.parent) |parent_command| {
            if (parent_command.find_command(alias_name)) |matching| {
                const existing_names = try known_names(gpa, matching);
                defer gpa.free(existing_names);

                return command_value.__fail_definition(
                    gpa,
                    error.CommandNameConflict,
                    "cannot add alias '{s}' to command '{s}' as already have command '{s}'",
                    .{ alias_name, command_value._name, existing_names },
                );
            }
        }
        try command_value._aliases.append(gpa, alias_name);
    }

    //
    // Returns the first alias, which help shows beside the name, or null when there is none, as
    // commander.js `.alias()` with no argument does.
    //
    pub fn get_alias(command_value: *const Command) ?[]const u8 {
        if (command_value._aliases.items.len == 0) {
            return null;
        }
        return command_value._aliases.items[0];
    }

    //
    // Adds several other names the command is known by, as `alias` does for each, and returns
    // this command, as commander.js `.aliases(aliases)` does.
    //
    pub fn aliases(
        command_value: *Command,
        gpa: Allocator,
        alias_names: []const []const u8,
    ) *Command {
        for (alias_names) |alias_name| {
            _ = command_value.alias(gpa, alias_name);
        }
        return command_value;
    }

    //
    // Returns every alias, borrowed from the command, as commander.js `.aliases()` with no
    // argument does.
    //
    pub fn get_aliases(command_value: *const Command) []const []const u8 {
        return command_value._aliases.items;
    }

    //
    // Sets usage text that replaces the generated `[options] [command] <args>` and returns this
    // command, as commander.js `.usage(str)` does. The text is borrowed.
    //
    pub fn usage(command_value: *Command, text: []const u8) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.custom_usage = text;
        assert(command_value.custom_usage != null);
        return command_value;
    }

    //
    // Returns the usage text, as commander.js `.usage()` with no argument does: the text `usage`
    // set, or `[options] [command] <args>` built from the declaration when there is none or it is
    // empty, as commander.js treats `usage('')`. Returns a string owned by the caller.
    //
    pub fn get_usage(command_value: *const Command, gpa: Allocator) Allocator.Error![]u8 {
        if (is_text_set(command_value.custom_usage)) {
            return gpa.dupe(u8, command_value.custom_usage.?);
        }
        var result: std.Io.Writer.Allocating = .init(gpa);
        errdefer result.deinit();

        var is_first = true;
        var has_options = command_value.options.items.len > 0;
        if (command_value.help_option_state != .disabled) {
            has_options = true;
        }
        if (has_options) {
            result.writer.writeAll("[options]") catch return error.OutOfMemory;
            is_first = false;
        }
        if (command_value.commands.items.len > 0) {
            if (!is_first) {
                result.writer.writeByte(' ') catch return error.OutOfMemory;
            }
            result.writer.writeAll("[command]") catch return error.OutOfMemory;
            is_first = false;
        }
        for (command_value.registered_arguments.items) |registered| {
            if (!is_first) {
                result.writer.writeByte(' ') catch return error.OutOfMemory;
            }
            argument_module.write_human_readable_arg_name(&result.writer, registered) catch {
                return error.OutOfMemory;
            };
            is_first = false;
        }
        return result.toOwnedSlice();
    }

    //
    // Sets the heading the command is listed under in its parent's help and returns this
    // command, as commander.js `.helpGroup(heading)` does. The heading is borrowed.
    //
    pub fn help_group(command_value: *Command, heading: []const u8) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.help_group_heading = heading;
        assert(command_value.help_group_heading != null);
        return command_value;
    }

    //
    // Returns the heading the command is listed under in its parent's help, or an empty string
    // when it has none, as commander.js `.helpGroup()` with no argument does.
    //
    pub fn get_help_group(command_value: *const Command) []const u8 {
        return command_value.help_group_heading orelse "";
    }

    //
    // Sets the heading given to subcommands added from now on that do not set their own, and
    // returns this command, as commander.js `.commandsGroup(heading)` does. The heading is
    // borrowed.
    //
    pub fn commands_group(command_value: *Command, heading: []const u8) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.commands_group_heading = heading;
        assert(command_value.commands_group_heading != null);
        return command_value;
    }

    //
    // Returns the heading `commands_group` set, or an empty string when there is none, as
    // commander.js `.commandsGroup()` with no argument does.
    //
    pub fn get_commands_group(command_value: *const Command) []const u8 {
        return command_value.commands_group_heading orelse "";
    }

    //
    // Sets the heading given to options added from now on that do not set their own, and
    // returns this command, as commander.js `.optionsGroup(heading)` does. The heading is
    // borrowed.
    //
    pub fn options_group(command_value: *Command, heading: []const u8) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.options_group_heading = heading;
        assert(command_value.options_group_heading != null);
        return command_value;
    }

    //
    // Returns the heading `options_group` set, or an empty string when there is none, as
    // commander.js `.optionsGroup()` with no argument does.
    //
    pub fn get_options_group(command_value: *const Command) []const u8 {
        return command_value.options_group_heading orelse "";
    }

    //
    // Sets whether unknown options are treated as operands instead of being an error, and
    // returns this command, as commander.js `.allowUnknownOption(allowUnknown)` does.
    //
    pub fn allow_unknown_option(command_value: *Command, allow_unknown: bool) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value._allow_unknown_option = allow_unknown;
        assert(command_value._allow_unknown_option == allow_unknown);
        return command_value;
    }

    //
    // Sets whether more operands than declared arguments is allowed instead of being an error,
    // and returns this command, as commander.js `.allowExcessArguments(allowExcess)` does.
    //
    pub fn allow_excess_arguments(command_value: *Command, allow_excess: bool) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value._allow_excess_arguments = allow_excess;
        assert(command_value._allow_excess_arguments == allow_excess);
        return command_value;
    }

    //
    // Sets whether a short flag with an optional value takes the rest of its word as the value,
    // as in `-d80`, and returns this command, as commander.js
    // `.combineFlagAndOptionalValue(combine)` does.
    //
    pub fn combine_flag_and_optional_value(command_value: *Command, combine: bool) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value._combine_flag_and_optional_value = combine;
        assert(command_value._combine_flag_and_optional_value == combine);
        return command_value;
    }

    //
    // Sets whether program options are recognised only before the subcommand, so subcommands can
    // reuse them, and returns this command, as commander.js `.enablePositionalOptions(positional)`
    // does.
    //
    pub fn enable_positional_options(command_value: *Command, positional: bool) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value._enable_positional_options = positional;
        assert(command_value._enable_positional_options == positional);
        return command_value;
    }

    //
    // Sets what is written after an error message and returns this command, as commander.js
    // `.showHelpAfterError(displayHelp)` does: `.help` for `true`, `.disabled` for `false`, and
    // `.message` for a string.
    //
    pub fn show_help_after_error(command_value: *Command, setting: ShowHelpAfterError) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value._show_help_after_error = setting;
        const stored_tag = std.meta.activeTag(command_value._show_help_after_error);
        assert(stored_tag == std.meta.activeTag(setting));
        return command_value;
    }

    //
    // Sets whether unknown options and commands get a "(Did you mean ...?)" suggestion, and
    // returns this command, as commander.js `.showSuggestionAfterError(displaySuggestion)` does.
    //
    pub fn show_suggestion_after_error(command_value: *Command, display: bool) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value._show_suggestion_after_error = display;
        assert(command_value._show_suggestion_after_error == display);
        return command_value;
    }

    //
    // Replaces how help is laid out with `configuration` and returns this command, as
    // commander.js `.configureHelp(configuration)` does.
    //
    pub fn configure_help(command_value: *Command, configuration: Help) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.help_configuration = configuration;
        return command_value;
    }

    //
    // Returns the help configuration, for the program to read or change, as commander.js
    // `.configureHelp()` with no argument returns its configuration object.
    //
    pub fn get_configure_help(command_value: *Command) *Help {
        return &command_value.help_configuration;
    }

    //
    // Replaces where and how output is written with `configuration` and returns this command, as
    // commander.js `.configureOutput(configuration)` does. commander.js merges the properties it
    // is given into the configuration it has; a Zig struct cannot tell a field that was given
    // from one left at its default, so every field is replaced. To change some fields only,
    // change them through `get_configure_output`.
    //
    pub fn configure_output(
        command_value: *Command,
        configuration: OutputConfiguration,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.output = configuration;
        return command_value;
    }

    //
    // Returns the output configuration, for the program to read or change, as commander.js
    // `.configureOutput()` with no argument returns its configuration object.
    //
    pub fn get_configure_output(command_value: *Command) *OutputConfiguration {
        return &command_value.output;
    }

    //
    // Sets the command name from a file path: its base name without the extension, so a program
    // run as `/usr/bin/pizza.exe` is named `pizza`. Returns this command, as commander.js
    // `.nameFromFilename()` does.
    //
    pub fn name_from_filename(command_value: *Command, filename: []const u8) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        const base_name = std.fs.path.basename(filename);
        const extension = std.fs.path.extension(base_name);
        command_value._name = base_name[0 .. base_name.len - extension.len];
        assert(command_value._name.len <= filename.len);
        return command_value;
    }

    //
    // Adds extra help text at `position`, as a listener on the help event for that position, such
    // as `afterHelp` for `.after`, and returns this command, as commander.js `.addHelpText()`
    // does. The text is written in turn with the listeners added with `on` for the same event. A
    // failure to allocate is recorded in `first_error`.
    //
    pub fn add_help_text(
        command_value: *Command,
        gpa: Allocator,
        position: HelpTextPosition,
        text: HelpText,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__add_listener(gpa, "{s}", .{help_event_name(position)}, .{
            .help_text = text,
        }) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Makes the help option from its flags and description, made with `create_option`, and
    // returns this command, as commander.js `.helpOption(flags, description)` does. When flags
    // or a description are given, or a `help_group`, the help option is listed under
    // `options_group_heading` as it is when this is called; a later heading leaves it.
    // Subcommands added later with `command` share it. A failure is recorded in `first_error`.
    //
    pub fn help_option(
        command_value: *Command,
        gpa: Allocator,
        settings: HelpOptionSettings,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__help_option_fallible(gpa, settings) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `help_option`, returning the error instead of recording it. On error the
    // help option is not changed.
    //
    pub fn __help_option_fallible(
        command_value: *Command,
        gpa: Allocator,
        settings: HelpOptionSettings,
    ) DefinitionError!void {
        try command_value.made_help_options.ensureUnusedCapacity(gpa, 1);
        const made = try command_value.create_option(
            gpa,
            settings.flags orelse "-h, --help",
            settings.description orelse "display help for command",
        );
        if (settings.help_group) |heading| {
            made.help_group_heading = heading;
        }
        command_value.made_help_options.appendAssumeCapacity(made);
        command_value.help_option_state = .{
            .made = made,
        };

        var is_group_set = settings.help_group != null;
        if (is_text_set(settings.flags)) {
            is_group_set = true;
        }
        if (is_text_set(settings.description)) {
            is_group_set = true;
        }
        if (is_group_set) {
            command_value.__init_option_group(made);
        }
    }

    //
    // Uses `help_option_value`, made with `create_option` or `Option.create`, as the help option,
    // listed under `options_group_heading` unless it has a heading of its own, and returns this
    // command, as commander.js `.addHelpOption()` does. Subcommands added later with `command`
    // share it. The command takes ownership of the option whatever happens: when this command
    // already has a `first_error`, or the option cannot be kept, it records the error and frees
    // the option. An option with a `first_error` of its own is kept, and `check_definition`
    // returns its error.
    //
    pub fn add_help_option(
        command_value: *Command,
        gpa: Allocator,
        help_option_value: *Option,
    ) *Command {
        if (command_value.first_error != null) {
            help_option_value.destroy(gpa);
            return command_value;
        }
        const made_options = command_value.made_help_options.items;
        assert(std.mem.indexOfScalar(*Option, made_options, help_option_value) == null);
        command_value.made_help_options.append(gpa, help_option_value) catch |err| {
            help_option_value.destroy(gpa);
            command_value.__record_error(err);
            return command_value;
        };
        command_value.help_option_state = .{
            .made = help_option_value,
        };
        command_value.__init_option_group(help_option_value);
        return command_value;
    }

    //
    // Turns the help option on or off and returns this command, as commander.js
    // `.helpOption(true)` and `.helpOption(false)` do. Turning it on keeps a help option
    // customised with `help_option`; turning it off forgets it. Turning it on when the command
    // has an options group heading makes the help option now and lists it under
    // `options_group_heading`. A failure is recorded in `first_error`.
    //
    pub fn enable_help_option(
        command_value: *Command,
        gpa: Allocator,
        enable: bool,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__enable_help_option_fallible(gpa, enable) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `enable_help_option`, returning the error instead of recording it.
    //
    pub fn __enable_help_option_fallible(
        command_value: *Command,
        gpa: Allocator,
        enable: bool,
    ) DefinitionError!void {
        if (!enable) {
            command_value.help_option_state = .disabled;
            return;
        }
        if (command_value.help_option_state == .disabled) {
            command_value.help_option_state = .lazy;
        }
        if (is_text_set(command_value.options_group_heading)) {
            const made = (try command_value.__get_help_option(gpa)).?;
            command_value.__init_option_group(made);
        }
    }

    //
    // Returns the help option, making it with `help_option` and the default flags the first
    // time, or null when it is turned off.
    //
    pub fn __get_help_option(command_value: *Command, gpa: Allocator) DefinitionError!?*Option {
        switch (command_value.help_option_state) {
            .disabled => {
                return null;
            },
            .made => |made| {
                return made;
            },
            .lazy => {
                try command_value.__help_option_fallible(gpa, .{});
                return command_value.help_option_state.made;
            },
        }
    }

    //
    // Lists `new_option` under `options_group_heading` unless it has a heading of its own. An
    // empty heading counts as none, as in commander.js `_initOptionGroup`.
    //
    pub fn __init_option_group(command_value: *const Command, new_option: *Option) void {
        if (!is_text_set(command_value.options_group_heading)) {
            return;
        }
        if (is_text_set(new_option.help_group_heading)) {
            return;
        }
        new_option.help_group_heading = command_value.options_group_heading;
    }

    //
    // Lists `subcommand` under `commands_group_heading` unless it has a heading of its own. An
    // empty heading counts as none, as in commander.js `_initCommandGroup`.
    //
    pub fn __init_command_group(command_value: *const Command, subcommand: *Command) void {
        if (!is_text_set(command_value.commands_group_heading)) {
            return;
        }
        if (is_text_set(subcommand.help_group_heading)) {
            return;
        }
        subcommand.help_group_heading = command_value.commands_group_heading;
    }

    //
    // Returns the value of the option stored under `key`, or null when it has none.
    //
    pub fn get_option_value(command_value: *const Command, key: []const u8) ?Value {
        return command_value.option_values.get(key);
    }

    //
    // Sets the value of the option stored under `key`, with no source, and returns this command,
    // as commander.js `.setOptionValue()` does. The value is copied. A failure to allocate is
    // recorded in `first_error`.
    //
    pub fn set_option_value(
        command_value: *Command,
        gpa: Allocator,
        key: []const u8,
        value: Value,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__set_option_value_fallible(gpa, key, value, null) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Sets the value of the option stored under `key` and where it came from, and returns this
    // command, as commander.js `.setOptionValueWithSource()` does. The value is copied. A
    // program uses it to apply its own configuration with source `.config`. A failure to
    // allocate is recorded in `first_error`.
    //
    pub fn set_option_value_with_source(
        command_value: *Command,
        gpa: Allocator,
        key: []const u8,
        value: Value,
        source: ValueSource,
    ) *Command {
        if (command_value.first_error != null) {
            return command_value;
        }
        command_value.__set_option_value_fallible(gpa, key, value, source) catch |err| {
            command_value.__record_error(err);
        };
        return command_value;
    }

    //
    // Does the work of `set_option_value` and `set_option_value_with_source`, returning the error
    // instead of recording it, for them and for the parse, which must stop on the error. On error
    // the stored values are not changed.
    //
    pub fn __set_option_value_fallible(
        command_value: *Command,
        gpa: Allocator,
        key: []const u8,
        value: Value,
        source: ?ValueSource,
    ) Allocator.Error!void {
        const copy = try value_module.clone_value(gpa, value);
        errdefer value_module.free_value(gpa, copy);

        try command_value.__store_option_value(gpa, key, copy, source);
    }

    //
    // Stores `value`, which the command takes ownership of, under `key`, freeing the value it
    // replaces. On error the caller still owns `value`.
    //
    pub fn __store_option_value(
        command_value: *Command,
        gpa: Allocator,
        key: []const u8,
        value: Value,
        source: ?ValueSource,
    ) Allocator.Error!void {
        try command_value.option_values.ensureUnusedCapacity(gpa, 1);
        try command_value.option_value_sources.ensureUnusedCapacity(gpa, 1);

        if (command_value.option_values.getPtr(key)) |existing| {
            value_module.free_value(gpa, existing.*);
            existing.* = value;
        } else {
            const owned_key = try gpa.dupe(u8, key);
            command_value.option_values.putAssumeCapacity(owned_key, value);
        }
        if (command_value.option_value_sources.getPtr(key)) |existing_source| {
            existing_source.* = source;
        } else {
            const owned_key = gpa.dupe(u8, key) catch |err| {
                const removed = command_value.option_values.fetchSwapRemove(key).?;
                gpa.free(removed.key);
                return err;
            };
            command_value.option_value_sources.putAssumeCapacity(owned_key, source);
        }
        assert(command_value.option_values.contains(key));
        assert(command_value.option_value_sources.contains(key));
    }

    //
    // Returns where the value of the option stored under `key` came from, or null when it was set
    // without a source or has no value.
    //
    pub fn get_option_value_source(command_value: *const Command, key: []const u8) ?ValueSource {
        return command_value.option_value_sources.get(key) orelse null;
    }

    //
    // Returns where the value under `key` came from, looking at this command and its ancestors.
    // As in commander.js, the outermost command with a value wins.
    //
    pub fn get_option_value_source_with_globals(
        command_value: *const Command,
        key: []const u8,
    ) ?ValueSource {
        var source: ?ValueSource = null;
        var current: ?*const Command = command_value;
        while (current) |each_command| {
            if (each_command.option_value_sources.get(key)) |each_source| {
                source = each_source;
            }
            current = each_command.parent;
        }
        return source;
    }

    //
    // Returns the option values of this command, keyed by attribute name.
    //
    pub fn opts(command_value: *const Command) *const OptionValueMap {
        return &command_value.option_values;
    }

    //
    // Returns the option values of this command and its ancestors in one map; an ancestor's value
    // replaces this command's for the same key, as in commander.js. The map is owned by the
    // caller; its keys and values are borrowed from the commands.
    //
    pub fn opts_with_globals(
        command_value: *const Command,
        gpa: Allocator,
    ) Allocator.Error!OptionValueMap {
        var combined: OptionValueMap = .empty;
        errdefer combined.deinit(gpa);

        var current: ?*const Command = command_value;
        while (current) |each_command| {
            var iterator = each_command.option_values.iterator();
            while (iterator.next()) |entry| {
                try combined.put(gpa, entry.key_ptr.*, entry.value_ptr.*);
            }
            current = each_command.parent;
        }
        return combined;
    }

    //
    // Parses `argv`, sets the option values and arguments, runs the chosen command's action and
    // returns this command, as commander.js `.parse()` does. It first returns the first error a
    // declaration method recorded, from `check_definition`, so a declaration that failed is
    // never parsed. When the parse stops for help, the version or a user error, it writes the
    // output and ends the process with the exit code, unless `exit_override` was used: then
    // `exit_error` holds the exit code and message and the exit callback runs, which by default
    // makes the parse return `error.CommanderError`. Errors from actions and hooks are returned
    // as they are. `io` is passed on to the actions and hooks that run.
    //
    pub fn parse(
        command_value: *Command,
        gpa: Allocator,
        io: std.Io,
        argv: []const [:0]const u8,
        options: ParseOptions,
    ) anyerror!*Command {
        try command_value.check_definition();
        assert(command_value != inert_command);
        const strings: []const []const u8 = @ptrCast(argv);
        assert(strings.len == argv.len);
        command_value.__clear_exit_error(gpa);
        try command_value.__prepare_for_parse(gpa);
        const user_args = try command_value.__prepare_user_args(gpa, strings, options.from);
        const context: ParseContext = .{
            .environ_map = options.environ_map,
        };
        try command_value.__parse_command(gpa, io, context, &.{}, user_args);
        return command_value;
    }

    //
    // Records the argument list and returns the user's part of it, and names the program from
    // its path when it has no name.
    //
    pub fn __prepare_user_args(
        command_value: *Command,
        gpa: Allocator,
        argv: []const []const u8,
        from: ParseFrom,
    ) Allocator.Error![]const []const u8 {
        try command_value.raw_args.appendSlice(gpa, argv);
        var user_args = argv;
        switch (from) {
            .process => {
                if (argv.len > 0) {
                    command_value.script_path = argv[0];
                    user_args = argv[1..];
                }
            },
            .user => {},
        }
        if (command_value._name.len == 0) {
            if (command_value.script_path) |script_path| {
                _ = command_value.name_from_filename(script_path);
            }
        }
        if (command_value._name.len == 0) {
            command_value._name = "program";
        }
        assert(user_args.len <= argv.len);
        return user_args;
    }

    //
    // Gets the command ready to parse: the first time, gives a lone negated option a default of
    // true and saves the state; later times, restores that state so parses do not mix.
    //
    pub fn __prepare_for_parse(command_value: *Command, gpa: Allocator) Allocator.Error!void {
        if (command_value.saved_state == null) {
            for (command_value.options.items) |each_option| {
                if (!each_option.negate) {
                    continue;
                }
                if (each_option.default_value != null) {
                    continue;
                }
                if (command_value.get_option_value(each_option.attribute_name) != null) {
                    continue;
                }
                const long = each_option.long.?;
                const positive_flag = try std.fmt.allocPrint(gpa, "--{s}", .{long["--no-".len..]});
                defer gpa.free(positive_flag);

                if (command_value.find_option(positive_flag) == null) {
                    try command_value.__set_option_value_fallible(
                        gpa,
                        each_option.attribute_name,
                        .{
                            .boolean = true,
                        },
                        .default,
                    );
                }
            }
            try command_value.save_state_before_parse(gpa);
        } else {
            try command_value.restore_state_before_parse(gpa);
        }
    }

    //
    // Saves the name and option values, so `restore_state_before_parse` can undo a parse.
    //
    pub fn save_state_before_parse(command_value: *Command, gpa: Allocator) Allocator.Error!void {
        assert(command_value.saved_state == null);
        var saved: SavedState = .{
            .name = command_value._name,
            .option_values = .empty,
            .option_value_sources = .empty,
        };
        errdefer free_option_maps(gpa, &saved.option_values, &saved.option_value_sources);

        try clone_option_maps(
            gpa,
            &command_value.option_values,
            &command_value.option_value_sources,
            &saved.option_values,
            &saved.option_value_sources,
        );
        command_value.saved_state = saved;
    }

    //
    // Puts back the name and option values saved before the first parse and clears the results of
    // the last parse.
    //
    pub fn restore_state_before_parse(
        command_value: *Command,
        gpa: Allocator,
    ) Allocator.Error!void {
        const saved = &command_value.saved_state.?;
        var option_values: OptionValueMap = .empty;
        var option_value_sources: OptionSourceMap = .empty;
        errdefer free_option_maps(gpa, &option_values, &option_value_sources);

        try clone_option_maps(
            gpa,
            &saved.option_values,
            &saved.option_value_sources,
            &option_values,
            &option_value_sources,
        );
        free_option_maps(gpa, &command_value.option_values, &command_value.option_value_sources);
        command_value.option_values = option_values;
        command_value.option_value_sources = option_value_sources;
        command_value._name = saved.name;
        command_value.script_path = null;
        command_value.__clear_parse_results(gpa);
    }

    //
    // Empties the lists a parse fills: the raw arguments, the remaining arguments and the
    // processed arguments, freeing the processed values.
    //
    pub fn __clear_parse_results(command_value: *Command, gpa: Allocator) void {
        command_value.raw_args.clearRetainingCapacity();
        command_value.args.clearRetainingCapacity();
        for (command_value.processed_args.items) |processed| {
            if (processed) |processed_value| {
                value_module.free_value(gpa, processed_value);
            }
        }
        command_value.processed_args.clearRetainingCapacity();
        for (command_value.generated_args.items) |generated| {
            gpa.free(generated);
        }
        command_value.generated_args.clearRetainingCapacity();
        assert(command_value.processed_args.items.len == 0);
    }

    //
    // Frees the error of the last parse.
    //
    pub fn __clear_exit_error(command_value: *Command, gpa: Allocator) void {
        if (command_value.exit_error) |exit_error_value| {
            gpa.free(exit_error_value.message);
        }
        command_value.exit_error = null;
    }

    //
    // Parses the options in `unknown_args`, then dispatches to a subcommand, shows help, or checks
    // the arguments and runs this command's action. `operands` are operands a parent already
    // found. This is the commander.js `_parseCommand`.
    //
    pub fn __parse_command(
        command_value: *Command,
        gpa: Allocator,
        io: std.Io,
        context: ParseContext,
        operands_before: []const []const u8,
        unknown_args: []const []const u8,
    ) anyerror!void {
        var parsed = try command_value.parse_options(gpa, unknown_args);
        defer parsed.deinit(gpa);

        try command_value.__parse_options_env(gpa, context);
        try command_value.__parse_options_implied(gpa);

        var operands: std.ArrayList([]const u8) = .empty;
        defer operands.deinit(gpa);

        try operands.appendSlice(gpa, operands_before);
        try operands.appendSlice(gpa, parsed.operands.items);
        const unknown = parsed.unknown.items;
        command_value.args.clearRetainingCapacity();
        try command_value.args.appendSlice(gpa, operands.items);
        try command_value.args.appendSlice(gpa, unknown);

        if (operands.items.len > 0) {
            if (command_value.find_command(operands.items[0]) != null) {
                return command_value.__dispatch_subcommand(
                    gpa,
                    io,
                    context,
                    operands.items[0],
                    operands.items[1..],
                    unknown,
                );
            }
            if (try command_value.__get_help_command(gpa)) |help_command_value| {
                if (std.mem.eql(u8, operands.items[0], help_command_value._name)) {
                    var subcommand_name: ?[]const u8 = null;
                    if (operands.items.len > 1) {
                        subcommand_name = operands.items[1];
                    }
                    return command_value.__dispatch_help_command(gpa, io, context, subcommand_name);
                }
            }
        }
        if (command_value.default_command_name) |default_name| {
            try command_value.__output_help_if_requested(gpa, unknown);
            return command_value.__dispatch_subcommand(
                gpa,
                io,
                context,
                default_name,
                operands.items,
                unknown,
            );
        }
        if (command_value.commands.items.len > 0) {
            if (command_value.args.items.len == 0) {
                if (command_value.action_handler == null) {
                    return command_value.help(gpa, .{
                        .is_error = true,
                    });
                }
            }
        }

        try command_value.__output_help_if_requested(gpa, unknown);
        try command_value.__check_for_missing_mandatory_options(gpa);
        try command_value.__check_for_conflicting_options(gpa);

        const command_event = try std.fmt.allocPrint(gpa, "command:{s}", .{command_value._name});
        defer gpa.free(command_event);

        const command_event_args: EventArgs = .{
            .command = .{
                .operands = operands.items,
                .unknown = unknown,
            },
        };
        if (command_value.action_handler) |handler| {
            try command_value.__check_for_unknown_options(gpa, unknown);
            try command_value.__process_arguments(gpa);
            try command_value.__call_hooks(gpa, io, .pre_action);
            try handler(gpa, io, command_value);
            if (command_value.parent) |parent_command| {
                _ = try parent_command.emit(gpa, command_event, command_event_args);
            }
            try command_value.__call_hooks(gpa, io, .post_action);
            return;
        }
        if (command_value.parent) |parent_command| {
            if (parent_command.listener_count(command_event) > 0) {
                try command_value.__check_for_unknown_options(gpa, unknown);
                try command_value.__process_arguments(gpa);
                _ = try parent_command.emit(gpa, command_event, command_event_args);
                return;
            }
        }
        if (operands.items.len > 0) {
            if (command_value.find_command("*") != null) {
                return command_value.__dispatch_subcommand(
                    gpa,
                    io,
                    context,
                    "*",
                    operands.items,
                    unknown,
                );
            }
            if (command_value.listener_count("command:*") > 0) {
                //
                // As in commander.js, the unknown options are not checked, so the listener can
                // suggest a subcommand for a misspelt name.
                //
                _ = try command_value.emit(gpa, "command:*", command_event_args);
                return;
            }
            if (command_value.commands.items.len > 0) {
                return command_value.unknown_command(gpa);
            }
            try command_value.__check_for_unknown_options(gpa, unknown);
            try command_value.__process_arguments(gpa);
            return;
        }
        if (command_value.commands.items.len > 0) {
            try command_value.__check_for_unknown_options(gpa, unknown);
            return command_value.help(gpa, .{
                .is_error = true,
            });
        }
        try command_value.__check_for_unknown_options(gpa, unknown);
        try command_value.__process_arguments(gpa);
    }

    //
    // Reports the first unknown option, when there is one.
    //
    pub fn __check_for_unknown_options(
        command_value: *Command,
        gpa: Allocator,
        unknown: []const []const u8,
    ) anyerror!void {
        if (unknown.len > 0) {
            try command_value.unknown_option(gpa, unknown[0]);
        }
    }

    //
    // Runs the pre-subcommand hooks, then parses the rest of the command line with the subcommand
    // named `subcommand_name`. Shows help as an error when there is no such subcommand.
    //
    pub fn __dispatch_subcommand(
        command_value: *Command,
        gpa: Allocator,
        io: std.Io,
        context: ParseContext,
        subcommand_name: []const u8,
        operands: []const []const u8,
        unknown: []const []const u8,
    ) anyerror!void {
        const subcommand = command_value.find_command(subcommand_name) orelse {
            return command_value.help(gpa, .{
                .is_error = true,
            });
        };
        try subcommand.__prepare_for_parse(gpa);
        for (command_value.hooks.items) |entry| {
            if (entry.event == .pre_subcommand) {
                try entry.hook.hook_fn(gpa, io, entry.hook.context, command_value, subcommand);
            }
        }
        return subcommand.__parse_command(gpa, io, context, operands, unknown);
    }

    //
    // Handles `help [command]`: shows this command's help, or the named subcommand's help. An
    // unknown name is dispatched with the help flag, which shows this command's help as an error.
    //
    pub fn __dispatch_help_command(
        command_value: *Command,
        gpa: Allocator,
        io: std.Io,
        context: ParseContext,
        subcommand_name: ?[]const u8,
    ) anyerror!void {
        const help_target_name = subcommand_name orelse {
            return command_value.help(gpa, .{});
        };
        if (command_value.find_command(help_target_name)) |subcommand| {
            return subcommand.help(gpa, .{});
        }
        var help_flag: []const u8 = "--help";
        if (try command_value.__get_help_option(gpa)) |help_option_value| {
            help_flag = help_option_value.long orelse help_option_value.short.?;
        }
        return command_value.__dispatch_subcommand(
            gpa,
            io,
            context,
            help_target_name,
            &.{},
            &.{help_flag},
        );
    }

    //
    // Runs the hooks for `event` from the outermost command inward; post-action hooks run in the
    // reverse order. Each hook gets the command it was added to and this command.
    //
    pub fn __call_hooks(
        command_value: *Command,
        gpa: Allocator,
        io: std.Io,
        event: HookEvent,
    ) anyerror!void {
        assert(event != .pre_subcommand);
        var chain: [max_command_depth]*Command = undefined;
        const depth = command_and_ancestors(command_value, &chain);

        if (event == .pre_action) {
            var index = depth;
            while (index > 0) {
                index -= 1;
                const hooked = chain[index];
                for (hooked.hooks.items) |entry| {
                    if (entry.event == event) {
                        try entry.hook.hook_fn(gpa, io, entry.hook.context, hooked, command_value);
                    }
                }
            }
            return;
        }
        for (chain[0..depth]) |hooked| {
            var hook_index = hooked.hooks.items.len;
            while (hook_index > 0) {
                hook_index -= 1;
                const entry = hooked.hooks.items[hook_index];
                if (entry.event == event) {
                    try entry.hook.hook_fn(gpa, io, entry.hook.context, hooked, command_value);
                }
            }
        }
    }

    //
    // Checks that each required argument was given and that there are not more operands than
    // arguments, unless the last argument is variadic.
    //
    pub fn __check_number_of_arguments(command_value: *Command, gpa: Allocator) anyerror!void {
        const registered = command_value.registered_arguments.items;
        for (registered, 0..) |each_argument, index| {
            if (each_argument.required) {
                if (index >= command_value.args.items.len) {
                    return command_value.missing_argument(gpa, each_argument.name);
                }
            }
        }
        if (registered.len > 0) {
            if (registered[registered.len - 1].variadic) {
                return;
            }
        }
        if (command_value.args.items.len > registered.len) {
            try command_value.__excess_arguments(gpa, command_value.args.items);
        }
    }

    //
    // Works out the value of each declared argument from the operands, defaults, choices and
    // parsers, into `processed_args`.
    //
    pub fn __process_arguments(command_value: *Command, gpa: Allocator) anyerror!void {
        try command_value.__check_number_of_arguments(gpa);

        const args = command_value.args.items;
        for (command_value.registered_arguments.items, 0..) |declared, index| {
            try command_value.processed_args.ensureUnusedCapacity(gpa, 1);
            var processed: ?Value = null;
            if (declared.variadic) {
                if (index < args.len) {
                    processed = try command_value.__process_variadic_argument(
                        gpa,
                        declared,
                        args[index..],
                    );
                } else {
                    if (declared.default_value) |default_value| {
                        processed = try value_module.clone_value(gpa, default_value);
                    } else {
                        processed = .{
                            .list = try gpa.alloc(Value, 0),
                        };
                    }
                }
            } else {
                if (index < args.len) {
                    processed = try command_value.__process_argument_value(
                        gpa,
                        declared,
                        args[index],
                        declared.default_value,
                    );
                } else {
                    if (declared.default_value) |default_value| {
                        processed = try value_module.clone_value(gpa, default_value);
                    }
                }
            }
            command_value.processed_args.appendAssumeCapacity(processed);
        }
        assert(
            command_value.processed_args.items.len ==
                command_value.registered_arguments.items.len,
        );
    }

    //
    // Works out the value of a variadic argument from its operands: each is checked or parsed
    // with the previous result, as the commander.js `reduce` does. Returns the value owned by the
    // caller.
    //
    pub fn __process_variadic_argument(
        command_value: *Command,
        gpa: Allocator,
        declared: *const Argument,
        operands: []const []const u8,
    ) anyerror!Value {
        assert(operands.len > 0);
        if (declared.parser == null) {
            if (!declared.arg_choices_checked) {
                const items = try gpa.alloc(Value, operands.len);
                for (operands, 0..) |operand, index| {
                    items[index] = .{
                        .string = operand,
                    };
                }
                return .{
                    .list = items,
                };
            }
        }

        var previous: ?Value = declared.default_value;
        var is_previous_owned = false;
        errdefer {
            if (is_previous_owned) {
                value_module.free_value(gpa, previous.?);
            }
        }
        for (operands) |operand| {
            const next = try command_value.__process_argument_value(
                gpa,
                declared,
                operand,
                previous,
            );
            if (is_previous_owned) {
                value_module.free_value(gpa, previous.?);
            }
            previous = next;
            is_previous_owned = true;
        }
        assert(is_previous_owned);
        return previous.?;
    }

    //
    // Works out the value of one operand for `declared`: checks its choices or calls its parser
    // with `previous`, or keeps the text. Returns the value owned by the caller.
    //
    pub fn __process_argument_value(
        command_value: *Command,
        gpa: Allocator,
        declared: *const Argument,
        text: []const u8,
        previous: ?Value,
    ) anyerror!Value {
        if (declared.arg_choices_checked) {
            if (!is_choice(declared.arg_choices.?, text)) {
                return command_value.__invalid_choice(
                    gpa,
                    .{ .argument = declared },
                    text,
                    declared.arg_choices.?,
                );
            }
            if (declared.variadic) {
                //
                // commander.js `_collectValue` starts a new list when `previous` is the default
                // itself, so the first value replaces a list default rather than adding to it.
                //
                var collect_from = previous;
                if (value_module.is_same_list(previous, declared.default_value)) {
                    collect_from = null;
                }
                return value_module.append_value(gpa, collect_from, .{
                    .string = text,
                });
            }
            return .{
                .string = text,
            };
        }
        const parser = declared.parser orelse {
            return .{
                .string = text,
            };
        };
        var diagnostic: Diagnostic = .{};
        defer diagnostic.deinit(gpa);

        return arg_parser_module.call_parser(gpa, parser, .{
            .value = text,
            .previous = previous,
            .diagnostic = &diagnostic,
        }) catch |err| {
            if (err == error.InvalidArgument) {
                return command_value.__invalid_value(
                    gpa,
                    .{ .argument = declared },
                    text,
                    diagnostic.message(),
                );
            }
            return err;
        };
    }

    //
    // Splits `args` into operands and unknown arguments, setting the value of every option found.
    // Stops at `--`, takes values for options that need them, splits `-abc` into `-a -b -c`, and
    // reads `--name=value`. This is the commander.js `parseOptions`. Returns the lists owned by
    // the caller.
    //
    pub fn parse_options(
        command_value: *Command,
        gpa: Allocator,
        args: []const []const u8,
    ) anyerror!ParsedArguments {
        var parsed: ParsedArguments = .{};
        errdefer parsed.deinit(gpa);

        var is_collecting_unknown = false;
        var active_variadic_option: ?*Option = null;
        var active_group: ?[]const u8 = null;

        var index: usize = 0;
        while (index < args.len or active_group != null) {
            var arg: []const u8 = undefined;
            if (active_group) |group| {
                active_group = null;
                arg = group;
            } else {
                arg = args[index];
                index += 1;
            }

            if (std.mem.eql(u8, arg, "--")) {
                if (is_collecting_unknown) {
                    try parsed.unknown.append(gpa, arg);
                    try parsed.unknown.appendSlice(gpa, args[index..]);
                } else {
                    try parsed.operands.appendSlice(gpa, args[index..]);
                }
                break;
            }

            if (active_variadic_option) |variadic_option| {
                var is_value = !is_maybe_option(arg);
                if (!is_value) {
                    is_value = command_value.__is_negative_number_arg(arg);
                }
                if (is_value) {
                    try command_value.__emit_option(gpa, "option", variadic_option, .{
                        .option_value = arg,
                    });
                    continue;
                }
            }
            active_variadic_option = null;

            if (is_maybe_option(arg)) {
                if (command_value.find_option(arg)) |found| {
                    if (found.required) {
                        if (index >= args.len) {
                            return command_value.option_missing_argument(gpa, found);
                        }
                        const value = args[index];
                        index += 1;
                        try command_value.__emit_option(gpa, "option", found, .{
                            .option_value = value,
                        });
                    } else {
                        if (found.optional) {
                            var optional_value: ?[]const u8 = null;
                            if (index < args.len) {
                                var is_value = !is_maybe_option(args[index]);
                                if (!is_value) {
                                    is_value = command_value.__is_negative_number_arg(args[index]);
                                }
                                if (is_value) {
                                    optional_value = args[index];
                                    index += 1;
                                }
                            }
                            try command_value.__emit_option(gpa, "option", found, .{
                                .option_value = optional_value,
                            });
                        } else {
                            try command_value.__emit_option(gpa, "option", found, .none);
                        }
                    }
                    if (found.variadic) {
                        active_variadic_option = found;
                    }
                    continue;
                }
            }

            if (command_value.__find_short_group_option(arg)) |found| {
                const rest = arg[found.short.?.len..];
                var takes_rest = found.required;
                if (found.optional) {
                    if (command_value._combine_flag_and_optional_value) {
                        takes_rest = true;
                    }
                }
                if (takes_rest) {
                    try command_value.__emit_option(gpa, "option", found, .{
                        .option_value = rest,
                    });
                } else {
                    try command_value.__emit_option(gpa, "option", found, .none);
                    active_group = try command_value.__make_short_group(gpa, rest);
                }
                continue;
            }

            if (is_long_option_with_value(arg)) {
                const equals_index = std.mem.indexOfScalar(u8, arg, '=').?;
                if (command_value.find_option(arg[0..equals_index])) |found| {
                    var takes_value = found.required;
                    if (found.optional) {
                        takes_value = true;
                    }
                    if (takes_value) {
                        try command_value.__emit_option(gpa, "option", found, .{
                            .option_value = arg[equals_index + 1 ..],
                        });
                        continue;
                    }
                }
            }

            if (!is_collecting_unknown) {
                if (is_maybe_option(arg)) {
                    var is_negative_number_operand = false;
                    if (command_value.commands.items.len == 0) {
                        is_negative_number_operand = command_value.__is_negative_number_arg(arg);
                    }
                    if (!is_negative_number_operand) {
                        is_collecting_unknown = true;
                    }
                }
            }

            if (command_value._enable_positional_options or command_value._pass_through_options) {
                if (parsed.operands.items.len == 0) {
                    if (parsed.unknown.items.len == 0) {
                        if (command_value.find_command(arg) != null) {
                            try parsed.operands.append(gpa, arg);
                            try parsed.unknown.appendSlice(gpa, args[index..]);
                            break;
                        }
                        if (try command_value.__get_help_command(gpa)) |help_command_value| {
                            if (std.mem.eql(u8, arg, help_command_value._name)) {
                                try parsed.operands.append(gpa, arg);
                                try parsed.operands.appendSlice(gpa, args[index..]);
                                break;
                            }
                        }
                        if (command_value.default_command_name != null) {
                            try parsed.unknown.append(gpa, arg);
                            try parsed.unknown.appendSlice(gpa, args[index..]);
                            break;
                        }
                    }
                }
            }

            var destination = &parsed.operands;
            if (is_collecting_unknown) {
                destination = &parsed.unknown;
            }
            if (command_value._pass_through_options) {
                try destination.append(gpa, arg);
                try destination.appendSlice(gpa, args[index..]);
                break;
            }
            try destination.append(gpa, arg);
        }
        return parsed;
    }

    //
    // Returns the option whose short flag starts `arg` when `arg` is a group of short options or
    // a short option with its value joined on, such as `-abc` or `-p80`, or null. As in
    // commander.js, the flag is a dash and one JavaScript character (UTF-16 code unit), so `-éx`
    // starts with `-é`; a character beyond U+FFFF is two code units, and no flag is half of one.
    //
    pub fn __find_short_group_option(command_value: *const Command, arg: []const u8) ?*Option {
        if (arg.len < 3) {
            return null;
        }
        if (arg[0] != '-') {
            return null;
        }
        if (arg[1] == '-') {
            return null;
        }
        const character_length = terminal_text_module.code_point_byte_length(arg[1..]);
        if (character_length == 4) {
            return null;
        }
        const flag_length = 1 + character_length;
        if (flag_length == arg.len) {
            return null;
        }
        const found = command_value.find_option(arg[0..flag_length]) orelse {
            return null;
        };
        assert(std.mem.eql(u8, found.short.?, arg[0..flag_length]));
        return found;
    }

    //
    // Makes the argument `-<rest>` for the rest of a group of short options, such as `-bc` after
    // `-a` is taken from `-abc`. The command owns the text until its next parse, because the
    // text can end up in `args` or as an option value.
    //
    pub fn __make_short_group(
        command_value: *Command,
        gpa: Allocator,
        rest: []const u8,
    ) Allocator.Error![]const u8 {
        assert(rest.len > 0);
        try command_value.generated_args.ensureUnusedCapacity(gpa, 1);
        const group = try gpa.alloc(u8, rest.len + 1);
        group[0] = '-';
        @memcpy(group[1..], rest);
        command_value.generated_args.appendAssumeCapacity(group);
        return group;
    }

    //
    // Returns whether `arg` is a negative number, such as `-3` or `-.5e2`, that should be read as
    // a value rather than an option. It is an option instead when any command in the chain has a
    // digit as a short flag.
    //
    pub fn __is_negative_number_arg(command_value: *const Command, arg: []const u8) bool {
        if (!is_negative_number_text(arg)) {
            return false;
        }
        var current: ?*const Command = command_value;
        while (current) |each_command| {
            for (each_command.options.items) |each_option| {
                if (each_option.short) |short| {
                    if (short.len == 2) {
                        if (short[0] == '-') {
                            if (std.ascii.isDigit(short[1])) {
                                return false;
                            }
                        }
                    }
                }
            }
            current = each_command.parent;
        }
        return true;
    }

    //
    // Emits `<event_prefix>:<name>` for an option found on the command line (`option`) or in the
    // environment (`optionEnv`), with its value or `.none` for an option that takes no value. The
    // listeners `add_option` and `version` added store the value or write the version.
    //
    pub fn __emit_option(
        command_value: *Command,
        gpa: Allocator,
        comptime event_prefix: []const u8,
        found: *const Option,
        event_args: EventArgs,
    ) anyerror!void {
        assert(event_args == .none or event_args == .option_value);
        const event_name = try std.fmt.allocPrint(gpa, event_prefix ++ ":{s}", .{found.name()});
        defer gpa.free(event_name);

        _ = try command_value.emit(gpa, event_name, event_args);
    }

    //
    // Works out and stores an option's value from what was given: applies the preset, calls the
    // parser or checks the choices, collects variadic values, and turns a flag into true (or false
    // for a negated option). This is the commander.js `handleOptionValue`.
    //
    pub fn __handle_option_value(
        command_value: *Command,
        gpa: Allocator,
        found: *Option,
        raw_value: RawOptionValue,
        source: ValueSource,
    ) anyerror!void {
        //
        // commander.js builds the "is invalid" message from the value before the preset is
        // applied: `null` for a missing optional value and `undefined` for a flag.
        //
        var target: OptionValueTarget = .{
            .option = found,
            .source = source,
            .quoted_text = "undefined",
        };
        var raw = raw_value;
        switch (raw_value) {
            .text => |text| {
                target.quoted_text = text;
            },
            .missing => {
                target.quoted_text = "null";
            },
            .flag => {},
        }
        var preset_value: ?Value = null;
        if (raw != .text) {
            if (found.preset_arg) |preset_arg| {
                switch (preset_arg) {
                    .string => |preset_text| {
                        raw = .{ .text = preset_text };
                    },
                    else => {
                        preset_value = preset_arg;
                    },
                }
            }
        }

        const previous = command_value.get_option_value(found.attribute_name);
        var result: ?Value = null;
        if (preset_value) |preset_arg| {
            result = try command_value.__preset_option_value(gpa, target, preset_arg);
        } else {
            switch (raw) {
                .missing => {},
                .flag => {
                    if (found.parser) |parser| {
                        result = try command_value.__call_option_parser(
                            gpa,
                            target,
                            parser,
                            null,
                            previous,
                        );
                    }
                },
                .text => |text| {
                    result = try command_value.__parse_option_text(gpa, target, text, previous);
                },
            }
        }

        const value = result orelse default_flag_value(found);
        errdefer value_module.free_value(gpa, value);

        try command_value.__store_option_value(gpa, found.attribute_name, value, source);
    }

    //
    // Works out an option value from its text: calls the parser, checks the choices, collects a
    // variadic value or keeps the text. Returns the value owned by the caller.
    //
    pub fn __parse_option_text(
        command_value: *Command,
        gpa: Allocator,
        target: OptionValueTarget,
        text: []const u8,
        previous: ?Value,
    ) anyerror!Value {
        const found = target.option;
        if (found.parser) |parser| {
            return command_value.__call_option_parser(gpa, target, parser, text, previous);
        }
        if (found.arg_choices_checked) {
            const allowed = found.arg_choices.?;
            if (!is_choice(allowed, text)) {
                return command_value.__invalid_choice(
                    gpa,
                    target.invalid_value_target(),
                    target.quoted_text,
                    allowed,
                );
            }
        }
        if (found.variadic) {
            return value_module.append_value(gpa, command_value.__collect_base(found), .{
                .string = text,
            });
        }
        return .{
            .string = text,
        };
    }

    //
    // Works out an option value from a preset that is not text, such as `.{ .integer = 20 }`.
    // commander.js passes the preset to the option's parser; a parser here takes text, so the
    // preset is kept as it is. The choices check still runs, and rejects the preset as
    // commander.js does, since a choice is text. A variadic option collects the preset. Returns
    // the value owned by the caller.
    //
    pub fn __preset_option_value(
        command_value: *Command,
        gpa: Allocator,
        target: OptionValueTarget,
        preset_arg: Value,
    ) anyerror!Value {
        assert(preset_arg != .string);
        const found = target.option;
        if (found.parser == null) {
            if (found.arg_choices_checked) {
                return command_value.__invalid_choice(
                    gpa,
                    target.invalid_value_target(),
                    target.quoted_text,
                    found.arg_choices.?,
                );
            }
            if (found.variadic) {
                const collect_from = command_value.__collect_base(found);
                return value_module.append_value(gpa, collect_from, preset_arg);
            }
        }
        return value_module.clone_value(gpa, preset_arg);
    }

    //
    // Returns the value a variadic option without a parser adds the next value to: its stored
    // value, or null to start a new list when the stored value is its default, as commander.js
    // `_collectValue` starts a new list when the previous value is the default itself.
    //
    pub fn __collect_base(command_value: *const Command, found: *const Option) ?Value {
        if (command_value.get_option_value_source(found.attribute_name)) |previous_source| {
            if (previous_source == .default) {
                return null;
            }
        }
        return command_value.get_option_value(found.attribute_name);
    }

    //
    // Calls an option's parser on `text`, turning a rejection into the commander.js "is invalid"
    // error. Returns the value owned by the caller.
    //
    pub fn __call_option_parser(
        command_value: *Command,
        gpa: Allocator,
        target: OptionValueTarget,
        parser: ArgParser,
        text: ?[]const u8,
        previous: ?Value,
    ) anyerror!Value {
        var diagnostic: Diagnostic = .{};
        defer diagnostic.deinit(gpa);

        return arg_parser_module.call_parser(gpa, parser, .{
            .value = text,
            .previous = previous,
            .diagnostic = &diagnostic,
        }) catch |err| {
            if (err == error.InvalidArgument) {
                return command_value.__invalid_value(
                    gpa,
                    target.invalid_value_target(),
                    target.quoted_text,
                    diagnostic.message(),
                );
            }
            return err;
        };
    }

    //
    // Reports a value that is not one of `allowed`, with the commander.js message
    // "Allowed choices are a, b.".
    //
    pub fn __invalid_choice(
        command_value: *Command,
        gpa: Allocator,
        target: InvalidValueTarget,
        text: []const u8,
        allowed: []const []const u8,
    ) anyerror {
        const joined = try std.mem.join(gpa, ", ", allowed);
        defer gpa.free(joined);

        const reason = try std.fmt.allocPrint(gpa, "Allowed choices are {s}.", .{joined});
        defer gpa.free(reason);

        return command_value.__invalid_value(gpa, target, text, reason);
    }

    //
    // Reports a value a parser or a choices check rejected, saying which option or argument it was
    // for and why.
    //
    pub fn __invalid_value(
        command_value: *Command,
        gpa: Allocator,
        target: InvalidValueTarget,
        text: []const u8,
        reason: []const u8,
    ) anyerror {
        var prefix: []u8 = undefined;
        switch (target) {
            .option => |option_target| {
                if (option_target.source == .env) {
                    prefix = try std.fmt.allocPrint(
                        gpa,
                        "error: option '{s}' value '{s}' from env '{s}' is invalid.",
                        .{
                            option_target.option.flags,
                            text,
                            option_target.option.env_var orelse "undefined",
                        },
                    );
                } else {
                    prefix = try std.fmt.allocPrint(
                        gpa,
                        "error: option '{s}' argument '{s}' is invalid.",
                        .{ option_target.option.flags, text },
                    );
                }
            },
            .argument => |argument_target| {
                prefix = try std.fmt.allocPrint(
                    gpa,
                    "error: command-argument value '{s}' is invalid for argument '{s}'.",
                    .{ text, argument_target.name },
                );
            },
        }
        defer gpa.free(prefix);

        const message = try std.fmt.allocPrint(gpa, "{s} {s}", .{ prefix, reason });
        defer gpa.free(message);

        return command_value.report_error(gpa, message, .{
            .code = .invalid_argument,
        });
    }

    //
    // Sets the value of every option with an environment variable that is set, unless the option
    // was given on the command line. Runs after the command line so a parser is called once.
    //
    pub fn __parse_options_env(
        command_value: *Command,
        gpa: Allocator,
        context: ParseContext,
    ) anyerror!void {
        const environ_map = context.environ_map orelse {
            return;
        };
        for (command_value.options.items) |each_option| {
            const env_name = each_option.env_var orelse {
                continue;
            };
            const env_value = environ_map.get(env_name) orelse {
                continue;
            };
            var is_replaceable = command_value.get_option_value(each_option.attribute_name) == null;
            if (command_value.get_option_value_source(each_option.attribute_name)) |source| {
                switch (source) {
                    .default, .config, .env => {
                        is_replaceable = true;
                    },
                    .cli, .implied => {},
                }
            }
            if (!is_replaceable) {
                continue;
            }
            if (each_option.required or each_option.optional) {
                try command_value.__emit_option(gpa, "optionEnv", each_option, .{
                    .option_value = env_value,
                });
            } else {
                try command_value.__emit_option(gpa, "optionEnv", each_option, .none);
            }
        }
    }

    //
    // Sets the values implied by options the user gave, unless the user gave those options too.
    //
    pub fn __parse_options_implied(command_value: *Command, gpa: Allocator) Allocator.Error!void {
        for (command_value.options.items) |each_option| {
            if (each_option.implied.items.len == 0) {
                continue;
            }
            if (!command_value.__has_custom_option_value(each_option.attribute_name)) {
                continue;
            }
            const value = command_value.get_option_value(each_option.attribute_name).?;
            if (!option_module.is_value_from_option(
                command_value.options.items,
                value,
                each_option,
            )) {
                continue;
            }
            for (each_option.implied.items) |implied_value| {
                if (command_value.__has_custom_option_value(implied_value.name)) {
                    continue;
                }
                try command_value.__set_option_value_fallible(
                    gpa,
                    implied_value.name,
                    implied_value.value,
                    .implied,
                );
            }
        }
    }

    //
    // Returns whether the option under `key` has a value that did not come from a default or an
    // implication.
    //
    pub fn __has_custom_option_value(command_value: *const Command, key: []const u8) bool {
        if (command_value.get_option_value(key) == null) {
            return false;
        }
        const source = command_value.get_option_value_source(key) orelse {
            return true;
        };
        return source != .default and source != .implied;
    }

    //
    // Reports the first mandatory option without a value, in this command or its ancestors.
    //
    pub fn __check_for_missing_mandatory_options(
        command_value: *Command,
        gpa: Allocator,
    ) anyerror!void {
        var current: ?*Command = command_value;
        while (current) |each_command| {
            for (each_command.options.items) |each_option| {
                if (each_option.mandatory) {
                    if (each_command.get_option_value(each_option.attribute_name) == null) {
                        return each_command.missing_mandatory_option_value(gpa, each_option);
                    }
                }
            }
            current = each_command.parent;
        }
    }

    //
    // Reports the first pair of conflicting options that both have values not from defaults, in
    // this command or its ancestors.
    //
    pub fn __check_for_conflicting_options(command_value: *Command, gpa: Allocator) anyerror!void {
        var current: ?*Command = command_value;
        while (current) |each_command| {
            try each_command.__check_for_conflicting_local_options(gpa);
            current = each_command.parent;
        }
    }

    //
    // Reports the first pair of this command's options that conflict and both have values not
    // from defaults.
    //
    pub fn __check_for_conflicting_local_options(
        command_value: *Command,
        gpa: Allocator,
    ) anyerror!void {
        for (command_value.options.items) |each_option| {
            if (each_option.conflicts_with.items.len == 0) {
                continue;
            }
            if (!command_value.__is_defined_non_default(each_option)) {
                continue;
            }
            for (command_value.options.items) |defined| {
                if (!command_value.__is_defined_non_default(defined)) {
                    continue;
                }
                for (each_option.conflicts_with.items) |conflict_name| {
                    if (std.mem.eql(u8, conflict_name, defined.attribute_name)) {
                        return command_value.__conflicting_option(gpa, each_option, defined);
                    }
                }
            }
        }
    }

    //
    // Returns whether `each_option` has a value that is not its default.
    //
    pub fn __is_defined_non_default(
        command_value: *const Command,
        each_option: *const Option,
    ) bool {
        if (command_value.get_option_value(each_option.attribute_name) == null) {
            return false;
        }
        const source = command_value.get_option_value_source(each_option.attribute_name) orelse {
            return true;
        };
        return source != .default;
    }

    //
    // Reports that two options cannot be used together, naming each by the flag or environment
    // variable its value came from.
    //
    pub fn __conflicting_option(
        command_value: *Command,
        gpa: Allocator,
        first: *const Option,
        second: *const Option,
    ) anyerror {
        const first_text = try command_value.__conflict_description(gpa, first);
        defer gpa.free(first_text);

        const second_text = try command_value.__conflict_description(gpa, second);
        defer gpa.free(second_text);

        const message = try std.fmt.allocPrint(
            gpa,
            "error: {s} cannot be used with {s}",
            .{ first_text, second_text },
        );
        defer gpa.free(message);

        return command_value.report_error(gpa, message, .{
            .code = .conflicting_option,
        });
    }

    //
    // Describes where an option's value came from for a conflict message: `option '--flags'` or
    // `environment variable 'NAME'`. For an option with a negated partner, the partner that set
    // the value is named. Returns a string owned by the caller.
    //
    pub fn __conflict_description(
        command_value: *const Command,
        gpa: Allocator,
        given: *const Option,
    ) Allocator.Error![]u8 {
        const key = given.attribute_name;
        const value = command_value.get_option_value(key);
        var negative_option: ?*const Option = null;
        var positive_option: ?*const Option = null;
        for (command_value.options.items) |candidate| {
            if (!std.mem.eql(u8, candidate.attribute_name, key)) {
                continue;
            }
            if (candidate.negate) {
                if (negative_option == null) {
                    negative_option = candidate;
                }
            } else {
                if (positive_option == null) {
                    positive_option = candidate;
                }
            }
        }

        var best = positive_option orelse given;
        if (negative_option) |negative| {
            var negative_value: Value = .{
                .boolean = false,
            };
            if (negative.preset_arg) |preset_arg| {
                negative_value = preset_arg;
            }
            if (value) |stored| {
                if (value_module.are_values_equal(stored, negative_value)) {
                    best = negative;
                }
            }
        }

        var kind: []const u8 = "option";
        var label: []const u8 = best.flags;
        if (command_value.get_option_value_source(best.attribute_name)) |source| {
            if (source == .env) {
                //
                // A value set with source `.env` by the program can belong to an option with no
                // environment variable; commander.js then names `undefined`.
                //
                kind = "environment variable";
                label = best.env_var orelse "undefined";
            }
        }
        return std.fmt.allocPrint(gpa, "{s} '{s}'", .{ kind, label });
    }

    //
    // Writes `message` with `output_error`, and what `show_help_after_error` asks for, to the
    // error output, then ends the process with the exit code, or calls the exit callback (see
    // `exit_override`). The message and the `show_help_after_error` text are written unchanged,
    // colour codes and all, as commander.js writes them. A program calls it to report its own
    // errors the way commander.js reports parse errors; it is the Zig form of `.error()`.
    //
    pub fn report_error(
        command_value: *Command,
        gpa: Allocator,
        message: []const u8,
        error_options: ErrorOptions,
    ) anyerror {
        const line = try std.fmt.allocPrint(gpa, "{s}\n", .{message});
        defer gpa.free(line);

        const err_writer = command_value.output.err.?;
        const error_writer = command_value.output.output_error;
        try error_writer.write_fn(error_writer.context, line, err_writer);
        try err_writer.flush();
        switch (command_value._show_help_after_error) {
            .disabled => {},
            .message => |text| {
                try command_value.__write_err_line(text);
            },
            .help => {
                try command_value.__write_err("\n");
                try command_value.output_help(gpa, .{
                    .is_error = true,
                });
            },
        }
        try err_writer.flush();

        //
        // commander.js takes `exitCode || 1`, so an exit code of 0 reports 1.
        //
        var exit_code = error_options.exit_code;
        if (exit_code == 0) {
            exit_code = 1;
        }
        return command_value.__exit(
            gpa,
            exit_code,
            error_options.code,
            error_options.custom_code,
            try gpa.dupe(u8, message),
        );
    }

    //
    // Records why the parse stopped on the command that is being parsed (the outermost command),
    // taking ownership of `message`, then calls this command's exit callback and returns the
    // error the callback returns. When there is no callback, or it returns without an error,
    // flushes the output writers and ends the process with `exit_code`. This is the
    // commander.js `_exit`.
    //
    pub fn __exit(
        command_value: *Command,
        gpa: Allocator,
        exit_code: u8,
        code: ErrorCode,
        custom_code: ?[]const u8,
        message: []u8,
    ) anyerror {
        const exit_error = command_value.__record_exit_error(gpa, .{
            .exit_code = exit_code,
            .code = code,
            .custom_code = custom_code,
            .message = message,
        });
        if (command_value.exit_callback) |exit_callback| {
            try exit_callback.callback_fn(gpa, exit_callback.context, exit_error);
        }

        //
        // The process ends without running the program's `defer`s, so output still in a writer's
        // buffer would be lost.
        //
        try command_value.__flush_output();
        std.process.exit(exit_code);
    }

    //
    // Stores `exit_error` as `exit_error` of the command being parsed (the outermost command),
    // taking ownership of its message, and returns it for the exit callback.
    //
    pub fn __record_exit_error(
        command_value: *Command,
        gpa: Allocator,
        exit_error: CommanderError,
    ) *const CommanderError {
        var root = command_value;
        var depth: usize = 0;
        while (root.parent) |parent_command| {
            root = parent_command;
            depth += 1;
            assert(depth < max_command_depth);
        }
        root.__clear_exit_error(gpa);
        root.exit_error = exit_error;
        assert(root.exit_error != null);
        return &root.exit_error.?;
    }

    //
    // Flushes the standard output and error output writers, before the process ends or a
    // subcommand's process writes to the same outputs.
    //
    pub fn __flush_output(command_value: *Command) std.Io.Writer.Error!void {
        if (command_value.output.out) |out_writer| {
            try out_writer.flush();
        }
        if (command_value.output.err) |err_writer| {
            try err_writer.flush();
        }
    }

    //
    // Reports a missing required command-argument.
    //
    pub fn missing_argument(
        command_value: *Command,
        gpa: Allocator,
        argument_name: []const u8,
    ) anyerror {
        const message = try std.fmt.allocPrint(
            gpa,
            "error: missing required argument '{s}'",
            .{argument_name},
        );
        defer gpa.free(message);

        return command_value.report_error(gpa, message, .{
            .code = .missing_argument,
        });
    }

    //
    // Reports an option that needs a value but was given last.
    //
    pub fn option_missing_argument(
        command_value: *Command,
        gpa: Allocator,
        found: *const Option,
    ) anyerror {
        const message = try std.fmt.allocPrint(
            gpa,
            "error: option '{s}' argument missing",
            .{found.flags},
        );
        defer gpa.free(message);

        return command_value.report_error(gpa, message, .{
            .code = .option_missing_argument,
        });
    }

    //
    // Reports a mandatory option without a value.
    //
    pub fn missing_mandatory_option_value(
        command_value: *Command,
        gpa: Allocator,
        found: *const Option,
    ) anyerror {
        const message = try std.fmt.allocPrint(
            gpa,
            "error: required option '{s}' not specified",
            .{found.flags},
        );
        defer gpa.free(message);

        return command_value.report_error(gpa, message, .{
            .code = .missing_mandatory_option_value,
        });
    }

    //
    // Reports an unknown option with a suggestion, unless unknown options are allowed.
    //
    pub fn unknown_option(command_value: *Command, gpa: Allocator, flag: []const u8) anyerror!void {
        if (command_value._allow_unknown_option) {
            return;
        }
        var suggestion: []u8 = try gpa.alloc(u8, 0);
        defer gpa.free(suggestion);

        if (std.mem.startsWith(u8, flag, "--")) {
            if (command_value._show_suggestion_after_error) {
                var candidates: std.ArrayList([]const u8) = .empty;
                defer candidates.deinit(gpa);

                var current: ?*Command = command_value;
                while (current) |each_command| {
                    const helper = each_command.create_help();
                    var visible = try helper.visible_options(gpa, &helper, each_command);
                    defer visible.deinit(gpa);

                    for (visible.items.items) |visible_option| {
                        if (visible_option.long) |long| {
                            try candidates.append(gpa, long);
                        }
                    }
                    current = each_command.parent;
                    if (current) |next_command| {
                        if (next_command._enable_positional_options) {
                            current = null;
                        }
                    }
                }
                gpa.free(suggestion);
                suggestion = try suggest_similar_module.suggest_similar(
                    gpa,
                    flag,
                    candidates.items,
                );
            }
        }
        const message = try std.fmt.allocPrint(
            gpa,
            "error: unknown option '{s}'{s}",
            .{ flag, suggestion },
        );
        defer gpa.free(message);

        return command_value.report_error(gpa, message, .{
            .code = .unknown_option,
        });
    }

    //
    // Reports more operands than declared arguments, unless excess arguments are allowed.
    //
    pub fn __excess_arguments(
        command_value: *Command,
        gpa: Allocator,
        received: []const []const u8,
    ) anyerror!void {
        if (command_value._allow_excess_arguments) {
            return;
        }
        const expected = command_value.registered_arguments.items.len;
        var plural: []const u8 = "s";
        if (expected == 1) {
            plural = "";
        }
        var for_subcommand: []u8 = try gpa.alloc(u8, 0);
        defer gpa.free(for_subcommand);

        if (command_value.parent != null) {
            gpa.free(for_subcommand);
            for_subcommand = try std.fmt.allocPrint(gpa, " for '{s}'", .{command_value._name});
        }
        const details = try std.mem.join(gpa, ", ", received);
        defer gpa.free(details);

        const message = try std.fmt.allocPrint(
            gpa,
            "error: too many arguments{s}. Expected {d} argument{s} but got {d}: {s}.",
            .{ for_subcommand, expected, plural, received.len, details },
        );
        defer gpa.free(message);

        return command_value.report_error(gpa, message, .{
            .code = .excess_arguments,
        });
    }

    //
    // Reports an unknown subcommand with a suggestion.
    //
    pub fn unknown_command(command_value: *Command, gpa: Allocator) anyerror {
        const unknown_name = command_value.args.items[0];
        var suggestion: []u8 = try gpa.alloc(u8, 0);
        defer gpa.free(suggestion);

        if (command_value._show_suggestion_after_error) {
            var candidates: std.ArrayList([]const u8) = .empty;
            defer candidates.deinit(gpa);

            const helper = command_value.create_help();
            var visible = try helper.visible_commands(gpa, &helper, command_value);
            defer visible.deinit(gpa);

            for (visible.items) |visible_command| {
                try candidates.append(gpa, visible_command._name);
                if (visible_command.get_alias()) |alias_name| {
                    try candidates.append(gpa, alias_name);
                }
            }
            gpa.free(suggestion);
            suggestion = try suggest_similar_module.suggest_similar(
                gpa,
                unknown_name,
                candidates.items,
            );
        }
        const message = try std.fmt.allocPrint(
            gpa,
            "error: unknown command '{s}'{s}",
            .{ unknown_name, suggestion },
        );
        defer gpa.free(message);

        return command_value.report_error(gpa, message, .{
            .code = .unknown_command,
        });
    }

    //
    // Returns the command's help as text, for `is_error` help on the error output or ordinary
    // help on the standard output: makes a `Help` with `create_help`, calls its `prepare_context`
    // with that output's width and colour, and calls its `format_help`. Colour codes are removed
    // with `strip_color` when that output has no colour. Returns a string owned by the caller.
    //
    pub fn help_information(
        command_value: *Command,
        gpa: Allocator,
        context: HelpContextOptions,
    ) anyerror![]u8 {
        var helper = command_value.create_help();
        const output_context = try command_value.__get_output_context(context);
        helper.prepare_context(&helper, .{
            .is_error = output_context.is_error,
            .help_width = output_context.help_width,
            .output_has_colors = output_context.has_colors,
        });
        const text = try helper.format_help(gpa, &helper, command_value);
        if (output_context.has_colors) {
            return text;
        }
        defer gpa.free(text);

        return command_value.__strip_color(gpa, text);
    }

    //
    // Works out the output `context` names: the error output when `is_error` is set, otherwise
    // the standard output, with whether it shows colour and its width, from the output's
    // functions. It is the commander.js `_getOutputContext`.
    //
    pub fn __get_output_context(
        command_value: *const Command,
        context: HelpContextOptions,
    ) anyerror!OutputContext {
        const output = &command_value.output;
        var colors_getter = output.get_out_has_colors;
        var width_getter = output.get_out_help_width;
        if (context.is_error) {
            colors_getter = output.get_err_has_colors;
            width_getter = output.get_err_help_width;
        }
        const has_colors = try colors_getter.get_fn(colors_getter.context, output);
        const help_width = try width_getter.get_fn(width_getter.context, output);
        return .{
            .is_error = context.is_error,
            .has_colors = has_colors,
            .help_width = help_width,
        };
    }

    //
    // Returns `text` without colour codes, from the output's `strip_color`. Returns a string
    // owned by the caller.
    //
    pub fn __strip_color(
        command_value: *const Command,
        gpa: Allocator,
        text: []const u8,
    ) anyerror![]u8 {
        const stripper = command_value.output.strip_color;
        return stripper.strip_fn(gpa, stripper.context, text);
    }

    //
    // Writes the command's help to the standard output, or to the error output when `is_error`
    // is set, emitting the help events around it as commander.js `outputHelp` does:
    // `beforeAllHelp` on the program and then each command down to this one, `beforeHelp`, the
    // help, the help option's long flag (such as `--help`, deprecated), `afterHelp`, then
    // `afterAllHelp` on this command and then each command up to the program. Extra help text
    // from `add_help_text` is written by its listener on those events.
    //
    pub fn output_help(
        command_value: *Command,
        gpa: Allocator,
        context: HelpContextOptions,
    ) anyerror!void {
        return command_value.__output_help(gpa, context, null);
    }

    //
    // Writes the command's help to the standard output as `output_help` does, with the help text
    // replaced by what `callback` returns for it. It is the deprecated commander.js
    // `.outputHelp(cb)`, kept so programs ported from older commander.js code keep working;
    // `help_information` replaces it.
    //
    pub fn output_help_with_callback(
        command_value: *Command,
        gpa: Allocator,
        callback: HelpCallback,
    ) anyerror!void {
        return command_value.__output_help(gpa, .{}, callback);
    }

    //
    // Writes the help for `output_help` and `output_help_with_callback`, passing the help text
    // through `callback` when there is one.
    //
    pub fn __output_help(
        command_value: *Command,
        gpa: Allocator,
        context: HelpContextOptions,
        callback: ?HelpCallback,
    ) anyerror!void {
        var chain: [max_command_depth]*Command = undefined;
        const depth = command_and_ancestors(command_value, &chain);
        const output_context = try command_value.__get_output_context(context);
        const help_context: HelpTextContext = .{
            .is_error = output_context.is_error,
            .has_colors = output_context.has_colors,
            .command = command_value,
        };
        const help_event_args: EventArgs = .{
            .help = help_context,
        };

        var index = depth;
        while (index > 0) {
            index -= 1;
            _ = try chain[index].emit(gpa, "beforeAllHelp", help_event_args);
        }
        _ = try command_value.emit(gpa, "beforeHelp", help_event_args);

        const information = try command_value.help_information(gpa, context);
        defer gpa.free(information);

        if (callback) |help_callback| {
            const replaced = try help_callback.callback_fn(gpa, help_callback.context, information);
            defer gpa.free(replaced);

            try help_context.write(gpa, replaced);
        } else {
            try help_context.write(gpa, information);
        }

        if (try command_value.__get_help_option(gpa)) |help_option_value| {
            if (help_option_value.long) |long| {
                _ = try command_value.emit(gpa, long, .none);
            }
        }
        _ = try command_value.emit(gpa, "afterHelp", help_event_args);
        for (chain[0..depth]) |each_command| {
            _ = try each_command.emit(gpa, "afterAllHelp", help_event_args);
        }
    }

    //
    // Writes the help and stops the parse: exit code 1 when `is_error` is set, 0 otherwise.
    // It is the Zig form of `.help()`.
    //
    pub fn help(command_value: *Command, gpa: Allocator, context: HelpContextOptions) anyerror {
        try command_value.output_help(gpa, context);
        var exit_code: u8 = 0;
        if (context.is_error) {
            exit_code = 1;
        }
        return command_value.__exit(
            gpa,
            exit_code,
            .help,
            null,
            try gpa.dupe(u8, "(outputHelp)"),
        );
    }

    //
    // Writes the help with `output_help_with_callback` and stops the parse with exit code 0. It
    // is the deprecated commander.js `.help(cb)`.
    //
    pub fn help_with_callback(
        command_value: *Command,
        gpa: Allocator,
        callback: HelpCallback,
    ) anyerror {
        try command_value.output_help_with_callback(gpa, callback);
        return command_value.__exit(gpa, 0, .help, null, try gpa.dupe(u8, "(outputHelp)"));
    }

    //
    // Shows help and stops the parse when one of `args` is the help option.
    //
    pub fn __output_help_if_requested(
        command_value: *Command,
        gpa: Allocator,
        args: []const []const u8,
    ) anyerror!void {
        const help_option_value = try command_value.__get_help_option(gpa) orelse {
            return;
        };
        for (args) |arg| {
            if (help_option_value.is(arg)) {
                try command_value.output_help(gpa, .{});
                return command_value.__exit(
                    gpa,
                    0,
                    .help_displayed,
                    null,
                    try gpa.dupe(u8, "(outputHelp)"),
                );
            }
        }
    }

    //
    // Writes `text` and a line break to the standard output, unchanged, and flushes it.
    //
    pub fn __write_out_line(command_value: *Command, text: []const u8) std.Io.Writer.Error!void {
        const writer = command_value.output.out.?;
        try writer.print("{s}\n", .{text});
        try writer.flush();
    }

    //
    // Writes `text` and a line break to the error output, unchanged, and flushes it.
    //
    pub fn __write_err_line(command_value: *Command, text: []const u8) std.Io.Writer.Error!void {
        const writer = command_value.output.err.?;
        try writer.print("{s}\n", .{text});
        try writer.flush();
    }

    //
    // Writes `text` to the error output, unchanged, and flushes it.
    //
    pub fn __write_err(command_value: *Command, text: []const u8) std.Io.Writer.Error!void {
        const writer = command_value.output.err.?;
        try writer.writeAll(text);
        try writer.flush();
    }

    //
    // Returns the subcommand named `command_name` or with `command_name` as an alias, or null.
    //
    pub fn find_command(command_value: *const Command, command_name: []const u8) ?*Command {
        if (command_name.len == 0) {
            return null;
        }
        for (command_value.commands.items) |subcommand| {
            if (std.mem.eql(u8, subcommand._name, command_name)) {
                return subcommand;
            }
            for (subcommand._aliases.items) |alias_name| {
                if (std.mem.eql(u8, alias_name, command_name)) {
                    return subcommand;
                }
            }
        }
        return null;
    }

    //
    // Returns the option with `arg` as one of its flags, or null.
    //
    pub fn find_option(command_value: *const Command, arg: []const u8) ?*Option {
        for (command_value.options.items) |each_option| {
            if (each_option.is(arg)) {
                return each_option;
            }
        }
        return null;
    }
};

//
// Options for help output.
//
pub const HelpContextOptions = struct {
    //
    // Help goes to the error output because of an error.
    //
    is_error: bool = false,
};

//
// The option a value from the command line or the environment is for, as
// `__handle_option_value` passes it to the functions that check the value, so a rejection
// names the option and quotes what was given.
//
pub const OptionValueTarget = struct {
    //
    // The option the value is for.
    //
    option: *Option,

    //
    // Where the value came from.
    //
    source: ValueSource,

    //
    // The text an "is invalid" message quotes: the text given, or `null` for an optional value
    // left out and `undefined` for a flag, as commander.js quotes the value before the preset is
    // applied.
    //
    quoted_text: []const u8,

    //
    // Returns the target as `__invalid_value` takes it.
    //
    pub fn invalid_value_target(target: OptionValueTarget) InvalidValueTarget {
        return .{
            .option = .{
                .option = target.option,
                .source = target.source,
            },
        };
    }
};

//
// What an "is invalid" message names: an option and where its value came from, or a
// command-argument.
//
pub const InvalidValueTarget = union(enum) {
    //
    // An option, with where its value came from.
    //
    option: struct {
        option: *const Option,
        source: ValueSource,
    },

    //
    // A command-argument.
    //
    argument: *const Argument,
};

//
// The command `Command.command` returns when it cannot make the subcommand it was asked for, so
// the rest of a chain such as `program.command(gpa, "serve", .{}).option(...).action(...)` has a
// command to call and does nothing. The parent records why in its `first_error`. Its own
// `first_error` is `error.CommandNotCreated`, so every declaration method returns at once and
// never writes to it. It is a constant in read-only memory rather than a variable, so a write
// that slipped past that check would crash rather than change state shared by every program.
// It is never freed and is not part of any command tree.
//
pub const inert_command: *Command = @constCast(&Command{
    .first_error = error.CommandNotCreated,
});

//
// The deepest nesting of subcommands supported. Command lines nest a few levels at most; the
// bound lets ancestor chains live on the stack.
//
pub const max_command_depth: usize = 32;

//
// Fills `chain` with `command_value` and then its ancestors, outermost last, and returns how many
// there are. Hooks and help text walk this chain.
//
pub fn command_and_ancestors(command_value: *Command, chain: *[max_command_depth]*Command) usize {
    var depth: usize = 0;
    var current: ?*Command = command_value;
    while (current) |each_command| {
        assert(depth < max_command_depth);
        chain[depth] = each_command;
        depth += 1;
        current = each_command.parent;
    }
    assert(depth > 0);
    return depth;
}

//
// A command name and its argument declarations, split from strings such as `clone <source>`.
//
pub const NameAndArgs = struct {
    //
    // The first word.
    //
    name: []const u8,

    //
    // The rest, after the spaces that follow the name.
    //
    args: []const u8,
};

//
// Splits `text` into the first word and the rest, as commander.js does with `/([^ ]+) *(.*)/`.
//
pub fn split_name_and_args(text: []const u8) NameAndArgs {
    const trimmed = std.mem.trimStart(u8, text, " ");
    const space_index = std.mem.indexOfScalar(u8, trimmed, ' ') orelse trimmed.len;
    const name = trimmed[0..space_index];
    const args = std.mem.trimStart(u8, trimmed[space_index..], " ");
    assert(name.len + args.len <= text.len);
    return .{
        .name = name,
        .args = args,
    };
}

//
// Returns whether `arg` might be an option: longer than one character and starting with a dash.
//
pub fn is_maybe_option(arg: []const u8) bool {
    if (arg.len < 2) {
        return false;
    }
    return arg[0] == '-';
}

//
// Returns whether `arg` has the form `--name=value`.
//
pub fn is_long_option_with_value(arg: []const u8) bool {
    if (!std.mem.startsWith(u8, arg, "--")) {
        return false;
    }
    const equals_index = std.mem.indexOfScalar(u8, arg, '=') orelse {
        return false;
    };
    return equals_index > 2;
}

//
// Returns whether `arg` is a negative number in the form commander.js accepts:
// `-(digits | digits? . digits)` with an optional exponent.
//
pub fn is_negative_number_text(arg: []const u8) bool {
    if (arg.len < 2) {
        return false;
    }
    if (arg[0] != '-') {
        return false;
    }
    var index: usize = 1;
    var integer_digits: usize = 0;
    while (index < arg.len) {
        if (!std.ascii.isDigit(arg[index])) {
            break;
        }
        integer_digits += 1;
        index += 1;
    }
    var fraction_digits: usize = 0;
    var has_point = false;
    if (index < arg.len) {
        if (arg[index] == '.') {
            has_point = true;
            index += 1;
            while (index < arg.len) {
                if (!std.ascii.isDigit(arg[index])) {
                    break;
                }
                fraction_digits += 1;
                index += 1;
            }
        }
    }
    if (has_point) {
        if (fraction_digits == 0) {
            return false;
        }
    } else {
        if (integer_digits == 0) {
            return false;
        }
    }
    if (index == arg.len) {
        return true;
    }
    if (arg[index] != 'e') {
        if (arg[index] != 'E') {
            return false;
        }
    }
    index += 1;
    if (index < arg.len) {
        if (arg[index] == '+' or arg[index] == '-') {
            index += 1;
        }
    }
    var exponent_digits: usize = 0;
    while (index < arg.len) {
        if (!std.ascii.isDigit(arg[index])) {
            return false;
        }
        exponent_digits += 1;
        index += 1;
    }
    return exponent_digits > 0;
}

//
// Returns whether `listener` is the function `event_listener` with the same context, as
// EventEmitter compares listeners by identity, so `remove_listener` can find it.
//
pub fn is_same_listener(listener: Listener, event_listener: EventListener) bool {
    if (listener != .event_listener) {
        return false;
    }
    if (listener.event_listener.listener_fn != event_listener.listener_fn) {
        return false;
    }
    return listener.event_listener.context == event_listener.context;
}

//
// Returns whether `text` is given and not empty, as a JavaScript string is truthy. commander.js
// treats an empty group heading, flags string or description as one not given.
//
pub fn is_text_set(text: ?[]const u8) bool {
    const given = text orelse {
        return false;
    };
    return given.len > 0;
}

//
// Returns the names `command` is known by, its name then its aliases, joined with `|`, as
// commander.js names a command in a name clash message. Returns a string owned by the caller.
//
pub fn known_names(gpa: Allocator, command: *const Command) Allocator.Error![]u8 {
    var names: std.ArrayList(u8) = .empty;
    errdefer names.deinit(gpa);

    try names.appendSlice(gpa, command._name);
    for (command._aliases.items) |alias_name| {
        try names.append(gpa, '|');
        try names.appendSlice(gpa, alias_name);
    }
    assert(names.items.len >= command._name.len);
    return names.toOwnedSlice(gpa);
}

//
// Returns whether `text` is one of `allowed`.
//
pub fn is_choice(allowed: []const []const u8, text: []const u8) bool {
    for (allowed) |choice| {
        if (std.mem.eql(u8, choice, text)) {
            return true;
        }
    }
    return false;
}

//
// Returns the value an option gets when given with no value and no parser: false for a negated
// option, true for a flag or an optional value, and an empty string otherwise.
//
pub fn default_flag_value(found: *const Option) Value {
    if (found.negate) {
        return .{
            .boolean = false,
        };
    }
    if (found.is_boolean() or found.optional) {
        return .{
            .boolean = true,
        };
    }
    return .{
        .string = "",
    };
}

//
// Returns the option value an `option:<name>` or `optionEnv:<name>` event carries, for the
// listeners `add_option` adds: `.flag` for no arguments, as commander.js passes `undefined`,
// `.missing` for a null value, and the text otherwise.
//
pub fn raw_option_value(event_args: EventArgs) RawOptionValue {
    switch (event_args) {
        .option_value => |option_value| {
            if (option_value) |text| {
                return .{
                    .text = text,
                };
            }
            return .missing;
        },
        else => {
            assert(event_args == .none);
            return .flag;
        },
    }
}

//
// Returns the name of the help event `add_help_text` listens to for `position`, the
// commander.js `${position}Help`.
//
pub fn help_event_name(position: HelpTextPosition) []const u8 {
    switch (position) {
        .before_all => {
            return "beforeAllHelp";
        },
        .before => {
            return "beforeHelp";
        },
        .after => {
            return "afterHelp";
        },
        .after_all => {
            return "afterAllHelp";
        },
    }
}

//
// Writes the text of `help_text`, followed by a line break, where the help in `event_args` goes.
// A generator is called with the help context and nothing is written when it returns empty text,
// as the listener commander.js `addHelpText` adds does.
//
pub fn write_help_text(gpa: Allocator, help_text: HelpText, event_args: EventArgs) anyerror!void {
    assert(event_args == .help);
    const help_context = event_args.help;
    var text: []const u8 = undefined;
    switch (help_text) {
        .text => |fixed_text| {
            text = fixed_text;
        },
        .generator => |generator| {
            text = generator.text_fn(generator.context, help_context);
        },
    }
    if (text.len == 0) {
        return;
    }
    const line = try std.fmt.allocPrint(gpa, "{s}\n", .{text});
    defer gpa.free(line);

    try help_context.write(gpa, line);
}

//
// Copies the option values and sources of one command into empty maps, for saving and restoring
// state. Keys and lists are copied.
//
pub fn clone_option_maps(
    gpa: Allocator,
    source_values: *const OptionValueMap,
    source_sources: *const OptionSourceMap,
    target_values: *OptionValueMap,
    target_sources: *OptionSourceMap,
) Allocator.Error!void {
    assert(target_values.count() == 0);
    assert(target_sources.count() == 0);
    var value_iterator = source_values.iterator();
    while (value_iterator.next()) |entry| {
        try target_values.ensureUnusedCapacity(gpa, 1);
        const key = try gpa.dupe(u8, entry.key_ptr.*);
        errdefer gpa.free(key);

        const value = try value_module.clone_value(gpa, entry.value_ptr.*);
        target_values.putAssumeCapacity(key, value);
    }
    var source_iterator = source_sources.iterator();
    while (source_iterator.next()) |entry| {
        try target_sources.ensureUnusedCapacity(gpa, 1);
        const key = try gpa.dupe(u8, entry.key_ptr.*);
        target_sources.putAssumeCapacity(key, entry.value_ptr.*);
    }
}

//
// Frees option value and source maps with their keys and values.
//
pub fn free_option_maps(gpa: Allocator, values: *OptionValueMap, sources: *OptionSourceMap) void {
    var value_iterator = values.iterator();
    while (value_iterator.next()) |entry| {
        gpa.free(entry.key_ptr.*);
        value_module.free_value(gpa, entry.value_ptr.*);
    }
    values.deinit(gpa);
    var source_iterator = sources.iterator();
    while (source_iterator.next()) |entry| {
        gpa.free(entry.key_ptr.*);
    }
    sources.deinit(gpa);
    values.* = .empty;
    sources.* = .empty;
}

test {
    _ = @import("command.test.zig");
}
