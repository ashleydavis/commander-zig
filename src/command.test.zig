//
// Tests for command.zig: declaring commands, options and arguments, parsing command lines, and
// the errors, help and hooks a parse produces. Cases follow the commander.js test suite, so the
// port behaves and reports the same way.
//

const std = @import("std");
const builtin = @import("builtin");
const arg_parser_module = @import("arg_parser.zig");
const argument_module = @import("argument.zig");
const command_module = @import("command.zig");
const commander_error_module = @import("commander_error.zig");
const help_module = @import("help.zig");
const option_module = @import("option.zig");
const terminal_module = @import("terminal.zig");
const value_module = @import("value.zig");
const forked_process = @import("forked_process");

const Allocator = std.mem.Allocator;
const Argument = argument_module.Argument;
const Command = command_module.Command;
const CommanderError = commander_error_module.CommanderError;
const DefinitionError = command_module.DefinitionError;
const ErrorCode = commander_error_module.ErrorCode;
const Help = help_module.Help;
const Option = option_module.Option;
const Value = value_module.Value;
const testing = std.testing;

//
// Writers that collect what a command writes, so a test can compare it with what commander.js
// writes. Keep it at a fixed address while a command holds its writers.
//
const TestOutput = struct {
    out: std.Io.Writer.Allocating,
    err: std.Io.Writer.Allocating,

    fn init(gpa: Allocator) TestOutput {
        return .{
            .out = .init(gpa),
            .err = .init(gpa),
        };
    }

    fn deinit(test_output: *TestOutput) void {
        test_output.out.deinit();
        test_output.err.deinit();
    }

    fn configuration(test_output: *TestOutput) command_module.OutputConfiguration {
        return .{
            .out = &test_output.out.writer,
            .err = &test_output.err.writer,
        };
    }

    fn out_text(test_output: *TestOutput) []const u8 {
        return test_output.out.written();
    }

    fn err_text(test_output: *TestOutput) []const u8 {
        return test_output.err.written();
    }
};

//
// Records how many times an action or hook ran and in what order, for tests that check what a
// parse ran.
//
const CallLog = struct {
    entries: [32][]const u8 = undefined,
    count: usize = 0,

    fn record(log: *CallLog, entry: []const u8) void {
        log.entries[log.count] = entry;
        log.count += 1;
    }

    fn joined(log: *const CallLog, gpa: Allocator) ![]u8 {
        return std.mem.join(gpa, ",", log.entries[0..log.count]);
    }
};

fn record_action(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
) anyerror!void {
    _ = gpa;
    const log: *CallLog = @ptrCast(@alignCast(context.?));
    log.record(command.get_name());
}

fn failing_action(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
) anyerror!void {
    _ = gpa;
    _ = context;
    _ = command;
    return error.ActionFailed;
}

fn record_pre_action(
    gpa: Allocator,
    context: ?*anyopaque,
    this_command: *Command,
    action_command: *Command,
) anyerror!void {
    _ = gpa;
    const log: *CallLog = @ptrCast(@alignCast(context.?));
    _ = action_command;
    log.record(this_command.get_name());
}

fn record_hook_pair(
    gpa: Allocator,
    context: ?*anyopaque,
    this_command: *Command,
    action_command: *Command,
) anyerror!void {
    _ = gpa;
    const log: *CallLog = @ptrCast(@alignCast(context.?));
    log.record(this_command.get_name());
    log.record(action_command.get_name());
}

fn record_post_action(
    gpa: Allocator,
    context: ?*anyopaque,
    this_command: *Command,
    action_command: *Command,
) anyerror!void {
    _ = gpa;
    const log: *CallLog = @ptrCast(@alignCast(context.?));
    _ = action_command;
    if (std.mem.eql(u8, this_command.get_name(), "program")) {
        log.record("post-program");
    } else {
        log.record("post-sub");
    }
}

//
// Makes a program named `program` that writes to `test_output`, with the exit override set so a
// parse that stops returns `error.CommanderError` instead of ending the test process.
//
fn make_program(test_output: *TestOutput) Command {
    var program: Command = .{
        ._name = "program",
        .output = test_output.configuration(),
    };
    _ = program.exit_override(null);
    return program;
}

//
// Frees `command` and replaces it with `fresh`, so a test can make its next declaration mistake
// on a command with no recorded error: once a command records an error, later declarations on it
// do nothing.
//
fn replace_command(gpa: Allocator, command: *Command, fresh: Command) void {
    command.deinit(gpa);
    command.* = fresh;
}

//
// Parses `user_args` as the user's arguments.
//
fn parse_user(gpa: Allocator, program: *Command, user_args: []const [:0]const u8) anyerror!void {
    _ = try program.parse(gpa, user_args, .{
        .from = .user,
    });
}

//
// Returns the string value of `key`, failing the test when it is missing or not a string.
//
fn expect_string(command: *const Command, key: []const u8, expected: []const u8) !void {
    const value = command.get_option_value(key) orelse return error.TestExpectedValue;
    try testing.expectEqualStrings(expected, value.string);
}

//
// Fails the test unless `key` holds the boolean `expected`.
//
fn expect_boolean(command: *const Command, key: []const u8, expected: bool) !void {
    const value = command.get_option_value(key) orelse return error.TestExpectedValue;
    try testing.expectEqual(expected, value.boolean);
}

//
// Fails the test unless `key` holds a list of the strings `expected`.
//
fn expect_strings(command: *const Command, key: []const u8, expected: []const []const u8) !void {
    const value = command.get_option_value(key) orelse return error.TestExpectedValue;
    try testing.expectEqual(expected.len, value.list.len);
    for (expected, value.list) |expected_text, item| {
        try testing.expectEqualStrings(expected_text, item.string);
    }
}

//
// Fails the test unless the parse stopped with `code`, `exit_code` and `message`.
//
fn expect_exit(
    program: *const Command,
    code: @import("commander_error.zig").ErrorCode,
    exit_code: u8,
    message: []const u8,
) !void {
    const exit_error = program.exit_error orelse return error.TestExpectedExitError;
    try testing.expectEqual(code, exit_error.code);
    try testing.expectEqual(exit_code, exit_error.exit_code);
    try testing.expectEqualStrings(message, exit_error.message);
}

//
// Goal: a boolean option is true when given and missing when not.
// Method: declare `-p, --pepper` and parse with and without it.
//
test "boolean option" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-p, --pepper", "add pepper", .{});
    try parse_user(gpa, &program, &.{"-p"});
    try expect_boolean(&program, "pepper", true);

    try parse_user(gpa, &program, &.{});
    try testing.expect(program.get_option_value("pepper") == null);
}

//
// Goal: an option with a required value takes the next argument, the rest of a short flag, or
// the text after `=`.
// Method: parse `--cheese blue`, `-cblue` and `--cheese=blue`.
//
test "option with required value" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-c, --cheese <type>", "cheese type", .{});

    try parse_user(gpa, &program, &.{ "--cheese", "blue" });
    try expect_string(&program, "cheese", "blue");

    try parse_user(gpa, &program, &.{"-cblue"});
    try expect_string(&program, "cheese", "blue");

    try parse_user(gpa, &program, &.{"--cheese=stilton"});
    try expect_string(&program, "cheese", "stilton");

    try parse_user(gpa, &program, &.{ "-c", "-x" });
    try expect_string(&program, "cheese", "-x");
}

//
// Goal: a required option value that is missing is reported with the commander.js message.
// Method: parse `--cheese` with nothing after it.
//
test "option missing its value" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-c, --cheese <type>", "cheese type", .{});
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--cheese"}));
    try expect_exit(
        &program,
        .option_missing_argument,
        1,
        "error: option '-c, --cheese <type>' argument missing",
    );
    try testing.expectEqualStrings(
        "error: option '-c, --cheese <type>' argument missing\n",
        test_output.err_text(),
    );
}

//
// Goal: an option with an optional value is true without a value, takes a following value that is
// not an option, and uses its preset when given without a value.
// Method: parse `--cheese`, `--cheese brie`, `--cheese -x` and a preset option.
//
test "option with optional value and preset" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.allow_unknown_option(true);
    _ = program.allow_excess_arguments(true);
    _ = program.option(gpa, "-c, --cheese [type]", "cheese type", .{});
    _ = program.option(gpa, "-d, --donate [amount]", "donation", .{
        .preset = .{ .string = "20" },
    });
    _ = program.option(gpa, "-l, --level [number]", "level", .{
        .preset = .{ .integer = 3 },
    });

    try parse_user(gpa, &program, &.{"--cheese"});
    try expect_boolean(&program, "cheese", true);

    try parse_user(gpa, &program, &.{ "--cheese", "brie" });
    try expect_string(&program, "cheese", "brie");

    try parse_user(gpa, &program, &.{ "--cheese", "-x" });
    try expect_boolean(&program, "cheese", true);

    try parse_user(gpa, &program, &.{"--donate"});
    try expect_string(&program, "donate", "20");

    try parse_user(gpa, &program, &.{ "--donate", "30" });
    try expect_string(&program, "donate", "30");

    try parse_user(gpa, &program, &.{"--level"});
    try testing.expectEqual(@as(i64, 3), program.get_option_value("level").?.integer);

    try parse_user(gpa, &program, &.{"-cbrie"});
    try expect_string(&program, "cheese", "brie");

    _ = program.combine_flag_and_optional_value(false);
    try parse_user(gpa, &program, &.{"-cd"});
    try expect_boolean(&program, "cheese", true);
    try expect_string(&program, "donate", "20");
}

//
// Goal: an optional value takes a following negative number when no option uses a digit flag.
// Method: parse `--level -5`.
//
test "optional value takes a negative number" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "--level [number]", "level", .{});
    try parse_user(gpa, &program, &.{ "--level", "-5" });
    try expect_string(&program, "level", "-5");
}

//
// Goal: default values are stored at declaration, reported with source `default`, and replaced
// by values from the command line.
// Method: declare an option with a default and parse with and without it.
//
test "default option value" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-c, --cheese <type>", "cheese type", .{
        .default = .{ .string = "blue" },
    });
    try expect_string(&program, "cheese", "blue");
    try testing.expectEqual(
        value_module.ValueSource.default,
        program.get_option_value_source("cheese").?,
    );

    try parse_user(gpa, &program, &.{});
    try expect_string(&program, "cheese", "blue");

    try parse_user(gpa, &program, &.{ "--cheese", "stilton" });
    try expect_string(&program, "cheese", "stilton");
    try testing.expectEqual(
        value_module.ValueSource.cli,
        program.get_option_value_source("cheese").?,
    );
}

//
// Goal: a lone negated option defaults to true and is false when given; with a positive partner
// the default is left unset.
// Method: declare `--no-sauce` alone, and `--cheese` with `--no-cheese`.
//
test "negatable options" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "--no-sauce", "remove sauce", .{});
    _ = program.option(gpa, "--cheese <flavour>", "cheese flavour", .{
        .default = .{ .string = "mozzarella" },
    });
    _ = program.option(gpa, "--no-cheese", "plain with no cheese", .{});
    _ = program.option(gpa, "--ham", "add ham", .{});
    _ = program.option(gpa, "--no-ham", "no ham", .{});

    try parse_user(gpa, &program, &.{});
    try expect_boolean(&program, "sauce", true);
    try expect_string(&program, "cheese", "mozzarella");
    try testing.expect(program.get_option_value("ham") == null);

    try parse_user(gpa, &program, &.{ "--no-sauce", "--no-cheese", "--no-ham" });
    try expect_boolean(&program, "sauce", false);
    try expect_boolean(&program, "cheese", false);
    try expect_boolean(&program, "ham", false);

    try parse_user(gpa, &program, &.{ "--cheese", "blue", "--ham" });
    try expect_string(&program, "cheese", "blue");
    try expect_boolean(&program, "ham", true);
}

//
// Goal: a variadic option collects the following values, starting a new list on the first value
// even when it has a default, and adds repeats to the list.
// Method: parse `-n 1 2 3 -l a` and repeated `-n` options.
//
test "variadic option" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.allow_excess_arguments(true);
    _ = program.option(gpa, "-n, --number <numbers...>", "numbers", .{
        .default = .{ .list = &.{.{ .string = "0" }} },
    });
    _ = program.option(gpa, "-l, --letter [letters...]", "letters", .{});

    try parse_user(gpa, &program, &.{});
    try expect_strings(&program, "number", &.{"0"});

    try parse_user(gpa, &program, &.{ "-n", "1", "2", "3", "-l", "a", "b" });
    try expect_strings(&program, "number", &.{ "1", "2", "3" });
    try expect_strings(&program, "letter", &.{ "a", "b" });

    try parse_user(gpa, &program, &.{ "-n", "1", "-n", "2", "-l" });
    try expect_strings(&program, "number", &.{ "1", "2" });
    try expect_boolean(&program, "letter", true);

    try parse_user(gpa, &program, &.{ "-n", "1", "-5" });
    try expect_strings(&program, "number", &.{ "1", "-5" });

    try parse_user(gpa, &program, &.{ "-n", "1", "--", "operand" });
    try expect_strings(&program, "number", &.{"1"});
    try testing.expectEqualStrings("operand", program.args.items[0]);
}

//
// Goal: an option with a parser stores the parsed value, gets the previous value, and a counter
// works with a parser on a flag.
// Method: parse integers, a float, and `-vvv` with a counting parser.
//
test "custom option processing" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-i, --integer <number>", "an integer", .{
        .parser = arg_parser_module.integer,
    });
    _ = program.option(gpa, "-f, --float <number>", "a float", .{
        .parser = arg_parser_module.float,
    });
    _ = program.option(gpa, "-v, --verbose", "verbosity", .{
        .parser = .{
            .parse_fn = increase_verbosity,
        },
        .default = .{ .integer = 0 },
    });
    _ = program.option(gpa, "-c, --collect <value>", "repeatable value", .{
        .parser = .{
            .parse_fn = collect,
        },
    });

    try parse_user(gpa, &program, &.{ "-i", "42", "-f", "1.5", "-vvv", "-c", "a", "-c", "b" });
    try testing.expectEqual(@as(i64, 42), program.get_option_value("integer").?.integer);
    try testing.expectEqual(@as(f64, 1.5), program.get_option_value("float").?.float);
    try testing.expectEqual(@as(i64, 3), program.get_option_value("verbose").?.integer);
    try expect_strings(&program, "collect", &.{ "a", "b" });
}

fn increase_verbosity(
    gpa: Allocator,
    context: ?*const anyopaque,
    input: arg_parser_module.ArgParserInput,
) anyerror!Value {
    _ = gpa;
    _ = context;
    return .{
        .integer = input.previous.?.integer + 1,
    };
}

fn collect(
    gpa: Allocator,
    context: ?*const anyopaque,
    input: arg_parser_module.ArgParserInput,
) anyerror!Value {
    _ = context;
    return value_module.append_value(gpa, input.previous, .{
        .string = input.value.?,
    });
}

//
// The `myParseInt` of the commander.js examples and tests: `parseInt(value, 10)`, rejecting NaN
// with "Not a number.".
//
fn my_parse_int(
    gpa: Allocator,
    context: ?*const anyopaque,
    input: arg_parser_module.ArgParserInput,
) anyerror!Value {
    const parsed = try arg_parser_module.parse_integer(gpa, context, input);
    if (parsed == .float) {
        if (std.math.isNan(parsed.float)) {
            return input.diagnostic.reject(gpa, "Not a number.", .{});
        }
    }
    return parsed;
}

//
// `my_parse_int` as a parser.
//
const my_integer: arg_parser_module.ArgParser = .{
    .parse_fn = my_parse_int,
};

fn always_fail(
    gpa: Allocator,
    context: ?*const anyopaque,
    input: arg_parser_module.ArgParserInput,
) anyerror!Value {
    _ = gpa;
    _ = context;
    _ = input;
    return error.ParserBroke;
}

//
// Goal: a parser rejection is reported as commander.js reports InvalidArgumentError, for the
// command line and for the environment; another parser error is returned unchanged.
// Method: give a non-number to the integer parser, from the command line and from the environment.
//
test "invalid option value" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-i, --integer <number>", "an integer", .{
        .parser = my_integer,
        .env = "INTEGER",
    });
    _ = program.option(gpa, "-b, --broken <value>", "broken parser", .{
        .parser = .{
            .parse_fn = always_fail,
        },
    });
    _ = program.option(gpa, "-z", "broken flag parser", .{
        .parser = arg_parser_module.integer,
    });

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{ "-i", "abc" }));
    try expect_exit(
        &program,
        .invalid_argument,
        1,
        "error: option '-i, --integer <number>' argument 'abc' is invalid. Not a number.",
    );

    var environ_map: std.process.Environ.Map = .init(gpa);
    defer environ_map.deinit();

    try environ_map.put("INTEGER", "xyz");
    try testing.expectError(error.CommanderError, program.parse(gpa, &.{}, .{
        .from = .user,
        .environ_map = &environ_map,
    }));
    try expect_exit(
        &program,
        .invalid_argument,
        1,
        "error: option '-i, --integer <number>' value 'xyz' from env 'INTEGER' is invalid. " ++
            "Not a number.",
    );

    try testing.expectError(error.ParserBroke, parse_user(gpa, &program, &.{ "-b", "x" }));

    try parse_user(gpa, &program, &.{"-z"});
    try testing.expect(std.math.isNan(program.get_option_value("z").?.float));
}

//
// Goal: choices accept listed values, reject others with the commander.js message, and collect
// values for a variadic option.
// Method: declare a choices option and a variadic choices option, then parse good and bad values.
//
test "option choices" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-d, --drink <size>", "drink size", .{
        .choices = &.{ "small", "medium", "large" },
    });
    _ = program.option(gpa, "-t, --toppings <names...>", "toppings", .{
        .choices = &.{ "ham", "pineapple" },
    });

    try parse_user(gpa, &program, &.{ "-d", "small", "-t", "ham", "pineapple" });
    try expect_string(&program, "drink", "small");
    try expect_strings(&program, "toppings", &.{ "ham", "pineapple" });

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{ "-d", "huge" }));
    try expect_exit(
        &program,
        .invalid_argument,
        1,
        "error: option '-d, --drink <size>' argument 'huge' is invalid. " ++
            "Allowed choices are small, medium, large.",
    );
}

//
// Goal: environment variables set option values unless the command line does, and a flag is set
// by any value of its variable.
// Method: parse with an environment map holding values for a value option and a flag.
//
test "options from the environment" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-p, --port <number>", "port", .{
        .env = "PORT",
        .default = .{ .string = "80" },
    });
    _ = program.option(gpa, "-d, --debug", "debug", .{
        .env = "DEBUG_LEVEL",
    });
    _ = program.option(gpa, "-u, --unset <value>", "unset", .{
        .env = "UNSET_VARIABLE",
    });

    var environ_map: std.process.Environ.Map = .init(gpa);
    defer environ_map.deinit();

    try environ_map.put("PORT", "9001");
    try environ_map.put("DEBUG_LEVEL", "verbose");

    _ = try program.parse(gpa, &.{}, .{
        .from = .user,
        .environ_map = &environ_map,
    });
    try expect_string(&program, "port", "9001");
    try testing.expectEqual(
        value_module.ValueSource.env,
        program.get_option_value_source("port").?,
    );
    try expect_boolean(&program, "debug", true);

    _ = try program.parse(gpa, &.{ "--port", "8080" }, .{
        .from = .user,
        .environ_map = &environ_map,
    });
    try expect_string(&program, "port", "8080");
    try testing.expectEqual(
        value_module.ValueSource.cli,
        program.get_option_value_source("port").?,
    );

    _ = program.set_option_value_with_source(gpa, "debug", .{ .boolean = false }, .cli);
    _ = try program.parse(gpa, &.{"-d"}, .{
        .from = .user,
        .environ_map = &environ_map,
    });
    try expect_boolean(&program, "debug", true);
}

//
// Goal: a value set from configuration is replaced by the environment.
// Method: set a value with source `config`, then parse with the variable set.
//
test "environment replaces configuration" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-p, --port <number>", "port", .{
        .env = "PORT",
    });
    _ = program.set_option_value_with_source(gpa, "port", .{ .string = "1" }, .config);

    var environ_map: std.process.Environ.Map = .init(gpa);
    defer environ_map.deinit();

    try environ_map.put("PORT", "2");
    _ = try program.parse(gpa, &.{}, .{
        .from = .user,
        .environ_map = &environ_map,
    });
    try expect_string(&program, "port", "2");
}

//
// Goal: a mandatory option without a value is reported, and one with a default passes.
// Method: declare required options and parse without them.
//
test "required option" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.required_option(gpa, "-c, --cheese <type>", "pizza must have cheese", .{});
    _ = program.required_option(gpa, "-s, --size <size>", "size", .{
        .default = .{ .string = "large" },
    });

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{}));
    try expect_exit(
        &program,
        .missing_mandatory_option_value,
        1,
        "error: required option '-c, --cheese <type>' not specified",
    );

    try parse_user(gpa, &program, &.{ "-c", "blue" });
    try expect_string(&program, "size", "large");
}

//
// Goal: conflicting options are reported naming the flag or environment variable each value came
// from, and a negated partner is named when it set the value; defaults do not conflict.
// Method: declare conflicts and parse combinations.
//
test "conflicting options" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "--cash", "pay with cash", .{
        .conflicts = &.{"creditCard"},
    });
    _ = program.option(gpa, "--credit-card", "pay with credit card", .{
        .env = "CREDIT_CARD",
    });
    _ = program.option(gpa, "--colour", "use colour", .{
        .conflicts = &.{"plain"},
    });
    _ = program.option(gpa, "--no-colour", "no colour", .{});
    _ = program.option(gpa, "--plain", "plain output", .{
        .default = .{ .boolean = false },
    });
    _ = program.option(gpa, "--quiet", "quiet", .{
        .conflicts = &.{"loud"},
    });
    _ = program.option(gpa, "--loud", "loud", .{});
    _ = program.option(gpa, "--no-loud", "not loud", .{
        .preset = .{ .string = "off" },
    });

    try parse_user(gpa, &program, &.{"--cash"});

    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &program, &.{ "--cash", "--credit-card" }),
    );
    try expect_exit(
        &program,
        .conflicting_option,
        1,
        "error: option '--cash' cannot be used with option '--credit-card'",
    );

    var environ_map: std.process.Environ.Map = .init(gpa);
    defer environ_map.deinit();

    try environ_map.put("CREDIT_CARD", "1");
    try testing.expectError(error.CommanderError, program.parse(gpa, &.{"--cash"}, .{
        .from = .user,
        .environ_map = &environ_map,
    }));
    try expect_exit(
        &program,
        .conflicting_option,
        1,
        "error: option '--cash' cannot be used with environment variable 'CREDIT_CARD'",
    );

    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &program, &.{ "--no-colour", "--plain" }),
    );
    try expect_exit(
        &program,
        .conflicting_option,
        1,
        "error: option '--no-colour' cannot be used with option '--plain'",
    );

    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &program, &.{ "--quiet", "--no-loud" }),
    );
    try expect_exit(
        &program,
        .conflicting_option,
        1,
        "error: option '--quiet' cannot be used with option '--no-loud'",
    );

    try parse_user(gpa, &program, &.{"--colour"});
}

//
// Goal: an option's implied values are set when it is used, unless the user set them, and not
// when its value came from its negated partner.
// Method: declare `--quiet` implying `logLevel`, and a dual option with an implication.
//
test "implied option values" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "--quiet", "quiet", .{
        .implies = &.{.{
            .name = "logLevel",
            .value = .{ .string = "off" },
        }},
    });
    _ = program.option(gpa, "--log-level <level>", "log level", .{
        .default = .{ .string = "info" },
    });
    _ = program.option(gpa, "--colour", "colour", .{
        .implies = &.{.{
            .name = "theme",
            .value = .{ .string = "dark" },
        }},
    });
    _ = program.option(gpa, "--no-colour", "no colour", .{});

    try parse_user(gpa, &program, &.{});
    try expect_string(&program, "logLevel", "info");

    try parse_user(gpa, &program, &.{"--quiet"});
    try expect_string(&program, "logLevel", "off");
    try testing.expectEqual(
        value_module.ValueSource.implied,
        program.get_option_value_source("logLevel").?,
    );

    try parse_user(gpa, &program, &.{ "--quiet", "--log-level", "warn" });
    try expect_string(&program, "logLevel", "warn");

    try parse_user(gpa, &program, &.{"--colour"});
    try expect_string(&program, "theme", "dark");

    try parse_user(gpa, &program, &.{"--no-colour"});
    try testing.expect(program.get_option_value("theme") == null);
}

//
// Goal: the version option writes the version and stops with exit code 0, with default and
// custom flags.
// Method: parse `-V`, then a program with custom version flags.
//
test "version option" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.version(gpa, "0.0.1", .{});
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"-V"}));
    try expect_exit(&program, .version, 0, "0.0.1");
    try testing.expectEqualStrings("0.0.1\n", test_output.out_text());

    var custom = make_program(&test_output);
    defer custom.deinit(gpa);

    _ = custom.version(gpa, "1.2.3", .{
        .flags = "-v, --vers",
        .description = "output the current version",
    });
    try testing.expectError(error.CommanderError, parse_user(gpa, &custom, &.{"--vers"}));
    try expect_exit(&custom, .version, 0, "1.2.3");
    _ = custom.version(gpa, "2", .{
        .flags = "--vers",
    });
    try testing.expectError(error.OptionFlagConflict, custom.check_definition());
}

//
// Goal: command-arguments are processed in order, with defaults, choices, parsers and a variadic
// last argument, as `processed_args`.
// Method: declare a mix of arguments and parse operands for them.
//
test "command-arguments" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.argument(gpa, "<username>", "user to login", .{});
    _ = program.argument(gpa, "[password]", "password for user", .{
        .default = .{ .string = "no password given" },
    });
    _ = program.argument(gpa, "[count]", "count", .{
        .parser = my_integer,
        .default = .{ .integer = 1 },
    });
    _ = program.argument(gpa, "[colour]", "colour", .{
        .choices = &.{ "red", "green" },
    });
    _ = program.argument(gpa, "[rest...]", "the rest", .{});

    try parse_user(gpa, &program, &.{"tj"});
    try testing.expectEqualStrings("tj", program.processed_args.items[0].?.string);
    try testing.expectEqualStrings("no password given", program.processed_args.items[1].?.string);
    try testing.expectEqual(@as(i64, 1), program.processed_args.items[2].?.integer);
    try testing.expect(program.processed_args.items[3] == null);
    try testing.expectEqual(@as(usize, 0), program.processed_args.items[4].?.list.len);

    try parse_user(gpa, &program, &.{ "tj", "secret", "7", "green", "a", "b" });
    try testing.expectEqualStrings("secret", program.processed_args.items[1].?.string);
    try testing.expectEqual(@as(i64, 7), program.processed_args.items[2].?.integer);
    try testing.expectEqualStrings("green", program.processed_args.items[3].?.string);
    try testing.expectEqualStrings("b", program.processed_args.items[4].?.list[1].string);

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{}));
    try expect_exit(&program, .missing_argument, 1, "error: missing required argument 'username'");

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{ "tj", "pw", "x" }));
    try expect_exit(
        &program,
        .invalid_argument,
        1,
        "error: command-argument value 'x' is invalid for argument 'count'. Not a number.",
    );

    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &program, &.{ "tj", "pw", "1", "blue" }),
    );
    try expect_exit(
        &program,
        .invalid_argument,
        1,
        "error: command-argument value 'blue' is invalid for argument 'colour'. " ++
            "Allowed choices are red, green.",
    );
}

fn sum_integers(
    gpa: Allocator,
    context: ?*const anyopaque,
    input: arg_parser_module.ArgParserInput,
) anyerror!Value {
    _ = gpa;
    _ = context;
    const parsed = try std.fmt.parseInt(i64, input.value.?, 10);
    var total: i64 = 0;
    if (input.previous) |previous| {
        total = previous.integer;
    }
    return .{
        .integer = total + parsed,
    };
}

//
// Goal: a variadic argument with a parser reduces its operands through the parser, starting from
// the default; with choices it collects checked values; with a default it keeps it when empty.
// Method: declare variadic arguments with a summing parser, choices and a default.
//
test "variadic argument processing" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.argument(gpa, "<numbers...>", "numbers", .{
        .parser = .{
            .parse_fn = sum_integers,
        },
        .default = .{ .integer = 100 },
    });
    try parse_user(gpa, &program, &.{ "1", "2", "3" });
    try testing.expectEqual(@as(i64, 106), program.processed_args.items[0].?.integer);

    var choices_program = make_program(&test_output);
    defer choices_program.deinit(gpa);

    _ = choices_program.argument(gpa, "[sizes...]", "sizes", .{
        .choices = &.{ "small", "large" },
    });
    try parse_user(gpa, &choices_program, &.{ "small", "large" });
    try testing.expectEqualStrings(
        "large",
        choices_program.processed_args.items[0].?.list[1].string,
    );
    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &choices_program, &.{ "small", "huge" }),
    );

    var default_program = make_program(&test_output);
    defer default_program.deinit(gpa);

    _ = default_program.argument(gpa, "[files...]", "files", .{
        .default = .{ .list = &.{.{ .string = "index.html" }} },
    });
    try parse_user(gpa, &default_program, &.{});
    try testing.expectEqualStrings(
        "index.html",
        default_program.processed_args.items[0].?.list[0].string,
    );
}

//
// Goal: a parser error on a variadic argument frees the values already reduced and is returned.
// Method: give the summing parser a word after a number.
//
test "variadic argument parser error" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.argument(gpa, "<words...>", "words", .{
        .parser = .{
            .parse_fn = collect,
        },
    });
    try parse_user(gpa, &program, &.{ "a", "b" });
    try testing.expectEqualStrings("b", program.processed_args.items[0].?.list[1].string);

    var failing = make_program(&test_output);
    defer failing.deinit(gpa);

    _ = failing.argument(gpa, "<numbers...>", "numbers", .{
        .parser = .{
            .parse_fn = sum_integers,
        },
    });
    try testing.expectError(error.InvalidCharacter, parse_user(gpa, &failing, &.{ "1", "x" }));

    var collecting = make_program(&test_output);
    defer collecting.deinit(gpa);

    _ = collecting.argument(gpa, "<words...>", "words", .{
        .parser = .{
            .parse_fn = collect_then_fail,
        },
    });
    try testing.expectError(error.ParserBroke, parse_user(gpa, &collecting, &.{ "a", "stop" }));
}

fn collect_then_fail(
    gpa: Allocator,
    context: ?*const anyopaque,
    input: arg_parser_module.ArgParserInput,
) anyerror!Value {
    if (std.mem.eql(u8, input.value.?, "stop")) {
        return error.ParserBroke;
    }
    return collect(gpa, context, input);
}

//
// Goal: extra operands are reported with the commander.js message, for the program and for a
// subcommand, unless excess arguments are allowed.
// Method: give more operands than declared arguments.
//
test "excess arguments" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.argument(gpa, "<file>", "", .{});
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{ "a", "b" }));
    try expect_exit(
        &program,
        .excess_arguments,
        1,
        "error: too many arguments. Expected 1 argument but got 2: a, b.",
    );

    var log: CallLog = .{};
    const sub = program.command(gpa, "sub", .{});
    _ = sub.action(.{
        .context = &log,
        .action_fn = record_action,
    });
    var parent = make_program(&test_output);
    defer parent.deinit(gpa);

    const child = parent.command(gpa, "child", .{});
    _ = child.action(.{
        .context = &log,
        .action_fn = record_action,
    });
    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &parent, &.{ "child", "x", "y" }),
    );
    try expect_exit(
        &parent,
        .excess_arguments,
        1,
        "error: too many arguments for 'child'. Expected 0 arguments but got 2: x, y.",
    );

    _ = child.allow_excess_arguments(true);
    try parse_user(gpa, &parent, &.{ "child", "x", "y" });
    try testing.expectEqual(@as(usize, 1), log.count);
}

//
// Goal: subcommands are dispatched with their own options and arguments, by name or alias, and
// each runs its action.
// Method: declare two subcommands with actions and parse each.
//
test "subcommands and actions" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var log: CallLog = .{};
    const clone = program.command(gpa, "clone <source> [destination]", .{});
    _ = clone.description("clone a repository");
    _ = clone.action(.{
        .context = &log,
        .action_fn = record_action,
    });
    _ = clone.option(gpa, "-d, --depth <n>", "depth", .{});
    _ = clone.alias(gpa, "c");

    const status = program.command(gpa, "status", .{});
    _ = status.action(.{
        .context = &log,
        .action_fn = record_action,
    });

    try parse_user(gpa, &program, &.{ "clone", "a", "b", "-d", "1" });
    try testing.expectEqualStrings("a", clone.processed_args.items[0].?.string);
    try testing.expectEqualStrings("b", clone.processed_args.items[1].?.string);
    try expect_string(clone, "depth", "1");

    try parse_user(gpa, &program, &.{ "c", "x" });
    try parse_user(gpa, &program, &.{"status"});
    const joined = try log.joined(gpa);
    defer gpa.free(joined);

    try testing.expectEqualStrings("clone,clone,status", joined);
    try testing.expectEqualStrings("c", clone.get_alias().?);
}

//
// Goal: an action's error is returned from parse unchanged.
// Method: run an action that fails.
//
test "action error is returned" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.action(.{
        .action_fn = failing_action,
    });
    try testing.expectError(error.ActionFailed, parse_user(gpa, &program, &.{}));
}

//
// Goal: a program with subcommands and no action shows help as an error when no subcommand is
// given, and reports an unknown subcommand with a suggestion.
// Method: parse no arguments, then a misspelt subcommand.
//
test "missing and unknown subcommand" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.command(gpa, "serve", .{});
    const build = program.command(gpa, "build", .{});
    _ = build.alias(gpa, "compile");

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{}));
    try expect_exit(&program, .help, 1, "(outputHelp)");
    try testing.expect(std.mem.startsWith(
        u8,
        test_output.err_text(),
        "Usage: program [options] [command]",
    ));

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"serv"}));
    try expect_exit(
        &program,
        .unknown_command,
        1,
        "error: unknown command 'serv'\n(Did you mean serve?)",
    );

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"compil"}));
    try expect_exit(
        &program,
        .unknown_command,
        1,
        "error: unknown command 'compil'\n(Did you mean compile?)",
    );

    _ = program.show_suggestion_after_error(false);
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"serv"}));
    try expect_exit(&program, .unknown_command, 1, "error: unknown command 'serv'");

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--unknown"}));
    try expect_exit(&program, .unknown_option, 1, "error: unknown option '--unknown'");
}

//
// Goal: unknown options are reported with a suggestion from this command and its parents, are
// kept as operands when allowed, and a negative number is an operand when there are no
// subcommands.
// Method: parse misspelt options in a program and a subcommand.
//
test "unknown options" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "--colour", "colour", .{});
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--color"}));
    try expect_exit(
        &program,
        .unknown_option,
        1,
        "error: unknown option '--color'\n(Did you mean --colour?)",
    );

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"-x"}));
    try expect_exit(&program, .unknown_option, 1, "error: unknown option '-x'");

    const sub = program.command(gpa, "sub", .{});
    _ = sub.option(gpa, "--size <size>", "size", .{});
    _ = sub.action(.{
        .action_fn = noop_action,
    });
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{ "sub", "--colr" }));
    try expect_exit(
        &program,
        .unknown_option,
        1,
        "error: unknown option '--colr'\n(Did you mean --colour?)",
    );

    _ = program.enable_positional_options(true);
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{ "sub", "--colr" }));
    try expect_exit(&program, .unknown_option, 1, "error: unknown option '--colr'");

    var allowing = make_program(&test_output);
    defer allowing.deinit(gpa);

    _ = allowing.allow_unknown_option(true);
    _ = allowing.argument(gpa, "[words...]", "", .{});
    try parse_user(gpa, &allowing, &.{ "--what", "now" });
    try testing.expectEqualStrings("--what", allowing.args.items[0]);

    var numbers = make_program(&test_output);
    defer numbers.deinit(gpa);

    _ = numbers.argument(gpa, "<number>", "", .{});
    try parse_user(gpa, &numbers, &.{"-12.5e3"});
    try testing.expectEqualStrings("-12.5e3", numbers.processed_args.items[0].?.string);
}

fn noop_action(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
) anyerror!void {
    _ = gpa;
    _ = context;
    _ = command;
}

//
// Goal: `--` ends option parsing, putting the rest in the operands, or after an unknown option in
// the unknown list.
// Method: parse `-- --not-an-option` and `--unknown -- x` with unknown options allowed.
//
test "double dash" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-d", "debug", .{});
    var parsed = try program.parse_options(gpa, &.{ "-d", "--", "--not-an-option" });
    defer parsed.deinit(gpa);

    try testing.expectEqualStrings("--not-an-option", parsed.operands.items[0]);

    var unknown_parsed = try program.parse_options(gpa, &.{ "--unknown", "--", "x" });
    defer unknown_parsed.deinit(gpa);

    try testing.expectEqual(@as(usize, 3), unknown_parsed.unknown.items.len);
    try testing.expectEqualStrings("--", unknown_parsed.unknown.items[1]);
}

//
// Goal: a group of short flags is split, the last one taking a value, and an unknown flag in the
// group ends up in the unknown list with the rest of the group.
// Method: parse `-abc value` and `-ax`.
//
test "combined short flags" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.allow_unknown_option(true);
    _ = program.allow_excess_arguments(true);
    _ = program.option(gpa, "-a", "a", .{});
    _ = program.option(gpa, "-b", "b", .{});
    _ = program.option(gpa, "-c <value>", "c", .{});

    try parse_user(gpa, &program, &.{ "-abc", "value" });
    try expect_boolean(&program, "a", true);
    try expect_boolean(&program, "b", true);
    try expect_string(&program, "c", "value");

    try parse_user(gpa, &program, &.{"-abcvalue"});
    try expect_string(&program, "c", "value");

    try parse_user(gpa, &program, &.{"-ax"});
    try testing.expectEqualStrings("-x", program.args.items[0]);
}

//
// Goal: with a short flag that is a digit, a negative number is an option and not a value.
// Method: declare `-1` and parse `--level -1`.
//
test "digit short flag makes negative numbers options" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-1, --one", "one", .{});
    _ = program.option(gpa, "--level [number]", "level", .{});
    try parse_user(gpa, &program, &.{ "--level", "-1" });
    try expect_boolean(&program, "level", true);
    try expect_boolean(&program, "one", true);
}

//
// Goal: help is shown for the help option, the help command and `help <subcommand>`, with the
// commander.js layout.
// Method: parse `--help`, `help`, `help sub` and `help unknown` and compare the output.
//
test "help option and help command" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program: Command = .{
        ._name = "test",
        .output = test_output.configuration(),
    };
    defer program.deinit(gpa);

    _ = program.exit_override(null);
    _ = program.command(gpa, "my-command <file>", .{});
    const expected =
        \\Usage: test [options] [command]
        \\
        \\Options:
        \\  -h, --help         display help for command
        \\
        \\Commands:
        \\  my-command <file>
        \\  help [command]     display help for command
        \\
    ;
    const information = try program.help_information(gpa, .{});
    defer gpa.free(information);

    try testing.expectEqualStrings(expected, information);

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--help"}));
    try expect_exit(&program, .help_displayed, 0, "(outputHelp)");
    try testing.expectEqualStrings(expected, test_output.out_text());

    test_output.out.clearRetainingCapacity();
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"help"}));
    try expect_exit(&program, .help, 0, "(outputHelp)");
    try testing.expectEqualStrings(expected, test_output.out_text());

    test_output.out.clearRetainingCapacity();
    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &program, &.{ "help", "my-command" }),
    );
    try expect_exit(&program, .help, 0, "(outputHelp)");
    try testing.expectEqualStrings(
        \\Usage: test my-command [options] <file>
        \\
        \\Options:
        \\  -h, --help  display help for command
        \\
    , test_output.out_text());

    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &program, &.{ "help", "unknown" }),
    );
    try expect_exit(&program, .help, 1, "(outputHelp)");

    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &program, &.{ "my-command", "--help" }),
    );
    try expect_exit(&program, .help_displayed, 0, "(outputHelp)");
}

//
// Goal: the help command can be renamed, turned off and turned on, and `help unknown` falls back
// to a help option that has only a short flag.
// Method: customise the help command and help option.
//
test "help command settings" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    program.commands_group_heading = "Things:";
    _ = program.command(gpa, "sub", .{});
    _ = program.help_command(gpa, .{
        .name_and_args = "assist [command]",
        .description = "show assistance",
    });
    const assist = (try program.__get_help_command(gpa)).?;
    try testing.expectEqualStrings("assist", assist.get_name());
    try testing.expectEqualStrings("Things:", assist.help_group_heading.?);
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"assist"}));
    try expect_exit(&program, .help, 0, "(outputHelp)");

    _ = program.help_command(gpa, .{
        .name_and_args = "info",
        .help_group = "Info:",
    });
    const info = (try program.__get_help_command(gpa)).?;
    try testing.expectEqualStrings("Info:", info.help_group_heading.?);

    _ = program.enable_help_command(gpa, false);
    try testing.expect(try program.__get_help_command(gpa) == null);

    _ = program.help_option(gpa, .{
        .flags = "-?",
        .description = "help",
    });
    _ = program.enable_help_command(gpa, true);
    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &program, &.{ "info", "missing" }),
    );
    try expect_exit(&program, .help, 1, "(outputHelp)");

    _ = program.enable_help_option(gpa, false);
    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &program, &.{ "info", "missing" }),
    );
    try expect_exit(&program, .help, 1, "(outputHelp)");
    try testing.expect(try program.__get_help_option(gpa) == null);
}

//
// Goal: with a default subcommand, operands and options go to it, and help for the program comes
// from the program.
// Method: mark a subcommand as default and parse without naming it.
//
test "default subcommand" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var log: CallLog = .{};
    const build = program.command(gpa, "build [target]", .{
        .is_default = true,
    });
    _ = build.action(.{
        .context = &log,
        .action_fn = record_action,
    });
    _ = program.command(gpa, "serve", .{
        .hidden = true,
    });

    try parse_user(gpa, &program, &.{"release"});
    try testing.expectEqualStrings("release", build.processed_args.items[0].?.string);
    try testing.expectEqual(@as(usize, 1), log.count);

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--help"}));
    try testing.expect(std.mem.indexOf(u8, test_output.out_text(), "serve") == null);
    try testing.expect(std.mem.indexOf(u8, test_output.out_text(), "build [target]") != null);
}

//
// Goal: a subcommand named `*` takes operands no other subcommand matches.
// Method: declare `*` with an argument and parse an unknown word.
//
test "asterisk subcommand" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var log: CallLog = .{};
    _ = program.command(gpa, "known", .{});
    const fallback = program.command(gpa, "* [word]", .{});
    _ = fallback.action(.{
        .context = &log,
        .action_fn = record_action,
    });
    try parse_user(gpa, &program, &.{"other"});
    try testing.expectEqualStrings("other", fallback.processed_args.items[0].?.string);
}

//
// Goal: a program without an action or subcommands processes its operands; one with an action
// and subcommands runs its action when no subcommand is named.
// Method: parse operands for both kinds of program.
//
test "programs without subcommands" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.argument(gpa, "[file]", "", .{});
    try parse_user(gpa, &program, &.{"a.txt"});
    try testing.expectEqualStrings("a.txt", program.processed_args.items[0].?.string);
    try parse_user(gpa, &program, &.{});
    try testing.expect(program.processed_args.items[0] == null);

    var with_action = make_program(&test_output);
    defer with_action.deinit(gpa);

    var log: CallLog = .{};
    _ = with_action.action(.{
        .context = &log,
        .action_fn = record_action,
    });
    _ = with_action.command(gpa, "sub", .{});
    try parse_user(gpa, &with_action, &.{});
    try testing.expectEqual(@as(usize, 1), log.count);
    try testing.expect(try with_action.__get_help_command(gpa) == null);
}

//
// Goal: hooks run in the commander.js order: pre-action from the program inward, post-action
// outward, and pre-subcommand before dispatch.
// Method: add hooks to a program and a subcommand and record their calls.
//
test "life cycle hooks" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var log: CallLog = .{};
    const sub = program.command(gpa, "sub", .{});
    _ = sub.action(.{
        .context = &log,
        .action_fn = record_action,
    });
    _ = program.hook(gpa, .pre_action, .{
        .context = &log,
        .hook_fn = record_pre_action,
    });
    _ = sub.hook(gpa, .pre_action, .{
        .context = &log,
        .hook_fn = record_pre_action,
    });
    _ = program.hook(gpa, .post_action, .{
        .context = &log,
        .hook_fn = record_post_action,
    });
    _ = sub.hook(gpa, .post_action, .{
        .context = &log,
        .hook_fn = record_post_action,
    });
    _ = program.hook(gpa, .pre_subcommand, .{
        .context = &log,
        .hook_fn = record_hook_pair,
    });

    try parse_user(gpa, &program, &.{"sub"});
    const joined = try log.joined(gpa);
    defer gpa.free(joined);

    try testing.expectEqualStrings("program,sub,program,sub,sub,post-sub,post-program", joined);
}

//
// Goal: with positional options, program options before a subcommand belong to the program and
// the same flag after it belongs to the subcommand; pass-through keeps options after an operand
// as operands.
// Method: declare `-d` on both and parse with it before and after the subcommand.
//
test "positional and pass-through options" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.enable_positional_options(true);
    _ = program.option(gpa, "-d, --debug", "debug", .{});
    const sub = program.command(gpa, "sub", .{});
    _ = sub.option(gpa, "-d, --debug", "debug", .{});
    _ = sub.action(.{
        .action_fn = noop_action,
    });

    try parse_user(gpa, &program, &.{ "sub", "-d" });
    try testing.expect(program.get_option_value("debug") == null);
    try expect_boolean(sub, "debug", true);

    try parse_user(gpa, &program, &.{ "-d", "sub" });
    try expect_boolean(&program, "debug", true);
    try testing.expect(sub.get_option_value("debug") == null);

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{ "help", "sub" }));
    try expect_exit(&program, .help, 0, "(outputHelp)");

    const run = program.command(gpa, "run <program> [args...]", .{});
    _ = run.pass_through_options(gpa, true);
    _ = run.action(.{
        .action_fn = noop_action,
    });
    _ = run.option(gpa, "-v", "verbose", .{});
    try parse_user(gpa, &program, &.{ "run", "-v", "node", "--inspect", "-v" });
    try expect_boolean(run, "v", true);
    try testing.expectEqualStrings("--inspect", run.processed_args.items[1].?.list[0].string);

    //
    // As in commander.js, the check runs when pass-through is turned on, not when parsing.
    //
    _ = program.enable_positional_options(false);
    try parse_user(gpa, &program, &.{ "run", "node", "-v" });
    try expect_boolean(run, "v", true);
    _ = run.pass_through_options(gpa, true);
    try testing.expectError(error.PassThroughWithoutPositionalOptions, run.check_definition());
    try testing.expectEqualStrings(
        "passThroughOptions cannot be used for 'run' without turning on " ++
            "enablePositionalOptions for parent command(s)",
        run.definition_error.?,
    );
    try testing.expect(run._pass_through_options);
    _ = run.pass_through_options(gpa, false);
    try testing.expect(run._pass_through_options);

    var defaulting = make_program(&test_output);
    defer defaulting.deinit(gpa);

    _ = defaulting.enable_positional_options(true);
    const main_command = defaulting.command(gpa, "main", .{
        .is_default = true,
    });
    _ = main_command.option(gpa, "-x", "x", .{});
    _ = main_command.action(.{
        .action_fn = noop_action,
    });
    try parse_user(gpa, &defaulting, &.{"-x"});
    try expect_boolean(main_command, "x", true);
}

//
// Goal: a pass-through program without subcommands keeps every argument from the first operand.
// Method: parse an operand followed by options.
//
test "pass-through program" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.pass_through_options(gpa, true);
    _ = program.option(gpa, "-v", "verbose", .{});
    var parsed = try program.parse_options(gpa, &.{ "-v", "tool", "-v", "--x" });
    defer parsed.deinit(gpa);

    try testing.expectEqual(@as(usize, 3), parsed.operands.items.len);
    try testing.expectEqualStrings("--x", parsed.operands.items[2]);

    var unknown_first = try program.parse_options(gpa, &.{ "--x", "-v" });
    defer unknown_first.deinit(gpa);

    try testing.expectEqual(@as(usize, 2), unknown_first.unknown.items.len);
}

fn dynamic_help_text(
    context: ?*anyopaque,
    help_context: command_module.HelpTextContext,
) []const u8 {
    _ = context;
    if (help_context.is_error) {
        return "error help";
    }
    return "";
}

//
// Goal: extra help text is written at each position, for the command and its subcommands as
// commander.js does with beforeAll and afterAll, and a generator returning empty text writes
// nothing.
// Method: add text at every position and show help for a subcommand.
//
test "extra help text" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.enable_help_option(gpa, false);
    const sub = program.command(gpa, "sub", .{});
    _ = program.add_help_text(gpa, .before_all, .{ .text = "before all" });
    _ = program.add_help_text(gpa, .after_all, .{ .text = "after all" });
    _ = sub.add_help_text(gpa, .before, .{ .text = "before" });
    _ = sub.add_help_text(gpa, .after, .{ .text = "after" });
    _ = sub.add_help_text(gpa, .after, .{
        .generator = .{
            .text_fn = dynamic_help_text,
        },
    });

    try sub.output_help(gpa, .{});
    try testing.expectEqualStrings(
        "before all\nbefore\nUsage: program sub \nafter\nafter all\n",
        test_output.out_text(),
    );

    try sub.output_help(gpa, .{
        .is_error = true,
    });
    try testing.expect(std.mem.indexOf(u8, test_output.err_text(), "error help\n") != null);
}

fn colour_error(
    context: ?*anyopaque,
    message: []const u8,
    writer: *std.Io.Writer,
) std.Io.Writer.Error!void {
    _ = context;
    try writer.print("\x1b[31m{s}\x1b[39m", .{message});
}

//
// Goal: after an error the command writes nothing more, a message, or its help, as
// `show_help_after_error` says; an error writer can colour the message; colour codes are removed
// when the output has no colour.
// Method: report errors with each setting and both colour settings.
//
test "show help after error and error output" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.show_help_after_error(.{ .message = "(add --help for additional information)" });
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--bad"}));
    try testing.expectEqualStrings(
        "error: unknown option '--bad'\n(add --help for additional information)\n",
        test_output.err_text(),
    );

    test_output.err.clearRetainingCapacity();
    _ = program.show_help_after_error(.help);
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--bad"}));
    try testing.expectEqualStrings(
        \\error: unknown option '--bad'
        \\
        \\Usage: program [options]
        \\
        \\Options:
        \\  -h, --help  display help for command
        \\
    , test_output.err_text());

    test_output.err.clearRetainingCapacity();
    _ = program.show_help_after_error(.disabled);
    program.output.output_error = .{
        .write_fn = colour_error,
    };
    const custom = program.report_error(gpa, "custom failure", .{
        .exit_code = 3,
        .code = .@"error",
    });
    try testing.expectEqual(error.CommanderError, custom);
    try expect_exit(&program, .@"error", 3, "custom failure");
    try testing.expectEqualStrings("\x1b[31mcustom failure\n\x1b[39m", test_output.err_text());
    test_output.err.clearRetainingCapacity();
    program.output.output_error = .{
        .write_fn = command_module.default_output_error,
    };
    program.output.get_err_has_colors = .{
        .get_fn = colors_off,
    };
    _ = program.show_help_after_error(.{ .message = "\x1b[1m(add --help)\x1b[22m" });
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--bad"}));
    try testing.expectEqualStrings(
        "error: unknown option '--bad'\n\x1b[1m(add --help)\x1b[22m\n",
        test_output.err_text(),
    );

    test_output.err.clearRetainingCapacity();
    try program.__write_err("\x1b[1mbold\x1b[22m");
    try testing.expectEqualStrings("\x1b[1mbold\x1b[22m", test_output.err_text());
}

//
// Returns true, for an output that shows colour.
//
fn colors_on(context: ?*anyopaque, output: *const command_module.OutputConfiguration) !bool {
    _ = context;
    _ = output;
    return true;
}

//
// Returns false, for an output without colour.
//
fn colors_off(context: ?*anyopaque, output: *const command_module.OutputConfiguration) !bool {
    _ = context;
    _ = output;
    return false;
}

//
// Returns the width the `usize` in `context` holds.
//
fn width_from_context(
    context: ?*anyopaque,
    output: *const command_module.OutputConfiguration,
) anyerror!?usize {
    _ = output;
    const width: *const usize = @ptrCast(@alignCast(context.?));
    return width.*;
}

//
// Styles titles in bold, as a `style_title` replacement.
//
fn bold_title(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    _ = help;
    return std.fmt.allocPrint(gpa, "\x1b[1m{s}\x1b[22m", .{text});
}

//
// Goal: help text keeps colour codes only when the output has colour, uses the output width or
// the configured width, and help for errors uses the error output's settings.
// Method: build help with a bold `style_title` and different colour and width functions, as
// command.configureOutput.test.js does.
//
test "help information colour and width" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.description(
        "a description long enough that it has to be wrapped when the help is narrow",
    );
    program.help_configuration.style_title = bold_title;

    const plain = try program.help_information(gpa, .{});
    defer gpa.free(plain);

    try testing.expect(std.mem.indexOf(u8, plain, "\x1b[1m") == null);

    program.output.get_out_has_colors = .{
        .get_fn = colors_on,
    };
    const coloured = try program.help_information(gpa, .{});
    defer gpa.free(coloured);

    try testing.expect(std.mem.indexOf(u8, coloured, "\x1b[1mUsage:\x1b[22m") != null);

    const error_plain = try program.help_information(gpa, .{
        .is_error = true,
    });
    defer gpa.free(error_plain);

    try testing.expect(std.mem.indexOf(u8, error_plain, "\x1b[1m") == null);

    var narrow_width: usize = 40;
    program.output.get_err_help_width = .{
        .context = &narrow_width,
        .get_fn = width_from_context,
    };
    const narrow = try program.help_information(gpa, .{
        .is_error = true,
    });
    defer gpa.free(narrow);

    try testing.expect(std.mem.indexOf(
        u8,
        narrow,
        "a description long enough that it has to\nbe",
    ) != null);

    program.help_configuration.help_width = 200;
    const wide = try program.help_information(gpa, .{
        .is_error = true,
    });
    defer gpa.free(wide);

    try testing.expect(std.mem.indexOf(
        u8,
        wide,
        "has to be wrapped when the help is narrow",
    ) != null);
}

//
// Goal: `output_help` writes help through the output's colour setting: colour codes are removed
// with `strip_color` when the output has none and kept when it has colour.
// Method: write help with a bold `style_title`, with each colour setting.
//
test "output help colour" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    program.help_configuration.style_title = bold_title;
    try program.output_help(gpa, .{});
    try testing.expect(std.mem.startsWith(u8, test_output.out_text(), "Usage: program"));

    test_output.out.clearRetainingCapacity();
    program.output.get_out_has_colors = .{
        .get_fn = colors_on,
    };
    try program.output_help(gpa, .{});
    try testing.expect(std.mem.startsWith(u8, test_output.out_text(), "\x1b[1mUsage:\x1b[22m"));
}

//
// Goal: with no I/O and no environment the default output functions find no width and no colour,
// as commander.js does for an output that is not a terminal.
// Method: call each default with an empty output configuration.
//
test "default output functions without io" {
    const output: command_module.OutputConfiguration = .{};
    try testing.expect(try command_module.default_get_out_help_width(null, &output) == null);
    try testing.expect(try command_module.default_get_err_help_width(null, &output) == null);
    try testing.expect(!try command_module.default_get_out_has_colors(null, &output));
    try testing.expect(!try command_module.default_get_err_has_colors(null, &output));
}

//
// Goal: with I/O the default width and colour functions report what the real standard output and
// error output are, as commander.js reads `process.stdout` and `process.stderr`.
// Method: compare each default with `terminal` on the same files.
//
test "default output functions with io" {
    const output: command_module.OutputConfiguration = .{
        .io = testing.io,
    };
    const stdout = std.Io.File.stdout();
    const stderr = std.Io.File.stderr();
    try testing.expectEqual(
        try terminal_module.terminal_columns(testing.io, stdout),
        try command_module.default_get_out_help_width(null, &output),
    );
    try testing.expectEqual(
        try terminal_module.terminal_columns(testing.io, stderr),
        try command_module.default_get_err_help_width(null, &output),
    );
    try testing.expectEqual(
        try terminal_module.file_has_colors(testing.io, stdout, null),
        try command_module.default_get_out_has_colors(null, &output),
    );
    try testing.expectEqual(
        try terminal_module.file_has_colors(testing.io, stderr, null),
        try command_module.default_get_err_has_colors(null, &output),
    );
}

//
// Goal: the colour environment variables decide colour before the terminal is looked at, as
// commander.js `useColor` does: `NO_COLOR` turns it off and `FORCE_COLOR` turns it on.
// Method: the environment cases of command.configureOutput.test.js, through `environ_map`.
//
test "default colour functions read the environment" {
    const gpa = testing.allocator;
    const Case = struct {
        name: []const u8,
        value: []const u8,
        has_colors: bool,
    };
    const cases = [_]Case{
        .{ .name = "NO_COLOR", .value = "1", .has_colors = false },
        .{ .name = "FORCE_COLOR", .value = "1", .has_colors = true },
        .{ .name = "FORCE_COLOR", .value = "0", .has_colors = false },
        .{ .name = "CLICOLOR_FORCE", .value = "1", .has_colors = true },
    };
    for (cases) |case| {
        var environ_map: std.process.Environ.Map = .init(gpa);
        defer environ_map.deinit();

        try environ_map.put(case.name, case.value);
        const output: command_module.OutputConfiguration = .{
            .environ_map = &environ_map,
        };
        try testing.expectEqual(
            case.has_colors,
            try command_module.default_get_out_has_colors(null, &output),
        );
        try testing.expectEqual(
            case.has_colors,
            try command_module.default_get_err_has_colors(null, &output),
        );
    }

    var empty_map: std.process.Environ.Map = .init(gpa);
    defer empty_map.deinit();

    const unset: command_module.OutputConfiguration = .{
        .environ_map = &empty_map,
    };
    try testing.expect(!try command_module.default_get_out_has_colors(null, &unset));
}

//
// Goal: `default_strip_color` removes escape sequences and `default_output_error` writes the
// message unchanged, as the commander.js defaults do.
// Method: call each on coloured text.
//
test "default strip colour and output error" {
    const gpa = testing.allocator;
    const stripped = try command_module.default_strip_color(gpa, null, "\x1b[1mbold\x1b[22m x");
    defer gpa.free(stripped);

    try testing.expectEqualStrings("bold x", stripped);

    var writer: std.Io.Writer.Allocating = .init(gpa);
    defer writer.deinit();

    try command_module.default_output_error(null, "\x1b[31mred\x1b[39m\n", &writer.writer);
    try testing.expectEqualStrings("\x1b[31mred\x1b[39m\n", writer.written());
}

//
// Goal: a subcommand copies the output configuration when it is made, and changing the copy
// leaves the program's alone.
// Method: the inherited-settings case of command.configureOutput.test.js.
//
test "output configuration copied to subcommands" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var width: usize = 50;
    program.output.get_out_help_width = .{
        .context = &width,
        .get_fn = width_from_context,
    };
    const sub = program.command(gpa, "sub", .{});
    try testing.expectEqual(&width, @as(*usize, @ptrCast(@alignCast(
        sub.output.get_out_help_width.context.?,
    ))));
    sub.output.get_out_has_colors = .{
        .get_fn = colors_on,
    };
    try testing.expect(!try program.output.get_out_has_colors.get_fn(null, &program.output));
}

//
// Returns help that names the command, as a `format_help` replacement.
//
fn format_help_named(gpa: Allocator, help: *const Help, command: *Command) anyerror![]u8 {
    var suffix: []const u8 = "";
    if (help.context) |context| {
        const text: *const []const u8 = @ptrCast(@alignCast(context));
        suffix = text.*;
    }
    return std.fmt.allocPrint(gpa, "custom help for {s}{s}\n", .{ command.get_name(), suffix });
}

//
// Goal: a replaced `format_help` writes the help of the program and of subcommands made after it
// is set, and reads the `context` it was given, as `configureHelp` does in
// command.configureHelp.test.js.
// Method: replace `format_help`, then write the help of the program and of a subcommand.
//
test "configure help" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var suffix: []const u8 = " with context";
    program.help_configuration.format_help = format_help_named;
    const sub = program.command(gpa, "sub", .{});
    try program.output_help(gpa, .{});
    try sub.output_help(gpa, .{});
    try testing.expectEqualStrings(
        "custom help for program\ncustom help for sub\n",
        test_output.out_text(),
    );

    test_output.out.clearRetainingCapacity();
    program.help_configuration.context = @ptrCast(&suffix);
    try program.output_help(gpa, .{});
    try testing.expectEqualStrings(
        "custom help for program with context\n",
        test_output.out_text(),
    );
}

//
// Returns a `Help` whose `format_help` names the command, as a `create_help` replacement.
//
fn create_named_help(context: ?*anyopaque, command: *const Command) Help {
    _ = context;
    var helper = command_module.default_create_help(null, command);
    helper.format_help = format_help_named;
    return helper;
}

//
// Goal: a replaced `create_help` makes the `Help` used for help output.
// Method: the cases of command.createHelp.test.js.
//
test "create help override" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    program.help_factory = .{
        .create_fn = create_named_help,
    };
    try program.output_help(gpa, .{});
    try testing.expectEqualStrings("custom help for program\n", test_output.out_text());
}

//
// Makes a command with `Command.create`, counts the call in the `usize` in `context`, and gives
// the new command this factory too, as a commander.js subclass's `createCommand` makes commands
// of the subclass.
//
fn create_counted_command(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    name: []const u8,
) command_module.DefinitionError!*Command {
    _ = command;
    const count: *usize = @ptrCast(@alignCast(context.?));
    count.* += 1;
    const created = try Command.create(gpa, name);
    created.command_factory = .{
        .context = context,
        .create_fn = create_counted_command,
    };
    _ = created.description("made by factory");
    return created;
}

//
// Goal: a replaced `create_command` makes the subcommands `command` adds, their subcommands, and
// the help command.
// Method: the cases of command.createCommand.test.js.
//
test "create command override" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var count: usize = 0;
    program.command_factory = .{
        .context = &count,
        .create_fn = create_counted_command,
    };
    const sub = program.command(gpa, "sub", .{});
    try testing.expectEqualStrings("made by factory", sub.get_description());
    const leaf = sub.command(gpa, "leaf", .{});
    try testing.expectEqualStrings("made by factory", leaf.get_description());
    try testing.expectEqual(@as(usize, 2), count);

    const help_command = (try program.__get_help_command(gpa)).?;
    try testing.expectEqualStrings("help", help_command.get_name());
    try testing.expectEqual(@as(usize, 3), count);

    const created = try program.create_command(gpa, "loose");
    defer created.destroy(gpa);

    try testing.expectEqual(@as(usize, 4), count);
}

//
// Makes an option with `Option.create` and counts the call in the `usize` in `context`.
//
fn create_counted_option(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    flags: []const u8,
    description: []const u8,
) command_module.DefinitionError!*Option {
    _ = command;
    const count: *usize = @ptrCast(@alignCast(context.?));
    count.* += 1;
    return Option.create(gpa, flags, description);
}

//
// Goal: a replaced `create_option` makes the options `option` adds, the version option and the
// help option, including the help option `visible_options` lists.
// Method: the cases of command.createOption.test.js.
//
test "create option override" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var count: usize = 0;
    program.option_factory = .{
        .context = &count,
        .create_fn = create_counted_option,
    };
    _ = program.option(gpa, "--cheese", "", .{});
    try testing.expectEqual(@as(usize, 1), count);
    _ = program.version(gpa, "1.0.0", .{});
    try testing.expectEqual(@as(usize, 2), count);

    const helper = program.create_help();
    var visible = try helper.visible_options(gpa, &helper, &program);
    defer visible.deinit(gpa);

    try testing.expectEqual(@as(usize, 3), visible.items.items.len);
    try testing.expectEqual(@as(usize, 3), count);
}

//
// Makes an argument with `Argument.create` and counts the call in the `usize` in `context`.
//
fn create_counted_argument(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    name: []const u8,
    description: []const u8,
) command_module.DefinitionError!*Argument {
    _ = command;
    const count: *usize = @ptrCast(@alignCast(context.?));
    count.* += 1;
    return Argument.create(gpa, name, description);
}

//
// Goal: a replaced `create_argument` makes the arguments `argument` and `arguments` add, and the
// arguments of a subcommand's name.
// Method: the cases of command.createArgument.test.js.
//
test "create argument override" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var count: usize = 0;
    program.argument_factory = .{
        .context = &count,
        .create_fn = create_counted_argument,
    };
    _ = program.argument(gpa, "<file>", "", .{});
    try testing.expectEqual(@as(usize, 1), count);
    _ = program.arguments(gpa, "<a> [b]");
    try testing.expectEqual(@as(usize, 3), count);
    try testing.expectEqual(@as(usize, 3), program.registered_arguments.items.len);
}

//
// Goal: option values and their sources can be set and read, including from parent commands with
// `opts_with_globals` and `get_option_value_source_with_globals`.
// Method: set values on a program and a subcommand and read them back.
//
test "option values with globals" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    const sub = program.command(gpa, "sub", .{});
    _ = program.set_option_value(gpa, "shared", .{ .string = "program" });
    _ = program.set_option_value_with_source(gpa, "global", .{ .integer = 1 }, .config);
    _ = sub.set_option_value_with_source(gpa, "shared", .{ .string = "sub" }, .cli);
    _ = sub.set_option_value(gpa, "local", .{ .list = &.{.{ .boolean = true }} });
    _ = sub.set_option_value(gpa, "local", .{ .boolean = false });

    var combined = try sub.opts_with_globals(gpa);
    defer combined.deinit(gpa);

    try testing.expectEqualStrings("program", combined.get("shared").?.string);
    try testing.expectEqual(@as(i64, 1), combined.get("global").?.integer);
    try testing.expectEqual(false, combined.get("local").?.boolean);
    try testing.expectEqual(@as(usize, 2), sub.opts().count());

    try testing.expect(sub.get_option_value_source_with_globals("shared") == null);
    try testing.expectEqual(
        value_module.ValueSource.config,
        sub.get_option_value_source_with_globals("global").?,
    );
    try testing.expect(sub.get_option_value_source("local") == null);
    try testing.expect(sub.get_option_value_source("missing") == null);
}

//
// Goal: declaration mistakes are recorded with the matching error, which `check_definition`
// returns.
// Method: make each mistake commander.js throws for, each on a program of its own, because a
// recorded error makes later declarations on the same command do nothing.
//
test "declaration errors" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var short_clash = make_program(&test_output);
    defer short_clash.deinit(gpa);

    _ = short_clash.option(gpa, "-p, --port <n>", "port", .{})
        .option(gpa, "-p, --print", "print", .{});
    try testing.expectError(error.OptionFlagConflict, short_clash.check_definition());

    var long_clash = make_program(&test_output);
    defer long_clash.deinit(gpa);

    _ = long_clash.option(gpa, "-p, --port <n>", "port", .{})
        .option(gpa, "-x, --port", "port", .{});
    try testing.expectError(error.OptionFlagConflict, long_clash.check_definition());

    var bad_flags = make_program(&test_output);
    defer bad_flags.deinit(gpa);

    _ = bad_flags.option(gpa, "-ws", "bad", .{});
    try testing.expectError(error.OptionShortFlagTooLong, bad_flags.check_definition());

    var name_clash = make_program(&test_output);
    defer name_clash.deinit(gpa);

    _ = name_clash.command(gpa, "serve", .{});
    try testing.expect(name_clash.command(gpa, "serve", .{}) == command_module.inert_command);
    try testing.expectError(error.CommandNameConflict, name_clash.check_definition());

    var alias_as_name = make_program(&test_output);
    defer alias_as_name.deinit(gpa);

    _ = alias_as_name.command(gpa, "serve", .{}).alias(gpa, "serve");
    try testing.expectError(error.CommandAliasSameAsName, alias_as_name.check_definition());
    try testing.expect(alias_as_name.first_error == null);

    var alias_clash = make_program(&test_output);
    defer alias_clash.deinit(gpa);

    const serve = alias_clash.command(gpa, "serve", .{});
    _ = alias_clash.command(gpa, "start", .{});
    _ = serve.alias(gpa, "start");
    try testing.expectError(error.CommandNameConflict, alias_clash.check_definition());

    var aliases_program = make_program(&test_output);
    defer aliases_program.deinit(gpa);

    const run = aliases_program.command(gpa, "serve", .{}).aliases(gpa, &.{ "s", "run" });
    try testing.expectEqual(@as(usize, 2), run.get_aliases().len);
    try aliases_program.check_definition();

    var nameless_program = make_program(&test_output);
    defer nameless_program.deinit(gpa);

    _ = nameless_program.add_command(gpa, try Command.create(gpa, ""), .{});
    try testing.expectError(error.CommandNameMissing, nameless_program.check_definition());

    var added_alias_clash = make_program(&test_output);
    defer added_alias_clash.deinit(gpa);

    _ = added_alias_clash.command(gpa, "serve", .{}).alias(gpa, "s");
    const aliased = try Command.create(gpa, "other");
    _ = added_alias_clash.add_command(gpa, aliased.alias(gpa, "s"), .{});
    try testing.expectError(error.CommandNameConflict, added_alias_clash.check_definition());

    var pass_through_program = make_program(&test_output);
    defer pass_through_program.deinit(gpa);

    const passing = try Command.create(gpa, "passing");
    _ = pass_through_program.add_command(gpa, passing.pass_through_options(gpa, true), .{});
    try testing.expectError(
        error.PassThroughWithoutPositionalOptions,
        pass_through_program.check_definition(),
    );

    var variadic_program = make_program(&test_output);
    defer variadic_program.deinit(gpa);

    _ = variadic_program.argument(gpa, "<files...>", "", .{}).argument(gpa, "[more]", "", .{});
    try testing.expectError(error.ArgumentVariadicNotLast, variadic_program.check_definition());

    var never_used = make_program(&test_output);
    defer never_used.deinit(gpa);

    _ = never_used.argument(gpa, "<file>", "", .{
        .default = .{
            .string = "x",
        },
    });
    try testing.expectError(error.ArgumentDefaultNeverUsed, never_used.check_definition());

    var defaults = make_program(&test_output);
    defer defaults.deinit(gpa);

    _ = defaults.argument(gpa, "<count>", "", .{
        .default = .{
            .integer = 1,
        },
        .parser = arg_parser_module.integer,
    }).argument(gpa, "<size>", "", .{
        .default = .{
            .string = "small",
        },
        .choices = &.{"small"},
    });
    try defaults.check_definition();
}

//
// Goal: `add_command` adds a command made separately, keeping its own settings, as default or
// hidden.
// Method: create a command, add it, and parse it.
//
test "add command" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.enable_positional_options(true);
    const brew = try Command.create(gpa, "brew");
    brew.output = test_output.configuration();
    _ = brew.exit_override(null);
    _ = brew.pass_through_options(gpa, true);
    var log: CallLog = .{};
    _ = brew.action(.{
        .context = &log,
        .action_fn = record_action,
    });
    _ = program.add_command(gpa, brew, .{
        .is_default = true,
        .hidden = true,
    });
    try testing.expect(brew.hidden);
    try parse_user(gpa, &program, &.{});
    try testing.expectEqualStrings("brew", log.entries[0]);
    try testing.expectEqual(&program, brew.parent.?);
}

//
// Goal: subcommands copy the inherited settings from their parent when created.
// Method: change settings on a program, then create a subcommand.
//
test "copy inherited settings" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.combine_flag_and_optional_value(false);
    _ = program.allow_excess_arguments(true);
    _ = program.show_help_after_error(.help);
    _ = program.show_suggestion_after_error(false);
    program.help_configuration.sort_options = true;
    _ = program.help_option(gpa, .{
        .flags = "-?, --assist",
    });
    const sub = program.command(gpa, "sub", .{});
    try testing.expect(!sub._combine_flag_and_optional_value);
    try testing.expect(sub._allow_excess_arguments);
    try testing.expect(sub._show_help_after_error == .help);
    try testing.expect(!sub._show_suggestion_after_error);
    try testing.expect(sub.help_configuration.sort_options);
    try testing.expectEqual(program.help_option_state.made, sub.help_option_state.made);
    try testing.expectEqual(program.output.out, sub.output.out);
    try testing.expectEqual(
        program.exit_callback.?.callback_fn,
        sub.exit_callback.?.callback_fn,
    );
}

//
// Goal: usage is built from options, subcommands and arguments, or is the custom usage; the
// name comes from the program path when it has none.
// Method: read usage of several declarations and parse from a process argument list.
//
test "usage and name" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program: Command = .{
        .output = test_output.configuration(),
    };
    defer program.deinit(gpa);

    _ = program.exit_override(null);
    _ = program.allow_excess_arguments(true);
    _ = try program.parse(gpa, &.{ "/usr/local/bin/pizza.exe", "x" }, .{});
    try testing.expectEqualStrings("pizza", program.get_name());
    try testing.expectEqualStrings("/usr/local/bin/pizza.exe", program.script_path.?);
    try testing.expectEqualStrings("x", program.args.items[0]);
    try testing.expectEqual(@as(usize, 2), program.raw_args.items.len);

    var unnamed: Command = .{
        .output = test_output.configuration(),
    };
    defer unnamed.deinit(gpa);

    _ = unnamed.exit_override(null);
    _ = try unnamed.parse(gpa, &.{}, .{});
    try testing.expectEqualStrings("program", unnamed.get_name());

    const plain_usage = try program.get_usage(gpa);
    defer gpa.free(plain_usage);

    try testing.expectEqualStrings("[options]", plain_usage);

    _ = program.command(gpa, "sub", .{});
    _ = program.arguments(gpa, "<first> [second...]");
    const full_usage = try program.get_usage(gpa);
    defer gpa.free(full_usage);

    try testing.expectEqualStrings("[options] [command] <first> [second...]", full_usage);

    _ = program.enable_help_option(gpa, false);
    const no_options_usage = try program.get_usage(gpa);
    defer gpa.free(no_options_usage);

    try testing.expectEqualStrings("[command] <first> [second...]", no_options_usage);

    program.custom_usage = "[global options] command";
    const custom_usage = try program.get_usage(gpa);
    defer gpa.free(custom_usage);

    try testing.expectEqualStrings("[global options] command", custom_usage);
}

//
// Goal: a second parse starts from the state before the first, so values do not carry over.
// Method: parse with an option, then without.
//
test "parse twice" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-v, --verbose", "verbose", .{});
    _ = program.argument(gpa, "[file]", "", .{});
    try parse_user(gpa, &program, &.{ "-v", "a" });
    try expect_boolean(&program, "verbose", true);
    try parse_user(gpa, &program, &.{});
    try testing.expect(program.get_option_value("verbose") == null);
    try testing.expect(program.processed_args.items[0] == null);
    try testing.expect(program.exit_error == null);
}

//
// Goal: the help option is listed with only its free flag when an option takes the other, and
// not at all when both are taken.
// Method: declare `-h` and then `--help` options.
//
test "help option shares flags with options" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-h, --host <name>", "host", .{});
    const with_long = try program.help_information(gpa, .{});
    defer gpa.free(with_long);

    try testing.expect(std.mem.indexOf(
        u8,
        with_long,
        "  --help             display help for command",
    ) != null);

    var short_only = make_program(&test_output);
    defer short_only.deinit(gpa);

    _ = short_only.option(gpa, "--help <topic>", "topic", .{});
    const with_short = try short_only.help_information(gpa, .{});
    defer gpa.free(with_short);

    try testing.expect(std.mem.indexOf(
        u8,
        with_short,
        "  -h              display help for command",
    ) != null);

    _ = short_only.option(gpa, "-h", "hello", .{});
    const without = try short_only.help_information(gpa, .{});
    defer gpa.free(without);

    try testing.expect(std.mem.indexOf(u8, without, "display help for command") == null);
}

//
// Goal: the error message from `parse` replaces the previous one, and commands deeper than the
// program record it on the program.
// Method: fail in a subcommand twice.
//
test "errors are recorded on the program" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    const sub = program.command(gpa, "sub", .{});
    _ = sub.argument(gpa, "<value>", "", .{});
    _ = sub.action(.{
        .action_fn = noop_action,
    });
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"sub"}));
    try expect_exit(&program, .missing_argument, 1, "error: missing required argument 'value'");
    try testing.expect(sub.exit_error == null);
    try testing.expectEqual(error.CommanderError, sub.missing_argument(gpa, "other"));
    try expect_exit(&program, .missing_argument, 1, "error: missing required argument 'other'");
}

//
// Goal: the helper functions recognise the command-line forms commander.js recognises.
// Method: check each helper with matching and non-matching text.
//
test "command line helpers" {
    try testing.expect(command_module.is_maybe_option("-a"));
    try testing.expect(!command_module.is_maybe_option("-"));
    try testing.expect(!command_module.is_maybe_option("a"));

    try testing.expect(command_module.is_long_option_with_value("--a=b"));
    try testing.expect(!command_module.is_long_option_with_value("--=b"));
    try testing.expect(!command_module.is_long_option_with_value("--ab"));
    try testing.expect(!command_module.is_long_option_with_value("-a=b"));

    const negatives = [_][]const u8{ "-1", "-10", "-.5", "-1.5", "-1e5", "-1E+5", "-2.5e-3" };
    for (negatives) |text| {
        try testing.expect(command_module.is_negative_number_text(text));
    }
    const others = [_][]const u8{
        "-",
        "1",
        "--1",
        "-a",
        "-1.",
        "-.",
        "-1e",
        "-1e+",
        "-1x",
        "-1ex",
    };
    for (others) |text| {
        try testing.expect(!command_module.is_negative_number_text(text));
    }

    const split = command_module.split_name_and_args("  clone  <source> [destination]");
    try testing.expectEqualStrings("clone", split.name);
    try testing.expectEqualStrings("<source> [destination]", split.args);
    const bare = command_module.split_name_and_args("serve");
    try testing.expectEqualStrings("", bare.args);

    try testing.expect(command_module.is_choice(&.{ "a", "b" }, "b"));
    try testing.expect(!command_module.is_choice(&.{ "a", "b" }, "c"));
}

//
// Goal: a lone negated option with its own default keeps that default, and a long option with
// an optional value takes the text after `=`.
// Method: declare `--no-sauce` with a default and `--cheese [type]`, then parse.
//
test "negated default and optional value after equals" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "--no-sauce", "remove sauce", .{
        .default = .{ .string = "tomato" },
    });
    _ = program.option(gpa, "--cheese [type]", "add cheese", .{});

    try parse_user(gpa, &program, &.{"--cheese=blue"});
    try expect_string(&program, "sauce", "tomato");
    try expect_string(&program, "cheese", "blue");
}

//
// Goal: a variadic option with a preset that is not a string adds the preset to its list when
// given without a value.
// Method: give `--level [levels...]` an integer preset and repeat it.
//
test "variadic option with a preset" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "--level [levels...]", "levels", .{
        .preset = .{ .integer = 3 },
    });

    try parse_user(gpa, &program, &.{ "--level", "--level" });
    const levels = program.get_option_value("level").?.list;
    try testing.expectEqual(@as(usize, 2), levels.len);
    try testing.expectEqual(@as(i64, 3), levels[0].integer);
    try testing.expectEqual(@as(i64, 3), levels[1].integer);
}

//
// Goal: an option that needs a value and gets none from a parser stores an empty string, and
// text without a leading dash is not a negative number.
// Method: call the free functions directly.
//
test "default flag value and negative number text" {
    const gpa = testing.allocator;
    const option = try @import("option.zig").Option.create(gpa, "--name <text>", "");
    defer option.destroy(gpa);

    try testing.expectEqualStrings("", command_module.default_flag_value(option).string);
    try testing.expect(!command_module.is_negative_number_text("12"));
}

//
// Goal: a help group in the help option settings becomes the heading of the help option.
// Method: set `help_group` and read the help option.
//
test "help option settings with a help group" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.help_option(gpa, .{
        .help_group = "Help:",
    });
    const help_option = (try program.__get_help_option(gpa)).?;
    try testing.expectEqualStrings("Help:", help_option.help_group_heading.?);
}

//
// Goal: functions that allocate free what they made when an allocation fails.
// Method: run each under the failing allocator of `checkAllAllocationFailures`.
//
test "allocation failures" {
    try testing.checkAllAllocationFailures(testing.allocator, usage_with_long_argument, .{});
    try testing.checkAllAllocationFailures(testing.allocator, set_save_and_restore_values, .{});
    try testing.checkAllAllocationFailures(testing.allocator, parse_variadic_values, .{});
    try testing.checkAllAllocationFailures(testing.allocator, declare_and_emit_events, .{});
    try testing.checkAllAllocationFailures(testing.allocator, record_definition_errors, .{});
    try testing.checkAllAllocationFailures(testing.allocator, add_help_command_and_option, .{});
}

fn add_help_command_and_option(gpa: Allocator) !void {
    var program: Command = .{
        ._name = "prog",
    };
    defer program.deinit(gpa);

    const assist = try Command.create(gpa, "assist");
    _ = program.add_help_command(gpa, .{
        .command = assist,
    });
    const custom_help = try Option.create(gpa, "-?, --assist", "");
    _ = program.add_help_option(gpa, custom_help);
    _ = program.add_help_command(gpa, .{
        .settings = .{},
    });
    try program.check_definition();
}

fn record_definition_errors(gpa: Allocator) !void {
    var program: Command = .{
        ._name = "prog",
    };
    defer program.deinit(gpa);

    const refused = program.create_option(gpa, "-ab", "");
    if (refused) |_| {
        return error.TestUnexpectedResult;
    } else |err| {
        if (err != error.OptionShortFlagTooLong) {
            return err;
        }
    }
    _ = program.aliases(gpa, &.{"p"});
    try program.check_definition();
    const names = try command_module.known_names(gpa, &program);
    gpa.free(names);
}

fn usage_with_long_argument(gpa: Allocator) !void {
    var program: Command = .{
        ._name = "program",
    };
    defer program.deinit(gpa);

    _ = program.argument(gpa, "<" ++ "a" ** 300 ++ ">", "", .{});
    try program.check_definition();
    const text = try program.get_usage(gpa);
    defer gpa.free(text);

    try testing.expectEqual(@as(usize, "[options] <>".len + 300), text.len);
}

fn set_save_and_restore_values(gpa: Allocator) !void {
    var program: Command = .{
        ._name = "program",
    };
    defer program.deinit(gpa);

    const list = [_]Value{ .{ .string = "a" }, .{ .string = "b" } };
    _ = program.set_option_value(gpa, "letters", .{ .list = &list });
    _ = program.set_option_value_with_source(gpa, "count", .{ .integer = 1 }, .config);

    const child = program.command(gpa, "child", .{});
    _ = child.set_option_value(gpa, "own", .{ .boolean = true });
    try program.check_definition();
    var combined = try child.opts_with_globals(gpa);
    defer combined.deinit(gpa);

    try testing.expectEqual(@as(usize, 3), combined.count());

    try program.save_state_before_parse(gpa);
    _ = program.set_option_value(gpa, "count", .{ .integer = 2 });
    try program.check_definition();
    try program.restore_state_before_parse(gpa);
    try testing.expectEqual(@as(i64, 1), program.get_option_value("count").?.integer);
}

fn parse_variadic_values(gpa: Allocator) !void {
    var program: Command = .{
        ._name = "program",
    };
    defer program.deinit(gpa);

    _ = program.exit_override(null);
    _ = program.option(gpa, "--letter <letters...>", "", .{});
    _ = try program.parse(gpa, &.{ "--letter", "a", "b" }, .{
        .from = .user,
    });
    try testing.expectEqual(@as(usize, 2), program.get_option_value("letter").?.list.len);
}

//
// Goal: an optional option-argument is taken before a command-argument, and `--` or putting the
// option last avoids that, as the options-in-depth doc shows.
// Method: parse the cook command lines of that doc.
//
test "optional option-argument and command-argument" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.argument(gpa, "[technique]", "", .{});
    _ = program.option(gpa, "-i, --ingredient [ingredient]", "", .{});

    try parse_user(gpa, &program, &.{ "-i", "scrambled" });
    try testing.expectEqual(@as(?Value, null), program.processed_args.items[0]);
    try expect_string(&program, "ingredient", "scrambled");

    try parse_user(gpa, &program, &.{ "-i", "--", "scrambled" });
    try testing.expectEqualStrings("scrambled", program.processed_args.items[0].?.string);
    try expect_boolean(&program, "ingredient", true);

    try parse_user(gpa, &program, &.{ "scrambled", "-i" });
    try testing.expectEqualStrings("scrambled", program.processed_args.items[0].?.string);
    try expect_boolean(&program, "ingredient", true);
}

//
// Goal: in a group of short flags, a flag with an optional value takes the rest of the group as
// its value, unless combining is turned off.
// Method: parse `-lv` with and without `combine_flag_and_optional_value`.
//
test "short group with optional values" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-v, --vegan [count]", "", .{});
    _ = program.option(gpa, "-l, --halal [count]", "", .{});

    try parse_user(gpa, &program, &.{"-lv"});
    try expect_string(&program, "halal", "v");
    try testing.expectEqual(@as(?Value, null), program.get_option_value("vegan"));

    _ = program.combine_flag_and_optional_value(false);
    try parse_user(gpa, &program, &.{"-lv"});
    try expect_boolean(&program, "halal", true);
    try expect_boolean(&program, "vegan", true);
}

//
// Goal: `report_error` records a code of the program's own beside the exit code and message.
// Method: report an error with `custom_code` and read `exit_error`.
//
test "report error with a custom code" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    const result = program.report_error(gpa, "Custom processing has failed", .{
        .exit_code = 2,
        .custom_code = "my.custom.error",
    });
    try testing.expectEqual(error.CommanderError, result);
    try expect_exit(&program, .@"error", 2, "Custom processing has failed");
    try testing.expectEqualStrings("my.custom.error", program.exit_error.?.custom_code.?);
    try testing.expectEqualStrings("Custom processing has failed\n", test_output.err_text());
}

//
// Goal: a command starts with no exit callback, so a parse that stops ends the process, and
// `exit_override` with no callback sets one that makes the parse return `error.CommanderError`.
// Method: read `exit_callback` before and after `exit_override(null)`, then stop a parse with an
// unknown option and with `--help`, as commander.js tests `.exitOverride()`.
//
test "exit override without a callback returns the error" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program: Command = .{
        ._name = "program",
        .output = test_output.configuration(),
    };
    defer program.deinit(gpa);

    try testing.expect(program.exit_callback == null);
    _ = program.exit_override(null);
    try testing.expectEqual(
        @as(@TypeOf(program.exit_callback.?.callback_fn), Command.__exit_override_callback),
        program.exit_callback.?.callback_fn,
    );
    try testing.expect(program.exit_callback.?.context == null);

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"-m"}));
    try expect_exit(&program, .unknown_option, 1, "error: unknown option '-m'");

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--help"}));
    try expect_exit(&program, .help_displayed, 0, "(outputHelp)");
}

//
// Goal: the default exit callback returns `error.CommanderError` whatever the reason.
// Method: call it with a version exit, which has exit code 0.
//
test "exit override callback returns the commander error" {
    const exit_error: CommanderError = .{
        .exit_code = 0,
        .code = .version,
        .message = "1.2.3",
    };
    try testing.expectError(
        error.CommanderError,
        Command.__exit_override_callback(testing.allocator, null, &exit_error),
    );
}

//
// A parse a forked child runs to the end: the user's arguments, and whether the program has an
// exit callback that writes the reason and returns.
//
const ExitingParse = struct {
    //
    // The user's arguments.
    //
    user_args: []const [:0]const u8,

    //
    // Whether the program has `write_exit_reason` as its exit callback.
    //
    has_exit_callback: bool,
};

//
// Runs in a forked child: declares a program `pm` with a version, writing to the process's
// standard output and error output, then parses `exiting_parse.user_args`. Writes `parse
// finished` when the parse returns. A parse that stops ends the child, so the parent sees the
// exit code.
//
fn run_exiting_parse(exiting_parse: *const ExitingParse) anyerror!void {
    const gpa = testing.allocator;
    var stdout_buffer: [256]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(testing.io, &stdout_buffer);
    var stderr_buffer: [256]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(testing.io, &stderr_buffer);
    const stdout = &stdout_writer.interface;

    var program: Command = .{
        ._name = "pm",
    };
    defer program.deinit(gpa);

    program.output = .{
        .out = stdout,
        .err = &stderr_writer.interface,
    };
    _ = program.version(gpa, "1.2.3", .{});
    if (exiting_parse.has_exit_callback) {
        _ = program.exit_override(.{
            .context = stdout,
            .callback_fn = write_exit_reason,
        });
    }
    try parse_user(gpa, &program, exiting_parse.user_args);
    try stdout.writeAll("parse finished\n");
    try stdout.flush();
}

//
// Writes the code and exit code of `exit_error` to the writer in `context` without flushing it,
// and returns, so the process ends only after the library flushes the output.
//
fn write_exit_reason(
    gpa: Allocator,
    context: ?*anyopaque,
    exit_error: *const CommanderError,
) anyerror!void {
    _ = gpa;
    const writer: *std.Io.Writer = @ptrCast(@alignCast(context.?));
    try writer.print("exit callback: {s} {d}\n", .{
        commander_error_module.code_text(exit_error.code),
        exit_error.exit_code,
    });
}

//
// Goal: with no exit callback, or one that returns, a parse that stops flushes the output and
// ends the process with commander's exit code, as commander.js calls `process.exit`. A parse
// that does not stop returns.
// Method: run each parse in a forked child and check its output and exit code.
//
test "a parse that stops ends the process" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    const gpa = testing.allocator;
    const cases = [_]struct {
        exiting_parse: ExitingParse,
        exit_code: u8,
        stdout: []const u8,
        stderr: []const u8,
    }{
        .{
            .exiting_parse = .{
                .user_args = &.{"--version"},
                .has_exit_callback = false,
            },
            .exit_code = 0,
            .stdout = "1.2.3\n",
            .stderr = "",
        },
        .{
            .exiting_parse = .{
                .user_args = &.{"--unknown"},
                .has_exit_callback = false,
            },
            .exit_code = 1,
            .stdout = "",
            .stderr = "error: unknown option '--unknown'\n",
        },
        .{
            .exiting_parse = .{
                .user_args = &.{"--unknown"},
                .has_exit_callback = true,
            },
            .exit_code = 1,
            .stdout = "exit callback: commander.unknownOption 1\n",
            .stderr = "error: unknown option '--unknown'\n",
        },
        .{
            .exiting_parse = .{
                .user_args = &.{},
                .has_exit_callback = false,
            },
            .exit_code = 0,
            .stdout = "parse finished\n",
            .stderr = "",
        },
    };
    for (&cases) |*case| {
        const forked_run = try forked_process.run_forked(
            gpa,
            &case.exiting_parse,
            run_exiting_parse,
        );
        defer forked_process.free_forked_run(gpa, &forked_run);

        try testing.expectEqualStrings(case.stdout, forked_run.stdout);
        try testing.expectEqualStrings(case.stderr, forked_run.stderr);
        try testing.expectEqual(exited_term(case.exit_code), forked_run.term);
    }
}

//
// Returns the status of a process that exited with `exit_code`, for comparing with a test run.
//
fn exited_term(exit_code: u8) std.process.Child.Term {
    return .{
        .exited = exit_code,
    };
}

//
// Records the exit error a callback received and returns `error.CustomExit`, as the commander.js
// test throws a custom error from its callback.
//
const ExitRecord = struct {
    exit_code: u8 = 255,
    code: ?ErrorCode = null,
    calls: u32 = 0,
};

fn record_exit_callback(
    gpa: Allocator,
    context: ?*anyopaque,
    exit_error: *const CommanderError,
) anyerror!void {
    _ = gpa;
    const record: *ExitRecord = @ptrCast(@alignCast(context.?));
    record.exit_code = exit_error.exit_code;
    record.code = exit_error.code;
    record.calls += 1;
    return error.CustomExit;
}

//
// Goal: a callback given to `exit_override` is called with the reason after the output is
// written, its error is what the parse returns, and subcommands made with `command` call it too.
// Method: stop a parse with an unknown option, then with a missing argument of a subcommand,
// and with the version option.
//
test "exit override with a callback" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program: Command = .{
        ._name = "program",
        .output = test_output.configuration(),
    };
    defer program.deinit(gpa);

    var record: ExitRecord = .{};
    _ = program.exit_override(.{
        .context = &record,
        .callback_fn = record_exit_callback,
    });
    _ = program.version(gpa, "1.2.3", .{});
    const sub = program.command(gpa, "sub <value>", .{});
    _ = sub.action(.{
        .action_fn = noop_action,
    });

    try testing.expectError(error.CustomExit, parse_user(gpa, &program, &.{"-m"}));
    try testing.expectEqual(@as(u8, 1), record.exit_code);
    try testing.expectEqual(@as(?ErrorCode, .unknown_option), record.code);
    try testing.expectEqualStrings("error: unknown option '-m'\n", test_output.err_text());

    try testing.expectError(error.CustomExit, parse_user(gpa, &program, &.{"sub"}));
    try expect_exit(&program, .missing_argument, 1, "error: missing required argument 'value'");
    try testing.expectEqual(@as(u32, 2), record.calls);

    try testing.expectError(error.CustomExit, parse_user(gpa, &program, &.{"-V"}));
    try testing.expectEqual(@as(u8, 0), record.exit_code);
    try testing.expectEqualStrings("1.2.3\n", test_output.out_text());
    try testing.expectEqual(@as(u32, 3), record.calls);
}

//
// Records each call of an event listener: how many there were, the command that emitted the
// event, and the arguments of the last call written as text, because the arguments borrow lists
// that are freed when the emitting call returns.
//
const EventRecorder = struct {
    calls: u32 = 0,
    emitter: ?*Command = null,
    text_buffer: [256]u8 = undefined,
    text_len: usize = 0,

    fn text(recorder: *const EventRecorder) []const u8 {
        return recorder.text_buffer[0..recorder.text_len];
    }
};

fn record_event(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    event_args: command_module.EventArgs,
) anyerror!void {
    _ = gpa;
    const recorder: *EventRecorder = @ptrCast(@alignCast(context.?));
    recorder.calls += 1;
    recorder.emitter = command;
    var writer: std.Io.Writer = .fixed(&recorder.text_buffer);
    switch (event_args) {
        .none => {
            try writer.writeAll("none");
        },
        .option_value => |option_value| {
            if (option_value) |value_text| {
                try writer.print("value:{s}", .{value_text});
            } else {
                try writer.writeAll("null");
            }
        },
        .command => |command_args| {
            try writer.writeAll("operands:");
            for (command_args.operands) |operand| {
                try writer.print("[{s}]", .{operand});
            }
            try writer.writeAll(" unknown:");
            for (command_args.unknown) |unknown_arg| {
                try writer.print("[{s}]", .{unknown_arg});
            }
        },
        .help => |help_context| {
            try writer.print("error:{} command:{s}", .{
                help_context.is_error,
                help_context.command.get_name(),
            });
        },
    }
    recorder.text_len = writer.end;
}

fn event_listener(recorder: *EventRecorder) command_module.EventListener {
    return .{
        .context = recorder,
        .listener_fn = record_event,
    };
}

//
// A listener that records its label in a call log, for tests of the order listeners run in.
//
const LoggedListener = struct {
    log: *CallLog,
    label: []const u8,
};

fn log_event(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    event_args: command_module.EventArgs,
) anyerror!void {
    _ = gpa;
    _ = command;
    _ = event_args;
    const logged: *LoggedListener = @ptrCast(@alignCast(context.?));
    logged.log.record(logged.label);
}

//
// Goal: `command:*` listeners are called for an unrecognised command or argument and not
// otherwise, and an unknown option after an unrecognised command still calls the listener with
// no error, as the commander.js tests of `Command.on('command:*')` check.
// Method: parse each case with a listener on `command:*` and count its calls.
//
test "command:* listener" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var no_arguments = make_program(&test_output);
    defer no_arguments.deinit(gpa);

    var no_arguments_recorder: EventRecorder = .{};
    _ = no_arguments.on(gpa, "command:*", event_listener(&no_arguments_recorder));
    try parse_user(gpa, &no_arguments, &.{});
    try testing.expectEqual(@as(u32, 0), no_arguments_recorder.calls);

    var no_commands = make_program(&test_output);
    defer no_commands.deinit(gpa);

    var no_commands_recorder: EventRecorder = .{};
    _ = no_commands.on(gpa, "command:*", event_listener(&no_commands_recorder));
    try parse_user(gpa, &no_commands, &.{"unrecognised-command"});
    try testing.expectEqual(@as(u32, 1), no_commands_recorder.calls);

    var log: CallLog = .{};
    var recognised = make_program(&test_output);
    defer recognised.deinit(gpa);

    const install = recognised.command(gpa, "install", .{});
    _ = install.action(.{
        .context = &log,
        .action_fn = record_action,
    });
    var recognised_recorder: EventRecorder = .{};
    _ = recognised.on(gpa, "command:*", event_listener(&recognised_recorder));
    try parse_user(gpa, &recognised, &.{"install"});
    try testing.expectEqual(@as(u32, 0), recognised_recorder.calls);
    try testing.expectEqual(@as(usize, 1), log.count);

    var unrecognised = make_program(&test_output);
    defer unrecognised.deinit(gpa);

    _ = unrecognised.command(gpa, "install", .{});
    var unrecognised_recorder: EventRecorder = .{};
    _ = unrecognised.on(gpa, "command:*", event_listener(&unrecognised_recorder));
    try parse_user(gpa, &unrecognised, &.{"unrecognised-command"});
    try testing.expectEqual(@as(u32, 1), unrecognised_recorder.calls);

    try parse_user(gpa, &unrecognised, &.{ "intsall", "--unknown" });
    try testing.expectEqual(@as(u32, 2), unrecognised_recorder.calls);
    try testing.expectEqualStrings(
        "operands:[intsall] unknown:[--unknown]",
        unrecognised_recorder.text(),
    );
    try testing.expectEqual(&unrecognised, unrecognised_recorder.emitter.?);
    try testing.expectEqualStrings("", test_output.err_text());
    try testing.expectEqual(@as(?CommanderError, null), unrecognised.exit_error);
}

//
// Goal: the parent emits `command:<name>` for a subcommand with an action, after the action and
// before the post-action hooks, and for a subcommand without an action when the parent has a
// listener, with the operands and unknown arguments, as the commander.js tests of `command:sub`
// check.
// Method: add listeners on the program for a subcommand, parse it, and read the call log and the
// recorded arguments.
//
test "command:<name> listener" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var log: CallLog = .{};
    var with_action = make_program(&test_output);
    defer with_action.deinit(gpa);

    const sub = with_action.command(gpa, "sub <file>", .{});
    _ = sub.action(.{
        .context = &log,
        .action_fn = record_action,
    });
    _ = with_action.hook(gpa, .pre_action, .{
        .context = &log,
        .hook_fn = record_pre_action,
    });
    _ = with_action.hook(gpa, .post_action, .{
        .context = &log,
        .hook_fn = record_post_action,
    });
    var logged: LoggedListener = .{
        .log = &log,
        .label = "event",
    };
    _ = with_action.on(gpa, "command:sub", .{
        .context = &logged,
        .listener_fn = log_event,
    });
    var recorder: EventRecorder = .{};
    _ = with_action.on(gpa, "command:sub", event_listener(&recorder));
    try parse_user(gpa, &with_action, &.{ "sub", "file" });
    const joined = try log.joined(gpa);
    defer gpa.free(joined);

    try testing.expectEqualStrings("program,sub,event,post-program", joined);
    try testing.expectEqualStrings("operands:[file] unknown:", recorder.text());
    try testing.expectEqual(&with_action, recorder.emitter.?);

    var without_action = make_program(&test_output);
    defer without_action.deinit(gpa);

    const plain = without_action.command(gpa, "sub [file]", .{});
    var plain_recorder: EventRecorder = .{};
    _ = without_action.on(gpa, "command:sub", event_listener(&plain_recorder));
    try parse_user(gpa, &without_action, &.{"sub"});
    try testing.expectEqual(@as(u32, 1), plain_recorder.calls);
    try testing.expectEqual(@as(usize, 1), plain.processed_args.items.len);

    try testing.expectError(
        error.CommanderError,
        parse_user(gpa, &without_action, &.{ "sub", "--unknown" }),
    );
    try testing.expectEqual(@as(u32, 1), plain_recorder.calls);
    try testing.expectEqual(ErrorCode.unknown_option, without_action.exit_error.?.code);
}

//
// Goal: an option on the command line emits `option:<name>` only, and one from the environment
// emits `optionEnv:<name>` only, with the value, or with no arguments for a boolean or negated
// option, as the commander.js tests of the events dispatched for env check.
// Method: add listeners for both events and parse with the command line, the environment or
// both.
//
test "option and optionEnv events" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var environ_map: std.process.Environ.Map = .init(gpa);
    defer environ_map.deinit();

    try environ_map.put("BAR", "env");

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var option_recorder: EventRecorder = .{};
    var env_recorder: EventRecorder = .{};
    _ = program.on(gpa, "option:foo", event_listener(&option_recorder));
    _ = program.on(gpa, "optionEnv:foo", event_listener(&env_recorder));
    _ = program.option(gpa, "-f, --foo <required...>", "foo", .{
        .env = "BAR",
    });
    _ = try program.parse(gpa, &.{ "--foo", "cli" }, .{
        .from = .user,
        .environ_map = &environ_map,
    });
    try testing.expectEqual(@as(u32, 1), option_recorder.calls);
    try testing.expectEqualStrings("value:cli", option_recorder.text());
    try testing.expectEqual(@as(u32, 0), env_recorder.calls);

    _ = try program.parse(gpa, &.{}, .{
        .from = .user,
        .environ_map = &environ_map,
    });
    try testing.expectEqual(@as(u32, 1), option_recorder.calls);
    try testing.expectEqual(@as(u32, 1), env_recorder.calls);
    try testing.expectEqualStrings("value:env", env_recorder.text());

    var optional = make_program(&test_output);
    defer optional.deinit(gpa);

    var optional_recorder: EventRecorder = .{};
    _ = optional.on(gpa, "optionEnv:foo", event_listener(&optional_recorder));
    _ = optional.option(gpa, "-f, --foo [optional]", "foo", .{
        .env = "BAR",
    });
    _ = try optional.parse(gpa, &.{}, .{
        .from = .user,
        .environ_map = &environ_map,
    });
    try testing.expectEqualStrings("value:env", optional_recorder.text());

    var boolean = make_program(&test_output);
    defer boolean.deinit(gpa);

    var boolean_recorder: EventRecorder = .{};
    var negated_recorder: EventRecorder = .{};
    _ = boolean.on(gpa, "optionEnv:foo", event_listener(&boolean_recorder));
    _ = boolean.on(gpa, "optionEnv:no-bar", event_listener(&negated_recorder));
    _ = boolean.option(gpa, "-f, --foo", "foo", .{
        .env = "BAR",
    });
    _ = boolean.option(gpa, "-B, --no-bar", "no bar", .{
        .env = "BAR",
    });
    _ = try boolean.parse(gpa, &.{}, .{
        .from = .user,
        .environ_map = &environ_map,
    });
    try testing.expectEqualStrings("none", boolean_recorder.text());
    try testing.expectEqualStrings("none", negated_recorder.text());
    try testing.expectEqual(false, boolean.get_option_value("bar").?.boolean);
}

//
// Goal: each way an option is written on the command line emits `option:<name>` with what
// commander.js emits: the value, null for an optional value left out, and no arguments for a
// flag, including flags split from a group such as `-ab`.
// Method: record the events of several options while parsing a command line that uses each form.
//
test "option event arguments" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-a, --alpha", "alpha", .{});
    _ = program.option(gpa, "-b, --beta", "beta", .{});
    _ = program.option(gpa, "-c, --cheese [type]", "cheese", .{});
    _ = program.option(gpa, "-n, --name <text>", "name", .{});
    _ = program.option(gpa, "-l, --list <items...>", "list", .{});
    var alpha: EventRecorder = .{};
    var beta: EventRecorder = .{};
    var cheese: EventRecorder = .{};
    var name: EventRecorder = .{};
    var list: EventRecorder = .{};
    _ = program.on(gpa, "option:alpha", event_listener(&alpha));
    _ = program.on(gpa, "option:beta", event_listener(&beta));
    _ = program.on(gpa, "option:cheese", event_listener(&cheese));
    _ = program.on(gpa, "option:name", event_listener(&name));
    _ = program.on(gpa, "option:list", event_listener(&list));

    try parse_user(gpa, &program, &.{ "-ab", "--cheese", "--name=x", "-l", "one", "two" });
    try testing.expectEqualStrings("none", alpha.text());
    try testing.expectEqualStrings("none", beta.text());
    try testing.expectEqualStrings("null", cheese.text());
    try testing.expectEqualStrings("value:x", name.text());
    try testing.expectEqual(@as(u32, 2), list.calls);
    try testing.expectEqualStrings("value:two", list.text());

    try parse_user(gpa, &program, &.{ "-cblue", "-n", "y" });
    try testing.expectEqualStrings("value:blue", cheese.text());
    try testing.expectEqualStrings("value:y", name.text());
}

//
// Records whether the `debug` option had a value when its event was emitted.
//
fn record_debug_value(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    event_args: command_module.EventArgs,
) anyerror!void {
    _ = gpa;
    _ = event_args;
    const has_value: *?bool = @ptrCast(@alignCast(context.?));
    has_value.* = command.get_option_value("debug") != null;
}

//
// Goal: the listener that stores an option's value runs in turn with the program's listeners, so
// a listener added before the option sees no value and one added after sees the value, as
// commander.js keeps every listener on one list. A listener's error stops the parse.
// Method: add listeners before and after the option and parse it; then add a failing listener.
//
test "option listeners run in the order they were added" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var before: ?bool = null;
    var after: ?bool = null;
    _ = program.on(gpa, "option:debug", .{
        .context = &before,
        .listener_fn = record_debug_value,
    });
    _ = program.option(gpa, "-d, --debug", "debug", .{});
    _ = program.on(gpa, "option:debug", .{
        .context = &after,
        .listener_fn = record_debug_value,
    });
    try testing.expectEqual(@as(u32, 3), program.listener_count("option:debug"));

    try parse_user(gpa, &program, &.{"-d"});
    try testing.expectEqual(false, before.?);
    try testing.expectEqual(true, after.?);

    _ = program.on(gpa, "option:debug", .{
        .listener_fn = failing_listener,
    });
    try testing.expectError(error.ListenerFailed, parse_user(gpa, &program, &.{"-d"}));
}

fn failing_listener(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    event_args: command_module.EventArgs,
) anyerror!void {
    _ = gpa;
    _ = context;
    _ = command;
    _ = event_args;
    return error.ListenerFailed;
}

//
// Goal: the version option's listener runs in turn with the program's listeners: one added
// before `version` runs before the version is written, and one added after never runs, because
// the version listener stops the parse.
// Method: add listeners on `option:version` around `version` and parse `-V`.
//
test "version listener order" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var before: EventRecorder = .{};
    var after: EventRecorder = .{};
    _ = program.on(gpa, "option:version", event_listener(&before));
    _ = program.version(gpa, "1.0.0", .{});
    _ = program.on(gpa, "option:version", event_listener(&after));

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"-V"}));
    try testing.expectEqual(@as(u32, 1), before.calls);
    try testing.expectEqual(@as(u32, 0), after.calls);
    try testing.expectEqualStrings("1.0.0\n", test_output.out_text());
}

//
// Writes the text the context points to through the help context, as a commander.js help
// listener calls `context.write`.
//
fn write_help_event_text(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    event_args: command_module.EventArgs,
) anyerror!void {
    _ = command;
    const text: *const []const u8 = @ptrCast(@alignCast(context.?));
    try event_args.help.write(gpa, text.*);
}

//
// Goal: help emits `beforeAllHelp` from the program down, `beforeHelp`, the deprecated help flag
// event, `afterHelp` and `afterAllHelp` from the command up, with the help context; text from
// `add_help_text` is written in turn with listeners on the same event; and help to the error
// output goes there through `write`.
// Method: add listeners and help text on a program and a subcommand, then show the subcommand's
// help.
//
test "help events" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.help_option(gpa, .{
        .flags = "-?, --assist",
    });
    const sub = program.command(gpa, "sub", .{});
    var log: CallLog = .{};
    var program_before_all: LoggedListener = .{
        .log = &log,
        .label = "program beforeAll",
    };
    var sub_before_all: LoggedListener = .{
        .log = &log,
        .label = "sub beforeAll",
    };
    var program_after_all: LoggedListener = .{
        .log = &log,
        .label = "program afterAll",
    };
    var sub_after_all: LoggedListener = .{
        .log = &log,
        .label = "sub afterAll",
    };
    var assist: LoggedListener = .{
        .log = &log,
        .label = "assist",
    };
    _ = program.on(gpa, "beforeAllHelp", .{
        .context = &program_before_all,
        .listener_fn = log_event,
    });
    _ = sub.on(gpa, "beforeAllHelp", .{
        .context = &sub_before_all,
        .listener_fn = log_event,
    });
    _ = program.on(gpa, "afterAllHelp", .{
        .context = &program_after_all,
        .listener_fn = log_event,
    });
    _ = sub.on(gpa, "afterAllHelp", .{
        .context = &sub_after_all,
        .listener_fn = log_event,
    });
    _ = sub.on(gpa, "--assist", .{
        .context = &assist,
        .listener_fn = log_event,
    });
    var before_recorder: EventRecorder = .{};
    _ = sub.on(gpa, "beforeHelp", event_listener(&before_recorder));

    var first_text: []const u8 = "first";
    var last_text: []const u8 = "last\n";
    _ = sub.on(gpa, "afterHelp", .{
        .context = @ptrCast(&first_text),
        .listener_fn = write_help_event_text,
    });
    _ = sub.add_help_text(gpa, .after, .{ .text = "middle" });
    _ = sub.on(gpa, "afterHelp", .{
        .context = @ptrCast(&last_text),
        .listener_fn = write_help_event_text,
    });

    try sub.output_help(gpa, .{});
    const joined = try log.joined(gpa);
    defer gpa.free(joined);

    try testing.expectEqualStrings(
        "program beforeAll,sub beforeAll,assist,sub afterAll,program afterAll",
        joined,
    );
    try testing.expectEqualStrings("error:false command:sub", before_recorder.text());
    try testing.expect(std.mem.endsWith(u8, test_output.out_text(), "\nfirstmiddle\nlast\n"));

    try sub.output_help(gpa, .{
        .is_error = true,
    });
    try testing.expectEqualStrings("error:true command:sub", before_recorder.text());
    try testing.expect(std.mem.endsWith(u8, test_output.err_text(), "\nfirstmiddle\nlast\n"));

    var short_only = make_program(&test_output);
    defer short_only.deinit(gpa);

    _ = short_only.help_option(gpa, .{
        .flags = "-h",
    });
    var help_recorder: EventRecorder = .{};
    _ = short_only.on(gpa, "-h", event_listener(&help_recorder));
    _ = short_only.on(gpa, "--help", event_listener(&help_recorder));
    try short_only.output_help(gpa, .{});
    _ = short_only.enable_help_option(gpa, false);
    try short_only.output_help(gpa, .{});
    try testing.expectEqual(@as(u32, 0), help_recorder.calls);
}

//
// Adds a recording listener for `event_name` on the command that emits it, the first time it is
// called, so a test can check that a listener added during an emit runs from the next one.
//
const ListenerAdder = struct {
    added: EventRecorder = .{},
    calls: u32 = 0,
};

fn add_listener_during_emit(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    event_args: command_module.EventArgs,
) anyerror!void {
    _ = event_args;
    const adder: *ListenerAdder = @ptrCast(@alignCast(context.?));
    adder.calls += 1;
    if (adder.calls == 1) {
        _ = command.on(gpa, "custom", event_listener(&adder.added));
    }
}

//
// Goal: `emit` calls the listeners for the name and returns whether there were any;
// `listener_count` counts them, including those commander.js adds itself; and a listener added
// while an event is emitted runs from the next emit, as EventEmitter calls a copy of its list.
// Method: emit custom events with and without listeners, and from a listener that adds another.
//
test "emit and listener_count" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    try testing.expectEqual(false, try program.emit(gpa, "custom", .none));
    try testing.expectEqual(@as(u32, 0), program.listener_count("custom"));

    var adder: ListenerAdder = .{};
    _ = program.on(gpa, "custom", .{
        .context = &adder,
        .listener_fn = add_listener_during_emit,
    });
    try testing.expectEqual(true, try program.emit(gpa, "custom", .{
        .option_value = "text",
    }));
    try testing.expectEqual(@as(u32, 0), adder.added.calls);
    try testing.expectEqual(@as(u32, 2), program.listener_count("custom"));

    try testing.expectEqual(true, try program.emit(gpa, "custom", .{
        .option_value = null,
    }));
    try testing.expectEqual(@as(u32, 1), adder.added.calls);
    try testing.expectEqualStrings("null", adder.added.text());

    _ = program.option(gpa, "--port <number>", "port", .{
        .env = "PORT",
    });
    _ = program.option(gpa, "--quiet", "quiet", .{});
    try testing.expectEqual(@as(u32, 1), program.listener_count("option:port"));
    try testing.expectEqual(@as(u32, 1), program.listener_count("optionEnv:port"));
    try testing.expectEqual(@as(u32, 0), program.listener_count("optionEnv:quiet"));

    try testing.expectEqual(true, try program.emit(gpa, "option:port", .{
        .option_value = "80",
    }));
    try expect_string(&program, "port", "80");
}

//
// Goal: the free functions behind the listeners map their inputs as commander.js does: event
// arguments to the option value, and each help position to its event name.
// Method: call them directly.
//
test "raw_option_value and help_event_name" {
    try testing.expectEqual(
        command_module.RawOptionValue.flag,
        command_module.raw_option_value(.none),
    );
    try testing.expectEqual(
        command_module.RawOptionValue.missing,
        command_module.raw_option_value(.{ .option_value = null }),
    );
    try testing.expectEqualStrings(
        "x",
        command_module.raw_option_value(.{ .option_value = "x" }).text,
    );
    try testing.expectEqualStrings("beforeAllHelp", command_module.help_event_name(.before_all));
    try testing.expectEqualStrings("beforeHelp", command_module.help_event_name(.before));
    try testing.expectEqualStrings("afterHelp", command_module.help_event_name(.after));
    try testing.expectEqualStrings("afterAllHelp", command_module.help_event_name(.after_all));
}

//
// Declares options, the version, help text and listeners, then parses and shows help, for the
// allocation failure test. The output writers use the testing allocator, so only the library's
// own allocations fail.
//
fn declare_and_emit_events(gpa: Allocator) !void {
    var test_output: TestOutput = .init(testing.allocator);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var recorder: EventRecorder = .{};
    var other_recorder: EventRecorder = .{};
    _ = program.once(gpa, "unused", event_listener(&recorder));
    _ = program.once(gpa, "option:port", event_listener(&other_recorder));
    _ = program.on(gpa, "option:port", event_listener(&recorder));
    _ = program.once(gpa, "option:port", event_listener(&recorder));
    const listed = try program.event_listeners(gpa, "option:port");
    gpa.free(listed);
    _ = program.option(gpa, "--port <number>", "port", .{
        .env = "PORT",
        .default = .{ .string = "80" },
    });
    _ = program.version(gpa, "1.0.0", .{});
    _ = program.add_help_text(gpa, .after, .{ .text = "after" });
    const sub = program.command(gpa, "sub", .{});
    _ = program.on(gpa, "command:sub", event_listener(&recorder));
    try parse_user(gpa, &program, &.{ "--port", "8080", "sub" });
    try sub.output_help(gpa, .{});
}

//
// Goal: a help option made with `help_option` is shared with subcommands made later with
// `command`, and keeps the options group heading the program had when `help_option` was called,
// as commander.js shares its `_helpOption` object and fixes its group then.
// Method: set a heading, customise the help option, change the heading, add a subcommand and
// compare its help with what commander.js prints for the same program.
//
test "help option is shared with subcommands and keeps its group" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.name("prog");
    program.options_group_heading = "Group:";
    _ = program.help_option(gpa, .{
        .flags = "-h, --help",
    });
    program.options_group_heading = "Later:";
    const sub = program.command(gpa, "sub", .{});
    try testing.expectEqual(program.help_option_state.made, sub.help_option_state.made);

    const sub_help = try sub.help_information(gpa, .{});
    defer gpa.free(sub_help);

    try testing.expectEqualStrings(
        "Usage: prog sub [options]\n\nGroup:\n  -h, --help  display help for command\n",
        sub_help,
    );

    //
    // A help option made when first needed, with no flags or description given, is listed
    // under "Options:", as in the commander.js test "when implicit help option then help option
    // not affected".
    //
    var implicit = make_program(&test_output);
    defer implicit.deinit(gpa);

    implicit.options_group_heading = "Group:";
    const implicit_option = (try implicit.__get_help_option(gpa)).?;
    try testing.expect(implicit_option.help_group_heading == null);

    //
    // `enable_help_option(true)` makes the help option at once in the heading set then, as in
    // the commander.js test "when .helpOption(true) then help option in group".
    //
    var enabled = make_program(&test_output);
    defer enabled.deinit(gpa);

    enabled.options_group_heading = "Group:";
    _ = enabled.enable_help_option(gpa, true);
    enabled.options_group_heading = "Later:";
    const enabled_option = (try enabled.__get_help_option(gpa)).?;
    try testing.expectEqualStrings("Group:", enabled_option.help_group_heading.?);
}

//
// Goal: a help command made with `help_command` is shared with subcommands made later and keeps
// the commands group heading of that moment, as commander.js shares `_helpCommand`.
// Method: set a heading, customise the help command, change the heading, then read the help
// command of the program and of a subcommand that has its own subcommand; also turn the help
// command on with `enable_help_command(true)` under a heading.
//
test "help command is shared with subcommands and keeps its group" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    program.commands_group_heading = "Group:";
    _ = program.help_command(gpa, .{
        .name_and_args = "assist [command]",
    });
    program.commands_group_heading = "Later:";
    const sub = program.command(gpa, "sub", .{});
    _ = sub.command(gpa, "leaf", .{});
    const program_help = (try program.__get_help_command(gpa)).?;
    const sub_help = (try sub.__get_help_command(gpa)).?;
    try testing.expectEqual(program_help, sub_help);
    try testing.expectEqualStrings("assist", sub_help.get_name());
    try testing.expectEqualStrings("Group:", sub_help.help_group_heading.?);

    var enabled = make_program(&test_output);
    defer enabled.deinit(gpa);

    enabled.commands_group_heading = "Group:";
    _ = enabled.enable_help_command(gpa, true);
    enabled.commands_group_heading = "Later:";
    const enabled_help = (try enabled.__get_help_command(gpa)).?;
    try testing.expectEqualStrings("Group:", enabled_help.help_group_heading.?);
    _ = enabled.enable_help_command(gpa, false);
    try testing.expect(try enabled.__get_help_command(gpa) == null);
}

//
// Goal: `enable_help_option(true)` keeps a help option customised before, and after
// `enable_help_option(false)` brings back the default, as the commander.js tests "when
// helpOption(true) after customise then helpInformation still customised" and "when
// helpOption(true) after false then helpInformation does include --help" check.
// Method: customise, turn on and read the help; turn off, turn on and read the help.
//
test "enable_help_option keeps a customised help option" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.help_option(gpa, .{
        .flags = "--ASSIST",
    });
    _ = program.enable_help_option(gpa, true);
    const customised_help = try program.help_information(gpa, .{});
    defer gpa.free(customised_help);

    try testing.expect(std.mem.indexOf(u8, customised_help, "--ASSIST") != null);

    _ = program.enable_help_option(gpa, false);
    const disabled_help = try program.help_information(gpa, .{});
    defer gpa.free(disabled_help);

    try testing.expect(std.mem.indexOf(u8, disabled_help, "--ASSIST") == null);

    _ = program.enable_help_option(gpa, true);
    const default_help = try program.help_information(gpa, .{});
    defer gpa.free(default_help);

    try testing.expect(std.mem.indexOf(u8, default_help, "-h, --help") != null);
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--help"}));
    try expect_exit(&program, .help_displayed, 0, "(outputHelp)");

    _ = program.help_option(gpa, .{
        .flags = "-ws",
    });
    try testing.expectError(error.OptionShortFlagTooLong, program.check_definition());
}

//
// Goal: `pass_through_options` refuses pass-through for a subcommand whose parent does not have
// positional options on, when it is called, and `add_command` refuses such a subcommand, each
// with the commander.js message, as the commander.js tests "broken passThrough" check.
// Method: turn pass-through on for a subcommand of a program without positional options, and
// add a command with pass-through on to another such program.
//
test "pass-through options are checked when turned on" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    const message = "passThroughOptions cannot be used for 'sub' without turning on " ++
        "enablePositionalOptions for parent command(s)";
    const sub = program.command(gpa, "sub", .{}).pass_through_options(gpa, true);
    try testing.expectError(error.PassThroughWithoutPositionalOptions, sub.check_definition());
    try testing.expect(sub._pass_through_options);
    try testing.expectEqualStrings(message, sub.definition_error.?);

    var adding = make_program(&test_output);
    defer adding.deinit(gpa);

    const added = try Command.create(gpa, "sub2");
    _ = adding.add_command(gpa, added.pass_through_options(gpa, true), .{});
    try testing.expectError(error.PassThroughWithoutPositionalOptions, adding.check_definition());
    try testing.expectEqualStrings(
        "passThroughOptions cannot be used for 'sub2' without turning on " ++
            "enablePositionalOptions for parent command(s)",
        adding.definition_error.?,
    );
}

//
// Goal: `report_error` with exit code 0 reports exit code 1, as commander.js takes
// `exitCode || 1`.
// Method: report an error with exit code 0 and read the exit error.
//
test "report_error turns exit code 0 into 1" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    const result = program.report_error(gpa, "Bye", .{
        .exit_code = 0,
    });
    try testing.expectEqual(error.CommanderError, result);
    try expect_exit(&program, .@"error", 1, "Bye");
}

//
// Goal: the first value of a variadic argument with choices replaces a list default rather than
// adding to it, as commander.js `_collectValue` does (node gives ["b","a"]).
// Method: declare `[c...]` with choices and default ["a"], parse "b a" and read the value.
//
test "variadic argument with choices replaces its default" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.argument(gpa, "[c...]", "", .{
        .choices = &.{ "a", "b" },
        .default = .{
            .list = &.{
                .{
                    .string = "a",
                },
            },
        },
    });
    _ = program.action(.{
        .action_fn = noop_action,
    });
    try parse_user(gpa, &program, &.{ "b", "a" });
    const values = program.processed_args.items[0].?.list;
    try testing.expectEqual(@as(usize, 2), values.len);
    try testing.expectEqualStrings("b", values[0].string);
    try testing.expectEqualStrings("a", values[1].string);
}

//
// Goal: a variadic option with a preset that is not text and a list default stores the preset
// alone, as commander.js gives `[5]`; a preset with choices is refused quoting `null`, the value
// given before the preset, as commander.js does.
// Method: parse `--n` for a variadic option with preset 5 and default ["d"], and `--size` for an
// option with choices and preset 20, and a string preset "huge".
//
test "option presets with variadic options and choices" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "--n [v...]", "", .{
        .preset = .{
            .integer = 5,
        },
        .default = .{
            .list = &.{
                .{
                    .string = "d",
                },
            },
        },
    });
    _ = program.option(gpa, "--size [n]", "", .{
        .choices = &.{ "1", "2" },
        .preset = .{
            .integer = 20,
        },
    });
    _ = program.option(gpa, "--word", "", .{
        .choices = &.{"small"},
        .preset = .{
            .string = "huge",
        },
    });
    try parse_user(gpa, &program, &.{ "--n", "--n" });
    const values = program.get_option_value("n").?.list;
    try testing.expectEqual(@as(usize, 2), values.len);
    try testing.expectEqual(@as(i64, 5), values[0].integer);
    try testing.expectEqual(@as(i64, 5), values[1].integer);

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--size"}));
    try expect_exit(
        &program,
        .invalid_argument,
        1,
        "error: option '--size [n]' argument 'null' is invalid. Allowed choices are 1, 2.",
    );
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--word"}));
    try expect_exit(
        &program,
        .invalid_argument,
        1,
        "error: option '--word' argument 'undefined' is invalid. Allowed choices are small.",
    );
}

//
// Goal: a conflict involving a value the program set with source `.env` for an option without
// an environment variable names `environment variable 'undefined'`, as commander.js does.
// Method: set `a` from `.env`, parse `--b`, which conflicts, and read the message.
//
test "conflict with an env value of an option without an environment variable" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "--a", "", .{
        .conflicts = &.{"b"},
    });
    _ = program.option(gpa, "--b", "", .{});
    _ = program.set_option_value_with_source(gpa, "a", .{ .boolean = true }, .env);
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--b"}));
    try expect_exit(
        &program,
        .conflicting_option,
        1,
        "error: environment variable 'undefined' cannot be used with option '--b'",
    );
}

//
// Goal: each declaration error leaves the commander.js message in `definition_error`, word for
// word as node gives it.
// Method: make each mistake and compare the message with node's.
//
test "declaration errors carry the commander.js messages" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var unnamed: Command = .{};
    defer unnamed.deinit(gpa);

    _ = unnamed.option(gpa, "-p, --port", "", .{});
    _ = unnamed.option(gpa, "-p, --print", "", .{});
    try testing.expectError(error.OptionFlagConflict, unnamed.check_definition());
    try testing.expectEqualStrings(
        "Cannot add option '-p, --print' due to conflicting flag '-p'\n" ++
            "-  already used by option '-p, --port'",
        unnamed.definition_error.?,
    );
    replace_command(gpa, &unnamed, .{});
    _ = unnamed.option(gpa, "-ws", "", .{});
    try testing.expectError(error.OptionShortFlagTooLong, unnamed.check_definition());
    try testing.expectEqualStrings(
        "option creation failed due to '-ws' in option flags '-ws'\n" ++
            "- a short flag is a single dash and a single character\n" ++
            "  - either use a single dash and a single character (for a short flag)\n" ++
            "  - or use a double dash for a long option (and can have two, like " ++
            "'--ws, --workspace')",
        unnamed.definition_error.?,
    );
    replace_command(gpa, &unnamed, .{});
    _ = unnamed.argument(gpa, "<a>", "desc", .{
        .default = .{
            .string = "x",
        },
    });
    try testing.expectError(error.ArgumentDefaultNeverUsed, unnamed.check_definition());
    try testing.expectEqualStrings(
        "a default value for a required argument is never used: 'a'",
        unnamed.definition_error.?,
    );
    replace_command(gpa, &unnamed, .{});
    _ = unnamed.argument(gpa, "<a...>", "", .{});
    _ = unnamed.argument(gpa, "<b>", "", .{});
    try testing.expectError(error.ArgumentVariadicNotLast, unnamed.check_definition());
    try testing.expectEqualStrings(
        "only the last argument can be variadic 'a'",
        unnamed.definition_error.?,
    );

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.name("prog");
    _ = program.option(gpa, "-p, --port", "", .{});
    _ = program.option(gpa, "-q, --quiet", "", .{});
    _ = program.option(gpa, "-p, --quiet", "", .{});
    try testing.expectError(error.OptionFlagConflict, program.check_definition());
    try testing.expectEqualStrings(
        "Cannot add option '-p, --quiet' to command 'prog' due to conflicting flag '--quiet'\n" ++
            "-  already used by option '-p, --port'",
        program.definition_error.?,
    );

    replace_command(gpa, &program, make_program(&test_output));
    const serve = program.command(gpa, "serve", .{});
    _ = serve.alias(gpa, "s");
    const other = try Command.create(gpa, "other");
    _ = other.aliases(gpa, &.{ "s", "o" });
    _ = program.add_command(gpa, other, .{});
    try testing.expectError(error.CommandNameConflict, program.check_definition());
    try testing.expectEqualStrings(
        "cannot add command 'other|s|o' as already have command 'serve|s'",
        program.definition_error.?,
    );

    replace_command(gpa, &program, make_program(&test_output));
    const aliased = program.command(gpa, "serve", .{});
    const start = program.command(gpa, "start", .{});
    _ = start.alias(gpa, "go");
    _ = aliased.alias(gpa, "go");
    try testing.expectError(error.CommandNameConflict, aliased.check_definition());
    try testing.expectEqualStrings(
        "cannot add alias 'go' to command 'serve' as already have command 'start|go'",
        aliased.definition_error.?,
    );
    const same = program.command(gpa, "same", .{}).alias(gpa, "same");
    try testing.expectError(error.CommandAliasSameAsName, same.check_definition());
    try testing.expectEqualStrings(
        "Command alias can't be the same as its name",
        same.definition_error.?,
    );

    replace_command(gpa, &program, make_program(&test_output));
    _ = program.add_command(gpa, try Command.create(gpa, ""), .{});
    try testing.expectError(error.CommandNameMissing, program.check_definition());
    try testing.expectEqualStrings(
        "Command passed to .addCommand() must have a name\n" ++
            "- specify the name in Command constructor or using .name()",
        program.definition_error.?,
    );
}

//
// Goal: an option factory error other than refused flags is returned as it is, with no message.
// Method: make options with a factory that fails to allocate.
//
test "create_option returns other factory errors unchanged" {
    const gpa = testing.allocator;
    var program: Command = .{
        .option_factory = .{
            .create_fn = failing_create_option,
        },
    };
    defer program.deinit(gpa);

    try testing.expectError(error.OutOfMemory, program.create_option(gpa, "-x", ""));
    try testing.expect(program.definition_error == null);
}

fn failing_create_option(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    flags: []const u8,
    description: []const u8,
) command_module.DefinitionError!*Option {
    _ = gpa;
    _ = context;
    _ = command;
    _ = flags;
    _ = description;
    return error.OutOfMemory;
}

//
// Goal: an empty heading or usage counts as none, as in commander.js: an empty options or
// commands group heading groups nothing, an empty subcommand heading lists it under
// "Commands:", and an empty usage gives the generated usage.
// Method: set each to an empty string and compare the help with what node prints.
//
test "empty headings and usage count as unset" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.name("prog");
    program.options_group_heading = "";
    program.commands_group_heading = "";
    const sub = program.command(gpa, "sub", .{});
    sub.help_group_heading = "";
    _ = program.option(gpa, "--x", "", .{});
    program.custom_usage = "";
    _ = program.enable_help_option(gpa, true);
    _ = program.enable_help_command(gpa, true);

    const help_text = try program.help_information(gpa, .{});
    defer gpa.free(help_text);

    try testing.expectEqualStrings(
        "Usage: prog [options] [command]\n\n" ++
            "Options:\n" ++
            "  --x\n" ++
            "  -h, --help      display help for command\n\n" ++
            "Commands:\n" ++
            "  sub\n" ++
            "  help [command]  display help for command\n",
        help_text,
    );

    program.options_group_heading = "Group:";
    const grouped = try Option.create(gpa, "--y", "");
    defer grouped.destroy(gpa);

    grouped.help_group_heading = "";
    program.__init_option_group(grouped);
    try testing.expectEqualStrings("Group:", grouped.help_group_heading.?);
    program.commands_group_heading = "Commands Group:";
    program.__init_command_group(sub);
    try testing.expectEqualStrings("Commands Group:", sub.help_group_heading.?);
}

//
// Goal: a short flag that is one non-ASCII character works alone and grouped with its value, as
// commander.js reads `-é` as one JavaScript character; a character beyond U+FFFF does not start
// a group.
// Method: declare `-é, --eacute <v>` and parse `-éx`, `-é y` and `-😀x`.
//
test "non-ASCII short flags" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-é, --eacute <v>", "", .{});
    try parse_user(gpa, &program, &.{"-éx"});
    try expect_string(&program, "eacute", "x");
    try parse_user(gpa, &program, &.{ "-é", "y" });
    try expect_string(&program, "eacute", "y");
    try testing.expect(program.__find_short_group_option("-é") == null);
    try testing.expect(program.__find_short_group_option("-😀x") == null);
    try testing.expect(program.__find_short_group_option("--x") == null);
    try testing.expect(program.__find_short_group_option("x-y") == null);
    try testing.expect(program.__find_short_group_option("-qx") == null);
    try testing.expect(program.__find_short_group_option("-éz").? == program.options.items[0]);
}

//
// Goal: the package's `program` works as a command, as commander.js exports one.
// Method: declare an option on `commander.program`, parse it, free it and put back an empty
// command for later tests.
//
test "the program singleton parses" {
    const gpa = testing.allocator;
    const root = @import("root.zig");
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    const program = &root.program;
    defer program.* = .{};
    defer program.deinit(gpa);

    program.output = test_output.configuration();
    _ = program.exit_override(null);
    _ = program.option(gpa, "--first", "", .{});
    try parse_user(gpa, program, &.{"--first"});
    try expect_boolean(program, "first", true);
}

//
// Calls `log_event` and removes another listener of the same event, for the test of removing a
// listener while its event is emitted.
//
const RemovingListener = struct {
    logged: LoggedListener,
    removed: command_module.EventListener,
};

fn log_and_remove(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    event_args: command_module.EventArgs,
) anyerror!void {
    const removing: *RemovingListener = @ptrCast(@alignCast(context.?));
    try log_event(gpa, &removing.logged, command, event_args);
    _ = command.off(gpa, "go", removing.removed);
}

//
// Calls `log_event`, then removes `moved` and adds `added` and `moved` again with `once`, so
// `moved` comes after another once listener of the same event while the emit still runs.
//
const ReaddingListener = struct {
    logged: LoggedListener,
    moved: command_module.EventListener,
    added: command_module.EventListener,
};

fn log_and_readd(
    gpa: Allocator,
    context: ?*anyopaque,
    command: *Command,
    event_args: command_module.EventArgs,
) anyerror!void {
    const readding: *ReaddingListener = @ptrCast(@alignCast(context.?));
    try log_event(gpa, &readding.logged, command, event_args);
    _ = command.off(gpa, "go", readding.moved);
    _ = command.once(gpa, "go", readding.added);
    _ = command.once(gpa, "go", readding.moved);
}

fn logged_listener(logged: *LoggedListener) command_module.EventListener {
    return .{
        .context = logged,
        .listener_fn = log_event,
    };
}

//
// Goal: the EventEmitter methods behave as in node: `once` runs once, `prepend_listener` runs
// first, `remove_listener` and `off` remove the latest copy, `remove_all_listeners` removes one
// event's or every listener, `event_listeners` lists them, and a listener removed during an emit
// still runs in that emit.
// Method: add listeners that log their labels, emit, and compare the logs.
//
test "EventEmitter methods" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var log: CallLog = .{};
    var first: LoggedListener = .{
        .log = &log,
        .label = "first",
    };
    var second: LoggedListener = .{
        .log = &log,
        .label = "second",
    };
    var once: LoggedListener = .{
        .log = &log,
        .label = "once",
    };
    _ = program.on(gpa, "go", logged_listener(&first));
    _ = program.once(gpa, "go", logged_listener(&once));
    _ = program.prepend_listener(gpa, "go", logged_listener(&second));
    _ = program.on(gpa, "other", logged_listener(&first));

    const listed = try program.event_listeners(gpa, "go");
    defer gpa.free(listed);

    try testing.expectEqual(@as(usize, 3), listed.len);
    try testing.expectEqual(@as(?*anyopaque, &second), listed[0].event_listener.context);

    try testing.expect(try program.emit(gpa, "go", .none));
    try testing.expect(try program.emit(gpa, "go", .none));
    const after_once = try log.joined(gpa);
    defer gpa.free(after_once);

    try testing.expectEqualStrings("second,first,once,second,first", after_once);
    try testing.expectEqual(@as(u32, 2), program.listener_count("go"));

    log.count = 0;
    _ = program.remove_listener(gpa, "go", logged_listener(&second));
    _ = program.remove_listener(gpa, "go", logged_listener(&second));
    _ = program.off(gpa, "missing", logged_listener(&first));
    _ = try program.emit(gpa, "go", .none);
    const after_remove = try log.joined(gpa);
    defer gpa.free(after_remove);

    try testing.expectEqualStrings("first", after_remove);

    //
    // A once listener removed with `off` before it runs does not run.
    //
    log.count = 0;
    _ = program.once(gpa, "go", logged_listener(&once));
    _ = program.off(gpa, "go", logged_listener(&once));
    _ = try program.emit(gpa, "go", .none);
    try testing.expectEqual(@as(usize, 1), log.count);

    //
    // A listener removed by an earlier listener of the same emit still runs in that emit, and
    // a once listener removed that way runs once.
    //
    log.count = 0;
    var remover: RemovingListener = .{
        .logged = .{
            .log = &log,
            .label = "remover",
        },
        .removed = logged_listener(&once),
    };
    _ = program.remove_all_listeners(gpa, "go");
    _ = program.on(gpa, "go", .{
        .context = &remover,
        .listener_fn = log_and_remove,
    });
    _ = program.once(gpa, "go", logged_listener(&once));
    _ = try program.emit(gpa, "go", .none);
    _ = try program.emit(gpa, "go", .none);
    const after_removing = try log.joined(gpa);
    defer gpa.free(after_removing);

    try testing.expectEqualStrings("remover,once,remover", after_removing);
    try testing.expectEqual(@as(u32, 1), program.listener_count("other"));

    //
    // A once listener moved behind another once listener during an emit is the one removed when
    // the emit reaches it, and the other runs in the next emit.
    //
    log.count = 0;
    var added: LoggedListener = .{
        .log = &log,
        .label = "added",
    };
    var readder: ReaddingListener = .{
        .logged = .{
            .log = &log,
            .label = "readder",
        },
        .moved = logged_listener(&once),
        .added = logged_listener(&added),
    };
    _ = program.remove_all_listeners(gpa, "go");
    _ = program.once(gpa, "go", .{
        .context = &readder,
        .listener_fn = log_and_readd,
    });
    _ = program.once(gpa, "go", logged_listener(&once));
    _ = try program.emit(gpa, "go", .none);
    _ = try program.emit(gpa, "go", .none);
    const after_readding = try log.joined(gpa);
    defer gpa.free(after_readding);

    try testing.expectEqualStrings("readder,once,added,once", after_readding);

    _ = program.remove_all_listeners(gpa, null);
    try testing.expectEqual(@as(usize, 0), program.listeners.items.len);
    try testing.expect(!try program.emit(gpa, "go", .none));
}

//
// Goal: listeners are told apart by function and context, and only those added with `on` match.
// Method: compare an added listener with itself, another context, another function and a
// listener commander.js adds itself.
//
test "is_same_listener compares function and context" {
    var first: u8 = 0;
    var second: u8 = 0;
    const listener: command_module.EventListener = .{
        .context = &first,
        .listener_fn = log_event,
    };
    try testing.expect(command_module.is_same_listener(.{ .event_listener = listener }, listener));
    try testing.expect(!command_module.is_same_listener(.{
        .event_listener = .{
            .context = &second,
            .listener_fn = log_event,
        },
    }, listener));
    try testing.expect(!command_module.is_same_listener(.{
        .event_listener = .{
            .context = &first,
            .listener_fn = record_event,
        },
    }, listener));
    try testing.expect(!command_module.is_same_listener(.{ .version_output = "1" }, listener));
}

//
// Goal: the small helpers report what commander.js tests: whether a string is set, and the
// names a command is known by.
// Method: check null, empty and set text, and a command with and without aliases.
//
test "is_text_set and known_names" {
    const gpa = testing.allocator;
    try testing.expect(!command_module.is_text_set(null));
    try testing.expect(!command_module.is_text_set(""));
    try testing.expect(command_module.is_text_set("x"));

    var named: Command = .{
        ._name = "serve",
    };
    defer named.deinit(gpa);

    const plain = try command_module.known_names(gpa, &named);
    defer gpa.free(plain);

    try testing.expectEqualStrings("serve", plain);
    _ = named.aliases(gpa, &.{ "s", "run" });
    const aliased = try command_module.known_names(gpa, &named);
    defer gpa.free(aliased);

    try testing.expectEqualStrings("serve|s|run", aliased);
}

//
// Goal: the deprecated `noHelp` setting hides a subcommand from help as `hidden` does, for
// `command` and `add_command`, as in commander.js command.help.test.js.
// Method: add a subcommand each way with `no_help` and check help leaves its name out.
//
test "no_help hides a subcommand" {
    const gpa = testing.allocator;
    var program: Command = .{
        ._name = "program",
    };
    defer program.deinit(gpa);

    _ = program.command(gpa, "covert", .{
        .no_help = true,
    });
    const added = try Command.create(gpa, "hush");
    _ = program.add_command(gpa, added, .{
        .no_help = true,
    });
    _ = program.command(gpa, "shown", .{});
    const information = try program.help_information(gpa, .{});
    defer gpa.free(information);

    try testing.expect(std.mem.indexOf(u8, information, "covert") == null);
    try testing.expect(std.mem.indexOf(u8, information, "hush") == null);
    try testing.expect(std.mem.indexOf(u8, information, "shown") != null);
}

//
// Returns "reformatted help" in place of the help text, as the callback in commander.js
// command.help.test.js does, and counts its calls in the `u32` the context points at.
//
fn replace_help_text(gpa: Allocator, context: ?*anyopaque, text: []const u8) anyerror![]u8 {
    const calls: *u32 = @ptrCast(@alignCast(context.?));
    calls.* += 1;
    try testing.expect(std.mem.startsWith(u8, text, "Usage: program"));
    return gpa.dupe(u8, "reformatted help");
}

//
// Goal: the deprecated callback forms of `outputHelp` and `help` write what the callback returns
// in place of the help, and `help(cb)` stops the parse with exit code 0, as in commander.js
// command.help.test.js.
// Method: call each with a callback that returns other text, and compare the output.
//
test "output_help_with_callback and help_with_callback" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var calls: u32 = 0;
    const callback: command_module.HelpCallback = .{
        .context = &calls,
        .callback_fn = replace_help_text,
    };
    try program.output_help_with_callback(gpa, callback);
    try testing.expectEqualStrings("reformatted help", test_output.out_text());
    try testing.expectEqual(@as(u32, 1), calls);

    test_output.out.clearRetainingCapacity();
    try testing.expectEqual(error.CommanderError, program.help_with_callback(gpa, callback));
    try expect_exit(&program, .help, 0, "(outputHelp)");
    try testing.expectEqualStrings("reformatted help", test_output.out_text());
    try testing.expectEqualStrings("", test_output.err_text());
    try testing.expectEqual(@as(u32, 2), calls);
}

//
// Goal: argument descriptions given the deprecated way, as the second parameter of
// commander.js `.description()`, show in help, also with an empty description, as in
// commander.js command.help.test.js.
// Method: set `args_description` and compare the help.
//
test "args_description describes arguments in help" {
    const gpa = testing.allocator;
    var program: Command = .{
        ._name = "program",
        ._description = "",
        .args_description = &.{
            .{
                .name = "file",
                .description = "input source",
            },
        },
    };
    defer program.deinit(gpa);

    _ = program.arguments(gpa, "<file>");
    _ = program.enable_help_option(gpa, false);
    const information = try program.help_information(gpa, .{});
    defer gpa.free(information);

    try testing.expectEqualStrings(
        \\Usage: program <file>
        \\
        \\Arguments:
        \\  file  input source
        \\
    , information);
}

//
// Goal: the deprecated `_args` returns the registered arguments, as commander.js keeps `_args`
// as the old name of `registeredArguments`.
// Method: register two arguments and compare.
//
test "_args returns the registered arguments" {
    const gpa = testing.allocator;
    var program: Command = .{
        ._name = "program",
    };
    defer program.deinit(gpa);

    try testing.expectEqual(@as(usize, 0), program._args().len);
    _ = program.arguments(gpa, "<source> [destination]");
    const registered = program._args();
    try testing.expectEqual(@as(usize, 2), registered.len);
    try testing.expectEqual(program.registered_arguments.items[0], registered[0]);
    try testing.expectEqualStrings("destination", registered[1].name);
}

//
// Goal: `add_help_command` takes the deprecated boolean and name forms as commander.js
// `.addHelpCommand()` does, as in commander.js command.helpCommand.test.js.
// Method: add the help command each way and check the help.
//
test "add_help_command deprecated forms" {
    const gpa = testing.allocator;

    var turned_on: Command = .{
        ._name = "program",
    };
    defer turned_on.deinit(gpa);

    _ = turned_on.add_help_command(gpa, .{
        .enable = true,
    });
    const on_information = try turned_on.help_information(gpa, .{});
    defer gpa.free(on_information);

    try testing.expect(std.mem.indexOf(u8, on_information, "help [command]") != null);

    var turned_off: Command = .{
        ._name = "program",
    };
    defer turned_off.deinit(gpa);

    _ = turned_off.add_help_command(gpa, .{
        .enable = false,
    });
    _ = turned_off.command(gpa, "foo", .{});
    const off_information = try turned_off.help_information(gpa, .{});
    defer gpa.free(off_information);

    try testing.expect(std.mem.indexOf(u8, off_information, "help [command]") == null);

    var custom: Command = .{
        ._name = "program",
    };
    defer custom.deinit(gpa);

    _ = custom.add_help_command(gpa, .{
        .settings = .{
            .name_and_args = "myHelp",
            .description = "help description",
        },
    });
    const custom_information = try custom.help_information(gpa, .{});
    defer gpa.free(custom_information);

    try testing.expectEqualStrings(
        \\Usage: program [options]
        \\
        \\Options:
        \\  -h, --help  display help for command
        \\
        \\Commands:
        \\  myHelp      help description
        \\
    , custom_information);

    var default_settings: Command = .{
        ._name = "program",
    };
    defer default_settings.deinit(gpa);

    _ = default_settings.add_help_command(gpa, .{
        .settings = .{},
    });
    const default_information = try default_settings.help_information(gpa, .{});
    defer gpa.free(default_information);

    try testing.expect(std.mem.indexOf(u8, default_information, "help [command]") != null);
}

//
// Goal: a command the program made becomes the help command, is listed under the commands group
// and shows help for the command it names, as commander.js `.addHelpCommand(cmd)` does.
// Method: add a command named `assist` as the help command and parse `assist sub`.
//
test "add_help_command with a command" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    program.commands_group_heading = "Things:";
    _ = program.command(gpa, "sub", .{});
    const assist = try Command.create(gpa, "assist");
    _ = assist.description("show assistance");
    _ = program.add_help_command(gpa, .{
        .command = assist,
    });
    try testing.expectEqual(assist, (try program.__get_help_command(gpa)).?);
    try testing.expectEqualStrings("Things:", assist.help_group_heading.?);

    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{ "assist", "sub" }));
    try expect_exit(&program, .help, 0, "(outputHelp)");
    try testing.expect(std.mem.startsWith(u8, test_output.out_text(), "Usage: program sub"));
}

//
// Goal: an option the program made becomes the help option: its flags show help, a hidden one is
// left out of help, and it keeps its own group, as in commander.js command.addHelpOption.test.js
// and helpGroup.test.js.
// Method: add the help option, parse its flags and check the help.
//
test "add_help_option" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    const custom_help = try Option.create(gpa, "-c,--custom-help", "");
    _ = program.add_help_option(gpa, custom_help);
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"-c"}));
    try expect_exit(&program, .help_displayed, 0, "(outputHelp)");
    try testing.expectError(error.CommanderError, parse_user(gpa, &program, &.{"--custom-help"}));
    try expect_exit(&program, .help_displayed, 0, "(outputHelp)");

    var hidden_help: Command = .{
        ._name = "program",
    };
    defer hidden_help.deinit(gpa);

    const hidden_option = try Option.create(gpa, "-c,--custom-help", "help help help");
    _ = hidden_option.hide_help(true);
    _ = hidden_help.add_help_option(gpa, hidden_option);
    const hidden_information = try hidden_help.help_information(gpa, .{});
    defer gpa.free(hidden_information);

    try testing.expect(std.mem.indexOf(u8, hidden_information, "help") == null);

    var grouped: Command = .{
        ._name = "program",
    };
    defer grouped.deinit(gpa);

    _ = grouped.option(gpa, "-h, --host <host>", "", .{});
    const grouped_option = try Option.create(gpa, "-h, --help", "display help");
    _ = grouped_option.help_group("Information:");
    _ = grouped.add_help_option(gpa, grouped_option);
    const grouped_information = try grouped.help_information(gpa, .{});
    defer gpa.free(grouped_information);

    try testing.expect(std.mem.indexOf(u8, grouped_information, "Information:\n  --help") != null);
}

//
// Goal: a refused declaration writes `Error: <message>` to the command's error output, the line
// node writes for the `Error` commander.js throws, as well as storing the message.
// Method: declare a flag twice and compare the error output with what node prints.
//
test "a refused declaration writes its message to the error output" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.option(gpa, "-p, --port <n>", "", .{}).option(gpa, "-p, --pizza", "", .{});
    try testing.expectError(error.OptionFlagConflict, program.check_definition());
    const message = "Cannot add option '-p, --pizza' to command 'program' due to conflicting " ++
        "flag '-p'\n-  already used by option '-p, --port <n>'";
    try testing.expectEqualStrings(message, program.definition_error.?);
    try testing.expectEqualStrings("Error: " ++ message ++ "\n", test_output.err_text());

    test_output.err.clearRetainingCapacity();
    try testing.expectError(error.OptionShortFlagTooLong, program.create_option(gpa, "-ab", ""));
    try testing.expect(std.mem.startsWith(u8, test_output.err_text(), "Error: option creation"));
}

//
// Goal: a refused declaration whose error output fails records `error.WriteFailed`, so the
// failure to report it is not hidden.
// Method: give the command an error output with no room and declare an alias equal to the name.
//
test "a refused declaration reports a failed write" {
    const gpa = testing.allocator;
    var full_buffer: [0]u8 = undefined;
    var full_writer: std.Io.Writer = .fixed(&full_buffer);
    var program: Command = .{
        ._name = "program",
        .output = .{
            .err = &full_writer,
        },
    };
    defer program.deinit(gpa);

    _ = program.alias(gpa, "program");
    try testing.expectError(error.WriteFailed, program.check_definition());
    try testing.expectEqualStrings(
        "Command alias can't be the same as its name",
        program.definition_error.?,
    );
}

fn noop_hook(
    gpa: Allocator,
    context: ?*anyopaque,
    this_command: *Command,
    action_command: *Command,
) anyerror!void {
    _ = gpa;
    _ = context;
    _ = this_command;
    _ = action_command;
}

//
// Goal: every declaration method returns its receiver, so calls chain as they do in
// commander.js, and `command` returns the new subcommand.
// Method: declare a program in one chain and a subcommand in another, then read back what each
// call set.
//
test "declaration methods chain" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program: Command = .{};
    defer program.deinit(gpa);

    var recorder: EventRecorder = .{};
    const chained = program.name("pizza")
        .configure_output(test_output.configuration())
        .exit_override(null)
        .description("An application for pizza ordering")
        .summary("order pizza")
        .usage("[pizza options]")
        .version(gpa, "0.0.1", .{})
        .option(gpa, "-p, --peppers", "Add peppers", .{})
        .required_option(gpa, "-c, --cheese <type>", "Add the specified type of cheese", .{})
        .add_option(gpa, try Option.create(gpa, "-s, --size <size>", "Pizza size"))
        .argument(gpa, "<base>", "pizza base", .{})
        .arguments(gpa, "[extras...]")
        .help_group("Pizza:")
        .options_group("Options:")
        .commands_group("Commands:")
        .allow_unknown_option(true)
        .allow_excess_arguments(true)
        .combine_flag_and_optional_value(false)
        .enable_positional_options(true)
        .show_help_after_error(.help)
        .show_suggestion_after_error(false)
        .configure_help(.{
            .sort_options = true,
        })
        .hook(gpa, .pre_action, .{
            .hook_fn = noop_hook,
        })
        .action(.{
            .action_fn = noop_action,
        })
        .on(gpa, "custom", event_listener(&recorder))
        .once(gpa, "custom", event_listener(&recorder))
        .prepend_listener(gpa, "custom", event_listener(&recorder))
        .remove_listener(gpa, "custom", event_listener(&recorder))
        .off(gpa, "custom", event_listener(&recorder))
        .remove_all_listeners(gpa, "custom")
        .add_help_text(gpa, .after, .{
            .text = "after",
        })
        .help_option(gpa, .{
            .flags = "-H, --HELP",
        })
        .enable_help_option(gpa, true)
        .add_help_option(gpa, try Option.create(gpa, "-?, --assist", "assist"))
        .help_command(gpa, .{})
        .enable_help_command(gpa, true)
        .add_help_command(gpa, .{
            .enable = true,
        })
        .add_help_command(gpa, .{
            .settings = .{},
        })
        .add_help_command(gpa, .{
            .command = try Command.create(gpa, "assist"),
        })
        .set_option_value(gpa, "peppers", .{
            .boolean = true,
        })
        .set_option_value_with_source(gpa, "size", .{
            .string = "large",
        }, .config)
        .add_command(gpa, try Command.create(gpa, "added"), .{});
    try testing.expectEqual(&program, chained);
    try program.check_definition();

    try testing.expectEqualStrings("pizza", program.get_name());
    try testing.expectEqualStrings("An application for pizza ordering", program.get_description());
    try testing.expectEqualStrings("order pizza", program.get_summary());
    const usage_text = try program.get_usage(gpa);
    defer gpa.free(usage_text);

    try testing.expectEqualStrings("[pizza options]", usage_text);
    try testing.expectEqualStrings("0.0.1", program.get_version().?);
    try testing.expectEqual(@as(usize, 4), program.options.items.len);
    try testing.expect(program.options.items[2].mandatory);
    try testing.expectEqual(@as(usize, 2), program.registered_arguments.items.len);
    try testing.expectEqualStrings("Pizza:", program.get_help_group());
    try testing.expectEqualStrings("Options:", program.get_options_group());
    try testing.expectEqualStrings("Commands:", program.get_commands_group());
    try testing.expect(program._allow_unknown_option);
    try testing.expect(program._allow_excess_arguments);
    try testing.expect(!program._combine_flag_and_optional_value);
    try testing.expect(program._enable_positional_options);
    try testing.expect(program._show_help_after_error == .help);
    try testing.expect(!program._show_suggestion_after_error);
    try testing.expect(program.get_configure_help().sort_options);
    try testing.expectEqual(&test_output.out.writer, program.get_configure_output().out.?);
    try testing.expectEqual(@as(usize, 1), program.hooks.items.len);
    try testing.expect(program.action_handler != null);
    try testing.expectEqual(@as(u32, 0), program.listener_count("custom"));
    try testing.expectEqual(@as(u32, 1), program.listener_count("afterHelp"));
    try testing.expectEqualStrings("assist", program.help_command_instance.?.get_name());
    try testing.expectEqualStrings("--assist", program.help_option_state.made.long.?);
    try testing.expectEqual(true, program.get_option_value("peppers").?.boolean);
    const size_source = program.get_option_value_source("size").?;
    try testing.expectEqual(value_module.ValueSource.config, size_source);
    try testing.expectEqualStrings("added", program.commands.items[0].get_name());

    const serve = program.command(gpa, "serve <port>", .{});
    const serve_chained = serve.alias(gpa, "s")
        .aliases(gpa, &.{ "run", "start" })
        .pass_through_options(gpa, false)
        .pass_through_options(gpa, true)
        .copy_inherited_settings(&program)
        .name_from_filename("/usr/bin/serve-it.exe");
    try testing.expectEqual(serve, serve_chained);
    try program.check_definition();
    try testing.expectEqual(&program, serve.parent.?);
    try testing.expectEqualStrings("serve-it", serve.get_name());
    try testing.expectEqualStrings("s", serve.get_alias().?);
    try testing.expectEqual(@as(usize, 3), serve.get_aliases().len);
    try testing.expect(serve._pass_through_options);
    try testing.expectEqual(@as(usize, 1), serve.registered_arguments.items.len);
}

//
// Goal: the getters of an undeclared command return what commander.js returns for one: empty
// headings, no alias, no version and the generated usage.
// Method: read each getter of a new command.
//
test "getters of an undeclared command" {
    const gpa = testing.allocator;
    var program: Command = .{};
    defer program.deinit(gpa);

    try testing.expectEqualStrings("", program.get_name());
    try testing.expectEqualStrings("", program.get_description());
    try testing.expectEqualStrings("", program.get_summary());
    try testing.expectEqualStrings("", program.get_help_group());
    try testing.expectEqualStrings("", program.get_options_group());
    try testing.expectEqualStrings("", program.get_commands_group());
    try testing.expect(program.get_alias() == null);
    try testing.expectEqual(@as(usize, 0), program.get_aliases().len);
    try testing.expect(program.get_version() == null);
    const usage_text = try program.get_usage(gpa);
    defer gpa.free(usage_text);

    try testing.expectEqualStrings("[options]", usage_text);
}

//
// Calls every declaration method of `command`, which has a recorded error, and fails the test
// unless each returns `command`, or `inert_command` for `command`. Objects passed to the add
// methods are made here; the methods free them.
//
fn call_every_declaration_method(gpa: Allocator, command: *Command, source: *const Command) !void {
    var recorder: EventRecorder = .{};
    const listener = event_listener(&recorder);
    try testing.expect(command.first_error != null);
    try testing.expectEqual(command, command.copy_inherited_settings(source));
    try testing.expectEqual(command_module.inert_command, command.command(gpa, "serve", .{}));
    try testing.expectEqual(command, command.add_command(gpa, try Command.create(gpa, "x"), .{}));
    try testing.expectEqual(command, command.pass_through_options(gpa, true));
    try testing.expectEqual(command, command.argument(gpa, "<file>", "", .{}));
    try testing.expectEqual(command, command.arguments(gpa, "<a> <b>"));
    const new_argument = try Argument.create(gpa, "<c>", "");
    try testing.expectEqual(command, command.add_argument(gpa, new_argument));
    try testing.expectEqual(command, command.enable_help_command(gpa, true));
    try testing.expectEqual(command, command.help_command(gpa, .{}));
    try testing.expectEqual(command, command.add_help_command(gpa, .{
        .enable = true,
    }));
    try testing.expectEqual(command, command.add_help_command(gpa, .{
        .settings = .{},
    }));
    try testing.expectEqual(command, command.add_help_command(gpa, .{
        .command = try Command.create(gpa, "assist"),
    }));
    try testing.expectEqual(command, command.hook(gpa, .pre_action, .{
        .hook_fn = noop_hook,
    }));
    try testing.expectEqual(command, command.action(.{
        .action_fn = noop_action,
    }));
    try testing.expectEqual(command, command.exit_override(null));
    try testing.expectEqual(command, command.option(gpa, "-d", "", .{}));
    try testing.expectEqual(command, command.required_option(gpa, "-r <x>", "", .{}));
    try testing.expectEqual(command, command.add_option(gpa, try Option.create(gpa, "-e", "")));
    try testing.expectEqual(command, command.on(gpa, "event", listener));
    try testing.expectEqual(command, command.once(gpa, "event", listener));
    try testing.expectEqual(command, command.prepend_listener(gpa, "event", listener));
    try testing.expectEqual(command, command.remove_listener(gpa, "event", listener));
    try testing.expectEqual(command, command.off(gpa, "event", listener));
    try testing.expectEqual(command, command.remove_all_listeners(gpa, null));
    try testing.expectEqual(command, command.version(gpa, "1.0.0", .{}));
    try testing.expectEqual(command, command.name("other"));
    try testing.expectEqual(command, command.description("other"));
    try testing.expectEqual(command, command.summary("other"));
    try testing.expectEqual(command, command.alias(gpa, "o"));
    try testing.expectEqual(command, command.aliases(gpa, &.{ "p", "q" }));
    try testing.expectEqual(command, command.usage("other"));
    try testing.expectEqual(command, command.help_group("Other:"));
    try testing.expectEqual(command, command.commands_group("Other:"));
    try testing.expectEqual(command, command.options_group("Other:"));
    try testing.expectEqual(command, command.allow_unknown_option(true));
    try testing.expectEqual(command, command.allow_excess_arguments(true));
    try testing.expectEqual(command, command.combine_flag_and_optional_value(false));
    try testing.expectEqual(command, command.enable_positional_options(true));
    try testing.expectEqual(command, command.show_help_after_error(.help));
    try testing.expectEqual(command, command.show_suggestion_after_error(false));
    try testing.expectEqual(command, command.configure_help(.{
        .sort_options = true,
    }));
    try testing.expectEqual(command, command.configure_output(.{}));
    try testing.expectEqual(command, command.name_from_filename("/bin/other"));
    try testing.expectEqual(command, command.add_help_text(gpa, .after, .{
        .text = "after",
    }));
    try testing.expectEqual(command, command.help_option(gpa, .{}));
    const help_option = try Option.create(gpa, "-?", "");
    try testing.expectEqual(command, command.add_help_option(gpa, help_option));
    try testing.expectEqual(command, command.enable_help_option(gpa, false));
    try testing.expectEqual(command, command.set_option_value(gpa, "key", .{
        .boolean = true,
    }));
    try testing.expectEqual(command, command.set_option_value_with_source(gpa, "key", .{
        .boolean = true,
    }, .config));
}

//
// Goal: once a command has a recorded error every declaration method returns at once without
// changing it, and objects given to the add methods are freed, as the API list promises.
// Method: record an error on a program, call every declaration method and check that nothing
// changed and nothing leaked; then do the same on `inert_command`, which lives in read-only
// memory, so a write would crash the test.
//
test "a recorded error makes every declaration method do nothing" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var source = make_program(&test_output);
    defer source.deinit(gpa);

    _ = program.alias(gpa, "program");
    const recorded: ?DefinitionError = error.CommandAliasSameAsName;
    try testing.expectEqual(recorded, program.first_error);
    const listener_count = program.listeners.items.len;
    try call_every_declaration_method(gpa, &program, &source);
    try testing.expectEqualStrings("program", program.get_name());
    try testing.expectEqualStrings("", program.get_description());
    try testing.expectEqual(@as(usize, 0), program.options.items.len);
    try testing.expectEqual(@as(usize, 0), program.commands.items.len);
    try testing.expectEqual(@as(usize, 0), program.registered_arguments.items.len);
    try testing.expectEqual(@as(usize, 0), program.hooks.items.len);
    try testing.expectEqual(@as(usize, 0), program.get_aliases().len);
    try testing.expectEqual(listener_count, program.listeners.items.len);
    try testing.expect(program.action_handler == null);
    try testing.expect(program.help_option_state == .lazy);
    try testing.expect(program.option_values.count() == 0);
    try testing.expectError(error.CommandAliasSameAsName, program.check_definition());

    const inert = command_module.inert_command;
    try call_every_declaration_method(gpa, inert, &source);
    try testing.expectError(error.CommandNotCreated, inert.check_definition());
    try testing.expectEqualStrings("", inert.get_name());
}

//
// Goal: when `command` cannot make the subcommand, it records the error on the parent and
// returns `inert_command`, so the rest of the chain does nothing; `parse` then returns the
// error before it reads the command line.
// Method: make the first allocation fail, chain declarations onto the returned command, and
// parse.
//
test "command returns the inert command when it cannot make the subcommand" {
    var test_output: TestOutput = .init(testing.allocator);
    defer test_output.deinit();

    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{
        .fail_index = 0,
    });
    const gpa = failing.allocator();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    const serve = program.command(gpa, "serve", .{})
        .option(gpa, "-p, --port <number>", "port", .{})
        .action(.{
            .action_fn = noop_action,
        });
    try testing.expectEqual(command_module.inert_command, serve);
    try testing.expectEqual(@as(?DefinitionError, error.OutOfMemory), program.first_error);
    try testing.expectEqual(@as(usize, 0), program.commands.items.len);
    try testing.expectError(error.OutOfMemory, program.check_definition());
    try testing.expectError(error.OutOfMemory, parse_user(gpa, &program, &.{"serve"}));
    try testing.expect(program.exit_error == null);
    try testing.expectEqualStrings("", test_output.out_text());
    try testing.expectEqualStrings("", test_output.err_text());
}

//
// Goal: `parse` returns the first recorded error and parses nothing, so an action never runs
// for a declaration that failed, and returns the command when the declaration is sound.
// Method: record an error on a subcommand of a program with an action, and parse; then parse a
// sound program and compare the result with it.
//
test "parse returns the first recorded error before parsing" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var log: CallLog = .{};
    _ = program.action(.{
        .context = &log,
        .action_fn = record_action,
    }).command(gpa, "serve", .{}).alias(gpa, "serve").alias(gpa, "s");
    try testing.expectError(error.CommandAliasSameAsName, parse_user(gpa, &program, &.{}));
    try testing.expectEqual(@as(usize, 0), log.count);
    try testing.expectEqual(@as(usize, 0), program.raw_args.items.len);

    var sound = make_program(&test_output);
    defer sound.deinit(gpa);

    const parsed = try sound.parse(gpa, &.{}, .{
        .from = .user,
    });
    try testing.expectEqual(&sound, parsed);
}

//
// Goal: `check_definition` finds an error recorded on an option already added, on a help
// option, on a subcommand or on a help command, and returns the first in that order.
// Method: record errors in each place, on programs of their own and then together.
//
test "check_definition searches the whole command tree" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{
        .fail_index = 0,
    });
    const failing_gpa = failing.allocator();

    var with_option = make_program(&test_output);
    defer with_option.deinit(gpa);

    _ = with_option.option(gpa, "--pay", "", .{});
    _ = with_option.options.items[0].conflicts(failing_gpa, &.{"free"});
    try testing.expectError(error.OutOfMemory, with_option.check_definition());
    try testing.expect(with_option.first_error == null);

    var with_help_option = make_program(&test_output);
    defer with_help_option.deinit(gpa);

    const help_option = try Option.create(gpa, "-?, --assist", "");
    _ = with_help_option.add_help_option(gpa, help_option.conflicts(failing_gpa, &.{"x"}));
    try testing.expectError(error.OutOfMemory, with_help_option.check_definition());

    var with_help_command = make_program(&test_output);
    defer with_help_command.deinit(gpa);

    const assist = try Command.create(gpa, "assist");
    _ = with_help_command.add_help_command(gpa, .{
        .command = assist.alias(gpa, "assist"),
    });
    try testing.expectError(error.CommandAliasSameAsName, with_help_command.check_definition());

    var with_everything = make_program(&test_output);
    defer with_everything.deinit(gpa);

    _ = with_everything.command(gpa, "serve", .{}).alias(gpa, "serve");
    _ = with_everything.option(gpa, "--pay", "", .{});
    try testing.expectError(error.CommandAliasSameAsName, with_everything.check_definition());
    _ = with_everything.options.items[0].implies(failing_gpa, &.{
        .{
            .name = "receipt",
            .value = .{
                .boolean = true,
            },
        },
    });
    try testing.expectError(error.OutOfMemory, with_everything.check_definition());
}

//
// Goal: `add_option` refuses an option with a recorded error, records it and frees the option,
// and `option` records the error and frees the option it made when an allocation fails.
// Method: add an option whose `conflicts` failed, and declare an option with implied values
// while an allocation fails; the test allocator fails the test on a leak.
//
test "add_option refuses an option with a recorded error" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{
        .fail_index = 0,
    });
    const failing_gpa = failing.allocator();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    const refused = try Option.create(gpa, "--pay", "");
    _ = program.add_option(gpa, refused.conflicts(failing_gpa, &.{"free"}));
    try testing.expectError(error.OutOfMemory, program.check_definition());
    try testing.expectEqual(@as(usize, 0), program.options.items.len);

    var declaring = make_program(&test_output);
    defer declaring.deinit(gpa);

    var implies_failing: std.testing.FailingAllocator = .init(testing.allocator, .{
        .fail_index = 2,
    });
    _ = declaring.option(implies_failing.allocator(), "--free-drink", "", .{
        .implies = &.{
            .{
                .name = "drink",
                .value = .{
                    .string = "small",
                },
            },
        },
    });
    try testing.expectError(error.OutOfMemory, declaring.check_definition());
    try testing.expectEqual(@as(usize, 0), declaring.options.items.len);
}

//
// Declares a program with every declaration method that allocates, in chains, then checks the
// declaration, for the allocation failure test.
//
fn declare_in_chains(gpa: Allocator) !void {
    var test_output: TestOutput = .init(testing.allocator);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    var recorder: EventRecorder = .{};
    _ = program.version(gpa, "1.0.0", .{})
        .option(gpa, "-p, --port <number>", "port", .{
            .default = .{
                .string = "80",
            },
            .conflicts = &.{"socket"},
        })
        .add_option(gpa, try Option.create(gpa, "--socket <path>", "socket"))
        .argument(gpa, "<file>", "file", .{})
        .add_argument(gpa, try Argument.create(gpa, "[more...]", "more"))
        .hook(gpa, .pre_action, .{
            .hook_fn = noop_hook,
        })
        .on(gpa, "custom", event_listener(&recorder))
        .once(gpa, "custom", event_listener(&recorder))
        .prepend_listener(gpa, "custom", event_listener(&recorder))
        .add_help_text(gpa, .after, .{
            .text = "after",
        })
        .help_option(gpa, .{})
        .add_help_option(gpa, try Option.create(gpa, "-?, --assist", ""))
        .help_command(gpa, .{})
        .add_help_command(gpa, .{
            .command = try Command.create(gpa, "assist"),
        })
        .set_option_value(gpa, "port", .{
            .string = "90",
        })
        .set_option_value_with_source(gpa, "socket", .{
            .string = "/run/socket",
        }, .config)
        .add_command(gpa, try Command.create(gpa, "added"), .{});
    _ = program.command(gpa, "serve <port>", .{})
        .alias(gpa, "s")
        .aliases(gpa, &.{"run"})
        .arguments(gpa, "[rest...]");
    try program.check_definition();

    var other: Command = .{};
    defer other.deinit(gpa);

    _ = other.prepend_listener(gpa, "custom", event_listener(&recorder))
        .commands_group("Commands:")
        .enable_help_command(gpa, true)
        .options_group("Options:")
        .enable_help_option(gpa, true);
    try other.check_definition();
}

//
// Goal: a failed allocation anywhere in a chain of declarations is recorded, `check_definition`
// returns it, and nothing leaks, including the objects passed to the add methods.
// Method: make each allocation fail in turn; the checker fails on any leak.
//
test "declaration chains free everything when an allocation fails" {
    try testing.checkAllAllocationFailures(testing.allocator, declare_in_chains, .{});
}

//
// Goal: `add_argument` records why it refused an argument and frees it, so the caller, which
// gave up ownership, leaks nothing.
// Method: add a variadic argument, then add another argument after it; the test allocator
// fails the test on a leak.
//
test "add_argument frees a refused argument" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program = make_program(&test_output);
    defer program.deinit(gpa);

    _ = program.add_argument(gpa, try Argument.create(gpa, "<files...>", ""))
        .add_argument(gpa, try Argument.create(gpa, "[more]", ""));
    try testing.expectError(error.ArgumentVariadicNotLast, program.check_definition());
    try testing.expectEqual(@as(usize, 1), program.registered_arguments.items.len);
}
