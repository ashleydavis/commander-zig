//
// Declares one command-argument: its name, whether it is required or variadic, and the settings
// that change its value (default, parser and choices). It is the Zig form of the commander.js
// `Argument` class.
//

const std = @import("std");
const arg_parser_module = @import("arg_parser.zig");
const value_module = @import("value.zig");

const Allocator = std.mem.Allocator;
const ArgParser = arg_parser_module.ArgParser;
const Value = value_module.Value;
const assert = std.debug.assert;

//
// Settings for a command-argument, applied when it is created by `Command.argument`.
//
pub const ArgumentConfig = struct {
    //
    // The value the argument has when it is not given. Sets `default_value`.
    //
    default: ?Value = null,

    //
    // Text shown in help instead of the default value. Sets `default_value_description`.
    //
    default_description: ?[]const u8 = null,

    //
    // Converts the argument text to a value. Sets `parser`.
    //
    parser: ?ArgParser = null,

    //
    // The only values the argument accepts. Sets `arg_choices`.
    //
    choices: ?[]const []const u8 = null,
};

//
// One command-argument of a command. Create it with `create`, call its setting methods, which
// return the argument so they chain, then hand it to `Command.add_argument`, which takes
// ownership whether it accepts the argument or not. Strings it holds are borrowed.
//
pub const Argument = struct {
    //
    // The name without its brackets or dots, such as `file` for `<file...>`.
    //
    name: []const u8,

    //
    // What the argument is, shown in help.
    //
    description: []const u8,

    //
    // The argument must be given: `<name>` or a bare name.
    //
    required: bool,

    //
    // The argument takes every remaining operand: `<name...>` or `[name...]`.
    //
    variadic: bool,

    //
    // The value the argument has when it is not given.
    //
    default_value: ?Value = null,

    //
    // Text shown in help instead of the default value.
    //
    default_value_description: ?[]const u8 = null,

    //
    // The custom parser for the argument.
    //
    parser: ?ArgParser = null,

    //
    // The only values the argument accepts.
    //
    arg_choices: ?[]const []const u8 = null,

    //
    // The argument checks its value against `arg_choices` when parsed. `choices` turns this on and
    // `arg_parser` turns it off, as a later parser replaces the choices check in commander.js.
    //
    arg_choices_checked: bool = false,

    //
    // Makes an argument from its declared name, such as `<file>`, `[file]` or `<file...>`, on the
    // heap so commands keep a stable pointer to it. Returns the argument, owned by the caller
    // until handed to a command; free it with `destroy`.
    //
    pub fn create(
        gpa: Allocator,
        declared_name: []const u8,
        description: []const u8,
    ) Allocator.Error!*Argument {
        assert(declared_name.len > 0);

        var name = declared_name;
        var required = true;
        if (declared_name[0] == '<') {
            assert(declared_name.len > 2);
            name = declared_name[1 .. declared_name.len - 1];
        } else {
            if (declared_name[0] == '[') {
                assert(declared_name.len > 2);
                required = false;
                name = declared_name[1 .. declared_name.len - 1];
            }
        }

        var variadic = false;
        if (std.mem.endsWith(u8, name, "...")) {
            variadic = true;
            name = name[0 .. name.len - 3];
        }

        const argument = try gpa.create(Argument);
        argument.* = .{
            .name = name,
            .description = description,
            .required = required,
            .variadic = variadic,
        };
        return argument;
    }

    //
    // Frees an argument made by `create`. A command destroys the arguments it owns.
    //
    pub fn destroy(argument: *Argument, gpa: Allocator) void {
        assert(argument.description.len < std.math.maxInt(usize));
        gpa.destroy(argument);
    }

    //
    // Applies every setting in `config`. `Command.argument` uses it so a whole argument is
    // declared in one call.
    //
    pub fn configure(argument: *Argument, config: ArgumentConfig) void {
        if (config.default) |default_value| {
            _ = argument.default(default_value, config.default_description);
        } else {
            argument.default_value_description = config.default_description;
        }
        if (config.choices) |choices_values| {
            _ = argument.choices(choices_values);
        }
        if (config.parser) |parser| {
            _ = argument.arg_parser(parser);
        }
    }

    //
    // Sets the value the argument has when it is not given, and optionally the text help shows
    // for it. Returns the argument so settings can be chained.
    //
    pub fn default(argument: *Argument, value: Value, description: ?[]const u8) *Argument {
        argument.default_value = value;
        argument.default_value_description = description;
        return argument;
    }

    //
    // Sets the custom parser for the argument, replacing a choices check. Returns the argument.
    //
    pub fn arg_parser(argument: *Argument, parser: ArgParser) *Argument {
        argument.parser = parser;
        argument.arg_choices_checked = false;
        return argument;
    }

    //
    // Limits the argument to `values`, rejecting anything else with "Allowed choices are ...".
    // The values are borrowed. Returns the argument.
    //
    pub fn choices(argument: *Argument, values: []const []const u8) *Argument {
        assert(values.len > 0);
        argument.arg_choices = values;
        argument.parser = null;
        argument.arg_choices_checked = true;
        return argument;
    }

    //
    // Makes the argument required. Returns the argument.
    //
    pub fn arg_required(argument: *Argument) *Argument {
        argument.required = true;
        return argument;
    }

    //
    // Makes the argument optional. Returns the argument.
    //
    pub fn arg_optional(argument: *Argument) *Argument {
        argument.required = false;
        return argument;
    }
};

//
// Writes the argument as usage shows it: `<name>`, `[name]`, `<name...>` or `[name...]`.
//
pub fn write_human_readable_arg_name(
    writer: *std.Io.Writer,
    argument: *const Argument,
) std.Io.Writer.Error!void {
    var suffix: []const u8 = "";
    if (argument.variadic) {
        suffix = "...";
    }
    if (argument.required) {
        try writer.print("<{s}{s}>", .{ argument.name, suffix });
    } else {
        try writer.print("[{s}{s}]", .{ argument.name, suffix });
    }
}

test {
    _ = @import("argument.test.zig");
}
