//
// Tests for help.zig: the layout of help, the lists it shows, the descriptions of options and
// arguments, sorting, groups, global options, styling, wrapping, and replacing each `Help`
// function. Cases follow the commander.js help tests (help.*.test.js) so the port lays help out
// the same way and lets each method be replaced the same way.
//

const std = @import("std");
const arg_parser_module = @import("arg_parser.zig");
const argument_module = @import("argument.zig");
const command_module = @import("command.zig");
const help_module = @import("help.zig");
const option_module = @import("option.zig");

const Allocator = std.mem.Allocator;
const Argument = argument_module.Argument;
const Command = command_module.Command;
const Help = help_module.Help;
const Option = option_module.Option;
const testing = std.testing;

//
// Writers for a command under test, so help output can be read back.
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
};

//
// Formats the help of `command` with its `create_help` at width 80, as commander.js does when
// the output has no width, and returns it owned by the caller.
//
fn format_at_80(gpa: Allocator, command: *Command) ![]u8 {
    var helper = command.create_help();
    helper.prepare_context(&helper, .{});
    return helper.format_help(gpa, &helper, command);
}

//
// Formats the help of `command` at width 80 and compares it with `expected`.
//
fn expect_help(gpa: Allocator, command: *Command, expected: []const u8) !void {
    const text = try format_at_80(gpa, command);
    defer gpa.free(text);

    try testing.expectEqualStrings(expected, text);
}

//
// Fails the test unless the help of `command` contains `fragment`.
//
fn expect_help_contains(gpa: Allocator, command: *Command, fragment: []const u8) !void {
    const text = try format_at_80(gpa, command);
    defer gpa.free(text);

    if (std.mem.indexOf(u8, text, fragment) == null) {
        std.debug.print("\nhelp:\n{s}\nmissing:\n{s}\n", .{ text, fragment });
        return error.TestExpectedFragment;
    }
}

//
// Returns the names of the options `visible_options` lists for `command`, joined with commas.
//
fn visible_option_names(gpa: Allocator, command: *Command) anyerror![]u8 {
    const helper = command.create_help();
    var visible = try helper.visible_options(gpa, &helper, command);
    defer visible.deinit(gpa);

    var names: std.ArrayList([]const u8) = .empty;
    defer names.deinit(gpa);

    for (visible.items.items) |option| {
        try names.append(gpa, option.name());
    }
    return std.mem.join(gpa, ",", names.items);
}

//
// Returns the names of the subcommands `visible_commands` lists for `command`, joined with commas.
//
fn visible_command_names(gpa: Allocator, command: *Command) anyerror![]u8 {
    const helper = command.create_help();
    var visible = try helper.visible_commands(gpa, &helper, command);
    defer visible.deinit(gpa);

    var names: std.ArrayList([]const u8) = .empty;
    defer names.deinit(gpa);

    for (visible.items) |subcommand| {
        try names.append(gpa, subcommand.get_name());
    }
    return std.mem.join(gpa, ",", names.items);
}

//
// Fails unless the names `list_names` returns for `command` are `expected`.
//
fn expect_names(
    gpa: Allocator,
    comptime list_names: fn (Allocator, *Command) anyerror![]u8,
    command: *Command,
    expected: []const u8,
) !void {
    const names = try list_names(gpa, command);
    defer gpa.free(names);

    try testing.expectEqualStrings(expected, names);
}

//
// Returns the names of the options `visible_global_options` lists for `command`.
//
fn visible_global_option_names(gpa: Allocator, command: *Command) anyerror![]u8 {
    const helper = command.create_help();
    var visible = try helper.visible_global_options(gpa, &helper, command);
    defer visible.deinit(gpa);

    var names: std.ArrayList([]const u8) = .empty;
    defer names.deinit(gpa);

    for (visible.items) |option| {
        try names.append(gpa, option.name());
    }
    return std.mem.join(gpa, ",", names.items);
}

//
// Goal: a program with a description, arguments, options and subcommands is laid out exactly as
// commander.js lays it out.
// Method: build such a program and compare the whole help text.
//
test "full help layout" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program: Command = .{
        ._name = "pizza",
        ._description = "An application for pizza ordering",
        .output = test_output.configuration(),
    };
    defer program.deinit(gpa);

    _ = program.argument(gpa, "<size>", "pizza size", .{
        .choices = &.{ "small", "large" },
    });
    _ = program.argument(gpa, "[count]", "how many", .{
        .default = .{ .integer = 1 },
        .default_description = "one pizza",
        .parser = arg_parser_module.integer,
    });
    _ = program.option(gpa, "-p, --peppers", "Add peppers", .{});
    _ = program.option(gpa, "-c, --cheese <type>", "Add the specified type of cheese", .{
        .default = .{ .string = "marble" },
    });
    _ = program.option(gpa, "-C, --no-cheese", "You do not want any cheese", .{});
    _ = program.option(gpa, "-s, --secret", "hidden", .{
        .hidden = true,
    });
    const order = program.command(gpa, "order [items...]", .{});
    _ = order.summary("place an order");
    _ = order.description("place an order for delivery");
    _ = order.option(gpa, "--fast", "", .{});
    _ = order.alias(gpa, "o");

    try expect_help(gpa, &program,
        \\Usage: pizza [options] [command] <size> [count]
        \\
        \\An application for pizza ordering
        \\
        \\Arguments:
        \\  size                          pizza size (choices: "small", "large")
        \\  count                         how many (default: one pizza)
        \\
        \\Options:
        \\  -p, --peppers                 Add peppers
        \\  -c, --cheese <type>           Add the specified type of cheese (default:
        \\                                "marble")
        \\  -C, --no-cheese               You do not want any cheese
        \\  -h, --help                    display help for command
        \\
        \\Commands:
        \\  order|o [options] [items...]  place an order
        \\  help [command]                display help for command
        \\
    );
}

//
// Goal: sorting lists subcommands and options alphabetically, options by short flag or long flag.
// Method: add them out of order and turn sorting on.
//
test "sorted subcommands and options" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program: Command = .{
        ._name = "test",
        .output = test_output.configuration(),
    };
    defer program.deinit(gpa);

    program.help_configuration.sort_subcommands = true;
    program.help_configuration.sort_options = true;
    _ = program.command(gpa, "zebra", .{});
    _ = program.command(gpa, "Apple", .{});
    _ = program.command(gpa, "apple", .{});
    _ = program.option(gpa, "--zeta", "", .{});
    _ = program.option(gpa, "-b, --beta", "", .{});
    _ = program.option(gpa, "--alpha", "", .{});

    try expect_help(gpa, &program,
        \\Usage: test [options] [command]
        \\
        \\Options:
        \\  --alpha
        \\  -b, --beta
        \\  -h, --help      display help for command
        \\  --zeta
        \\
        \\Commands:
        \\  apple
        \\  Apple
        \\  help [command]  display help for command
        \\  zebra
        \\
    );
}

//
// Goal: `compare_locale` orders words ignoring case first, lower case before upper case.
// Method: compare pairs of words.
//
test "locale comparison" {
    try testing.expectEqual(std.math.Order.lt, help_module.compare_locale("apple", "Banana"));
    try testing.expectEqual(std.math.Order.lt, help_module.compare_locale("apple", "Apple"));
    try testing.expectEqual(std.math.Order.gt, help_module.compare_locale("Apple", "apple"));
    try testing.expectEqual(std.math.Order.lt, help_module.compare_locale("app", "apple"));
    try testing.expectEqual(std.math.Order.eq, help_module.compare_locale("same", "same"));
}

//
// Goal: global options list the options of every ancestor, sorted when asked.
// Method: show the help of a nested subcommand with global options on.
//
test "global options" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program: Command = .{
        ._name = "program",
        .output = test_output.configuration(),
    };
    defer program.deinit(gpa);

    program.help_configuration.show_global_options = true;
    program.help_configuration.sort_options = true;
    _ = program.option(gpa, "--verbose", "more output", .{});
    _ = program.option(gpa, "--hidden", "", .{
        .hidden = true,
    });
    const sub = program.command(gpa, "sub", .{});
    _ = sub.option(gpa, "--alpha", "", .{});
    const leaf = sub.command(gpa, "leaf", .{});
    _ = sub.option(gpa, "--beta", "", .{});

    try expect_help(gpa, leaf,
        \\Usage: program sub leaf [options]
        \\
        \\Options:
        \\  -h, --help  display help for command
        \\
        \\Global Options:
        \\  --alpha
        \\  --beta
        \\  --verbose   more output
        \\
    );
}

//
// Goal: options and subcommands are listed under their help groups, in the order the groups
// first appear, and the help option and help command join a group only when customised.
// Method: set groups on options and subcommands and through the default groups.
//
test "help groups" {
    const gpa = testing.allocator;
    var test_output: TestOutput = .init(gpa);
    defer test_output.deinit();

    var program: Command = .{
        ._name = "test",
        .output = test_output.configuration(),
    };
    defer program.deinit(gpa);

    program.options_group_heading = "Greek:";
    _ = program.option(gpa, "--alpha", "", .{});
    _ = program.option(gpa, "--unus", "", .{
        .help_group = "Latin:",
    });
    program.commands_group_heading = "Tools:";
    _ = program.command(gpa, "hammer", .{});
    const saw = program.command(gpa, "saw", .{});
    _ = saw;

    try expect_help(gpa, &program,
        \\Usage: test [options] [command]
        \\
        \\Greek:
        \\  --alpha
        \\
        \\Latin:
        \\  --unus
        \\
        \\Options:
        \\  -h, --help      display help for command
        \\
        \\Tools:
        \\  hammer
        \\  saw
        \\
        \\Commands:
        \\  help [command]  display help for command
        \\
    );
}



//
// Goal: the usage line is built as commander.js `commandUsage` builds it: name, alias, ancestors,
// `[options]`, `[command]` and arguments.
// Method: the cases of help.commandUsage.test.js.
//
test "command usage" {
    const gpa = testing.allocator;
    var program: Command = .{
        ._name = "program",
    };
    defer program.deinit(gpa);

    const helper: Help = .{};
    const single = try helper.command_usage(gpa, &helper, &program);
    defer gpa.free(single);

    try testing.expectEqualStrings("program [options]", single);

    _ = program.alias(gpa, "alias");
    const aliased = try helper.command_usage(gpa, &helper, &program);
    defer gpa.free(aliased);

    try testing.expectEqualStrings("program|alias [options]", aliased);

    const sub = program.command(gpa, "sub", .{});
    const multi = try helper.command_usage(gpa, &helper, &program);
    defer gpa.free(multi);

    try testing.expectEqualStrings("program|alias [options] [command]", multi);

    const sub_usage = try helper.command_usage(gpa, &helper, sub);
    defer gpa.free(sub_usage);

    try testing.expectEqualStrings("program sub [options]", sub_usage);

    _ = sub.argument(gpa, "<file>", "", .{});
    const with_argument = try helper.command_usage(gpa, &helper, sub);
    defer gpa.free(with_argument);

    try testing.expectEqualStrings("program sub [options] <file>", with_argument);
}

//
// Goal: a nested subcommand's usage names every ancestor and its own first alias, and the
// command description is the description.
// Method: read the usage of a subcommand of a subcommand.
//
test "command usage of a nested subcommand" {
    const gpa = testing.allocator;
    var program: Command = .{
        ._name = "pm",
    };
    defer program.deinit(gpa);

    const remote = program.command(gpa, "remote", .{});
    const add = remote.command(gpa, "add <name>", .{});
    _ = add.alias(gpa, "a");
    const helper: Help = .{};
    const usage = try helper.command_usage(gpa, &helper, add);
    defer gpa.free(usage);

    try testing.expectEqualStrings("pm remote add|a [options] <name>", usage);
    _ = remote.description("manage remotes");
    const description = try helper.command_description(gpa, &helper, remote);
    defer gpa.free(description);

    try testing.expectEqualStrings("manage remotes", description);
}

//
// Checks the description `option_description` gives for `option`.
//
fn expect_option_description(gpa: Allocator, option: *const Option, expected: []const u8) !void {
    const helper: Help = .{};
    const text = try helper.option_description(gpa, &helper, option);
    defer gpa.free(text);

    try testing.expectEqualStrings(expected, text);
}

//
// Goal: option descriptions show choices, defaults, presets and environment variables in the
// commander.js order and form, and hide the default of a flag unless it is a boolean.
// Method: the cases of help.optionDescription.test.js, then every detail at once.
//
test "option description details" {
    const gpa = testing.allocator;

    const bare = try Option.create(gpa, "-a", "");
    defer bare.destroy(gpa);

    try expect_option_description(gpa, bare, "");

    const described = try Option.create(gpa, "-a", "description");
    defer described.destroy(gpa);

    try expect_option_description(gpa, described, "description");
    _ = described.default(.{ .boolean = true }, null);
    try expect_option_description(gpa, described, "description (default: true)");
    _ = described.default(.{ .string = "foo" }, null);
    try expect_option_description(gpa, described, "description");
    _ = described.env("ENV");
    try expect_option_description(gpa, described, "description (env: ENV)");

    const preset = try Option.create(gpa, "--aa [value]", "description");
    defer preset.destroy(gpa);

    _ = preset.preset(.{ .string = "abc" });
    try expect_option_description(gpa, preset, "description (preset: \"abc\")");

    const flag_preset = try Option.create(gpa, "--bb", "description");
    defer flag_preset.destroy(gpa);

    _ = flag_preset.preset(.{ .string = "abc" });
    try expect_option_description(gpa, flag_preset, "description");

    const custom_default = try Option.create(gpa, "-a <value>", "description");
    defer custom_default.destroy(gpa);

    _ = custom_default.default(.{ .string = "default value" }, "custom");
    try expect_option_description(gpa, custom_default, "description (default: custom)");
    _ = custom_default.default(.{ .integer = 80 }, "");
    try expect_option_description(gpa, custom_default, "description (default: 80)");

    const undescribed_default = try Option.create(gpa, "-a <value>", "");
    defer undescribed_default.destroy(gpa);

    _ = undescribed_default.default(.{ .string = "default value" }, "custom");
    try expect_option_description(gpa, undescribed_default, "(default: custom)");

    const choices = try Option.create(gpa, "-a <value>", "description");
    defer choices.destroy(gpa);

    _ = choices.choices(&.{ "one", "two" });
    try expect_option_description(gpa, choices, "description (choices: \"one\", \"two\")");

    const all = try Option.create(gpa, "-d, --drink [size]", "drink size");
    defer all.destroy(gpa);

    _ = all.choices(&.{ "small", "large" });
    _ = all.default(.{ .string = "small" }, null);
    _ = all.preset(.{ .string = "large" });
    _ = all.env("DRINK");
    try expect_option_description(
        gpa,
        all,
        "drink size (choices: \"small\", \"large\", default: \"small\", " ++
            "preset: \"large\", env: DRINK)",
    );
}

//
// Checks the description `argument_description` gives for `argument`.
//
fn expect_argument_description(
    gpa: Allocator,
    argument: *const Argument,
    expected: []const u8,
) !void {
    const helper: Help = .{};
    const text = try helper.argument_description(gpa, &helper, argument);
    defer gpa.free(text);

    try testing.expectEqualStrings(expected, text);
}

//
// Goal: argument descriptions show choices and defaults.
// Method: the cases of help.argumentDescription.test.js, then choices and a default together.
//
test "argument description details" {
    const gpa = testing.allocator;

    const bare = try Argument.create(gpa, "[n]", "");
    defer bare.destroy(gpa);

    try expect_argument_description(gpa, bare, "");
    _ = bare.default(.{ .string = "default" }, null);
    try expect_argument_description(gpa, bare, "(default: \"default\")");

    const described = try Argument.create(gpa, "[n]", "description");
    defer described.destroy(gpa);

    try expect_argument_description(gpa, described, "description");
    _ = described.default(.{ .string = "default" }, null);
    try expect_argument_description(gpa, described, "description (default: \"default\")");
    _ = described.default(.{ .string = "default value" }, "custom");
    try expect_argument_description(gpa, described, "description (default: custom)");

    const choices = try Argument.create(gpa, "[size]", "");
    defer choices.destroy(gpa);

    _ = choices.choices(&.{"small"});
    _ = choices.default(.{ .string = "small" }, null);
    try expect_argument_description(gpa, choices, "(choices: \"small\", default: \"small\")");
}

//
// Goal: `sort_options` sorts by short flag, else long flag, ignoring case, with negated options
// sorted by their own name, and the help option sorted with the rest.
// Method: the cases of help.sortOptions.test.js.
//
test "sort options" {
    const gpa = testing.allocator;
    const Case = struct {
        flags: []const []const u8,
        sorted: []const u8,
    };
    const cases = [_]Case{
        .{
            .flags = &.{ "--zzz", "--aaa", "--bbb" },
            .sorted = "aaa,bbb,help,zzz",
        },
        .{
            .flags = &.{ "-m,--zzz", "-n,--aaa", "-o,--bbb" },
            .sorted = "help,zzz,aaa,bbb",
        },
        .{
            .flags = &.{ "--zzz", "--aaa", "-b" },
            .sorted = "aaa,b,help,zzz",
        },
        .{
            .flags = &.{ "-B", "-a", "-c" },
            .sorted = "a,B,c,help",
        },
        .{
            .flags = &.{ "--bbb", "--ccc", "--no-bbb", "--aaa" },
            .sorted = "aaa,bbb,ccc,help,no-bbb",
        },
    };
    for (cases) |case| {
        var program: Command = .{};
        defer program.deinit(gpa);

        for (case.flags) |flags| {
            _ = program.option(gpa, flags, "desc", .{});
        }
        program.help_configuration.sort_options = true;
        try expect_names(gpa, visible_option_names, &program, case.sorted);
    }

    var unsorted: Command = .{};
    defer unsorted.deinit(gpa);

    _ = unsorted.option(gpa, "--zzz", "desc", .{});
    _ = unsorted.option(gpa, "--aaa", "desc", .{});
    _ = unsorted.option(gpa, "--bbb", "desc", .{});
    try expect_names(gpa, visible_option_names, &unsorted, "zzz,aaa,bbb,help");
}

//
// Goal: `sort_subcommands` sorts subcommands, with the help command among them.
// Method: the cases of help.sortCommands.test.js.
//
test "sort subcommands" {
    const gpa = testing.allocator;
    var program: Command = .{};
    defer program.deinit(gpa);

    _ = program.command(gpa, "ccc", .{});
    _ = program.command(gpa, "aaa", .{});
    _ = program.command(gpa, "bbb", .{});
    try expect_names(gpa, visible_command_names, &program, "ccc,aaa,bbb,help");
    program.help_configuration.sort_subcommands = true;
    try expect_names(gpa, visible_command_names, &program, "aaa,bbb,ccc,help");
}

//
// Goal: global options appear only when `show_global_options` is set and an ancestor has
// options, nearest ancestor first, sorted when `sort_options` is set.
// Method: the cases of help.showGlobalOptions.test.js and help.visibleGlobalOptions.test.js.
//
test "show global options" {
    const gpa = testing.allocator;
    var program: Command = .{};
    defer program.deinit(gpa);

    _ = program.option(gpa, "--global", "", .{});
    const sub = program.command(gpa, "sub", .{});
    try expect_names(gpa, visible_global_option_names, sub, "");
    const hidden_text = try format_at_80(gpa, sub);
    defer gpa.free(hidden_text);

    try testing.expect(std.mem.indexOf(u8, hidden_text, "global") == null);

    var shown: Command = .{};
    defer shown.deinit(gpa);

    shown.help_configuration.show_global_options = true;
    _ = shown.version(gpa, "1.2.3", .{});
    const sub1 = shown.command(gpa, "sub1", .{});
    _ = sub1.option(gpa, "--sub1", "", .{});
    const sub2 = sub1.command(gpa, "sub2", .{});
    try expect_names(gpa, visible_global_option_names, sub1, "version");
    try expect_names(gpa, visible_global_option_names, sub2, "sub1,version");
    try expect_help_contains(gpa, sub2, "Global Options:\n  --sub1\n  -V, --version");

    var empty: Command = .{};
    defer empty.deinit(gpa);

    empty.help_configuration.show_global_options = true;
    const lonely = empty.command(gpa, "sub", .{});
    const lonely_text = try format_at_80(gpa, lonely);
    defer gpa.free(lonely_text);

    try testing.expect(std.mem.indexOf(u8, lonely_text, "Global") == null);

    var sorted: Command = .{};
    defer sorted.deinit(gpa);

    for ([_][]const u8{ "-3", "-4", "-2" }) |flags| {
        _ = sorted.option(gpa, flags, "", .{});
    }
    sorted.help_configuration.show_global_options = true;
    sorted.help_configuration.sort_options = true;
    const sorted_sub1 = sorted.command(gpa, "sub1", .{});
    for ([_][]const u8{ "-6", "-1", "-5" }) |flags| {
        _ = sorted_sub1.option(gpa, flags, "", .{});
    }
    const sorted_sub2 = sorted_sub1.command(gpa, "sub2", .{});
    try expect_help_contains(
        gpa,
        sorted_sub2,
        "Global Options:\n  -1\n  -2\n  -3\n  -4\n  -5\n  -6\n",
    );
}

//
// Goal: the visible lists hold what commander.js lists: options not hidden and the help option
// (with only its free flag when the other is taken), subcommands not hidden and the help
// command, and arguments only when one has a description.
// Method: the cases of help.visibleOptions.test.js, help.visibleCommands.test.js and
// help.visibleArguments.test.js.
//
test "visible lists" {
    const gpa = testing.allocator;
    var program: Command = .{};
    defer program.deinit(gpa);

    try expect_names(gpa, visible_option_names, &program, "help");
    try expect_names(gpa, visible_command_names, &program, "");
    _ = program.option(gpa, "-v,--visible", "", .{});
    _ = program.option(gpa, "--invisible", "", .{
        .hidden = true,
    });
    try expect_names(gpa, visible_option_names, &program, "visible,help");
    _ = program.enable_help_option(gpa, false);
    try expect_names(gpa, visible_option_names, &program, "visible");

    _ = program.command(gpa, "visible", .{});
    _ = program.command(gpa, "invisible-action", .{
        .hidden = true,
    });
    try expect_names(gpa, visible_command_names, &program, "visible,help");

    const helper: Help = .{};
    try testing.expectEqual(@as(usize, 0), helper.visible_arguments(&helper, &program).len);
    _ = program.argument(gpa, "<file1>", "", .{});
    try testing.expectEqual(@as(usize, 0), helper.visible_arguments(&helper, &program).len);
    _ = program.argument(gpa, "<file2>", "file2 description", .{});
    const arguments = helper.visible_arguments(&helper, &program);
    try testing.expectEqual(@as(usize, 2), arguments.len);
    try testing.expectEqualStrings("file1", arguments[0].name);
}

//
// Goal: argument descriptions set the deprecated way, in `args_description`, make arguments
// visible and fill in only the arguments without a description, as in commander.js
// help.visibleArguments.test.js.
// Method: describe one of two arguments in `args_description` and one with `argument`.
//
test "visible_arguments applies args_description" {
    const gpa = testing.allocator;
    var program: Command = .{
        .args_description = &.{
            .{
                .name = "file1",
                .description = "file1 description",
            },
            .{
                .name = "file3",
                .description = "legacy file3 description",
            },
        },
    };
    defer program.deinit(gpa);

    _ = program.argument(gpa, "<file1>", "", .{});
    _ = program.argument(gpa, "<file2>", "", .{});
    _ = program.argument(gpa, "[file3]", "file3 description", .{});
    const helper: Help = .{};
    const arguments = helper.visible_arguments(&helper, &program);
    try testing.expectEqual(@as(usize, 3), arguments.len);
    try testing.expectEqualStrings("file1 description", arguments[0].description);
    try testing.expectEqualStrings("", arguments[1].description);
    try testing.expectEqualStrings("file3 description", arguments[2].description);
}

//
// Returns the term the help option is listed with when `taken_flags` are used by a hidden option.
//
fn help_term_with_taken_flags(gpa: Allocator, taken_flags: []const u8) ![]u8 {
    var program: Command = .{};
    defer program.deinit(gpa);

    _ = program.option(gpa, taken_flags, "", .{
        .hidden = true,
    });
    const helper = program.create_help();
    var visible = try helper.visible_options(gpa, &helper, &program);
    defer visible.deinit(gpa);

    if (visible.items.items.len == 0) {
        return gpa.dupe(u8, "");
    }
    return helper.option_term(gpa, &helper, visible.items.items[0]);
}

//
// Goal: the help option is listed with only the flag the program's own options leave free, and
// not at all when both are taken.
// Method: the "implicit help" cases of help.visibleOptions.test.js.
//
test "help option with taken flags" {
    const gpa = testing.allocator;
    const cases = [_][2][]const u8{
        .{ "-x", "-h, --help" },
        .{ "-h, --huge", "--help" },
        .{ "-H, --help", "-h" },
        .{ "-h, --help", "" },
    };
    for (cases) |case| {
        const term = try help_term_with_taken_flags(gpa, case[0]);
        defer gpa.free(term);

        try testing.expectEqualStrings(case[1], term);
    }
}

//
// Goal: terms are listed as commander.js lists them: subcommand name, alias, `[options]` and
// arguments; option flags as declared; argument names.
// Method: the cases of help.commandTerm.test.js and help.optionTerm.test.js.
//
test "terms" {
    const gpa = testing.allocator;
    var program: Command = .{
        ._name = "program",
    };
    defer program.deinit(gpa);

    const helper: Help = .{};
    const plain = try helper.subcommand_term(gpa, &helper, &program);
    defer gpa.free(plain);

    try testing.expectEqualStrings("program", plain);
    _ = program.alias(gpa, "alias");
    _ = program.option(gpa, "-a,--all", "", .{});
    _ = program.argument(gpa, "<argument>", "", .{});
    const everything = try helper.subcommand_term(gpa, &helper, &program);
    defer gpa.free(everything);

    try testing.expectEqualStrings("program|alias [options] <argument>", everything);

    for ([_][]const u8{ "-s", "--short", "-s,--short", "-s|--short" }) |flags| {
        const option = try Option.create(gpa, flags, "");
        defer option.destroy(gpa);

        const term = try helper.option_term(gpa, &helper, option);
        defer gpa.free(term);

        try testing.expectEqualStrings(flags, term);
    }

    const argument_term = try helper.argument_term(
        gpa,
        &helper,
        program.registered_arguments.items[0],
    );
    defer gpa.free(argument_term);

    try testing.expectEqualStrings("argument", argument_term);
}

//
// Goal: a subcommand is described by its summary, else its description.
// Method: the cases of help.subcommandDescription.test.js.
//
test "subcommand description" {
    const gpa = testing.allocator;
    var program: Command = .{};
    defer program.deinit(gpa);

    const helper: Help = .{};
    const empty = try helper.subcommand_description(gpa, &helper, &program);
    defer gpa.free(empty);

    try testing.expectEqualStrings("", empty);
    _ = program.description("description");
    const described = try helper.subcommand_description(gpa, &helper, &program);
    defer gpa.free(described);

    try testing.expectEqualStrings("description", described);
    _ = program.summary("summary");
    const summarised = try helper.subcommand_description(gpa, &helper, &program);
    defer gpa.free(summarised);

    try testing.expectEqualStrings("summary", summarised);
}

//
// Goal: the pad width is the widest term of any list, and each `longest_..._length` is the
// widest term of its list.
// Method: the cases of help.padWidth.test.js and the help.longest*TermLength.test.js files.
//
test "pad width and longest terms" {
    const gpa = testing.allocator;
    const helper: Help = .{};

    var empty: Command = .{};
    defer empty.deinit(gpa);

    try testing.expectEqual(@as(usize, 0), try helper.longest_argument_term_length(
        gpa,
        &helper,
        &empty,
    ));
    try testing.expectEqual(@as(usize, 0), try helper.longest_subcommand_term_length(
        gpa,
        &helper,
        &empty,
    ));
    try testing.expectEqual(@as(usize, "-h, --help".len), try helper.longest_option_term_length(
        gpa,
        &helper,
        &empty,
    ));
    _ = empty.enable_help_command(gpa, true);
    try testing.expectEqual(
        @as(usize, "help [command]".len),
        try helper.longest_subcommand_term_length(gpa, &helper, &empty),
    );
    _ = empty.enable_help_option(gpa, false);
    try testing.expectEqual(@as(usize, 0), try helper.longest_option_term_length(
        gpa,
        &helper,
        &empty,
    ));

    var program: Command = .{};
    defer program.deinit(gpa);

    _ = program.argument(gpa, "<alpha>", "x", .{});
    _ = program.argument(gpa, "<longest>", "x", .{});
    _ = program.argument(gpa, "<beta>", "x", .{});
    try testing.expectEqual(@as(usize, "longest".len), try helper.longest_argument_term_length(
        gpa,
        &helper,
        &program,
    ));
    _ = program.option(gpa, "--before", "optional description of flags", .{});
    _ = program.option(gpa, "-l, --longest <value>", "", .{});
    _ = program.option(gpa, "--after", "", .{});
    try testing.expectEqual(
        @as(usize, "-l, --longest <value>".len),
        try helper.longest_option_term_length(gpa, &helper, &program),
    );
    _ = program.enable_help_command(gpa, false);
    _ = program.command(gpa, "before", .{});
    _ = program.command(gpa, "alphabet-soup <longer_than_help>", .{});
    _ = program.command(gpa, "after", .{});
    try testing.expectEqual(
        @as(usize, "alphabet-soup <longer_than_help>".len),
        try helper.longest_subcommand_term_length(gpa, &helper, &program),
    );
    try testing.expectEqual(
        @as(usize, "alphabet-soup <longer_than_help>".len),
        try helper.pad_width(gpa, &helper, &program),
    );

    var global: Command = .{};
    defer global.deinit(gpa);

    _ = global.argument(gpa, "<file>", "desc", .{});
    _ = global.option(gpa, "--very-long-thing-bigger-than-others", "", .{});
    global.help_configuration.show_global_options = true;
    const sub = global.command(gpa, "sub", .{});
    const sub_helper = sub.create_help();
    try testing.expectEqual(
        @as(usize, "--very-long-thing-bigger-than-others".len),
        try sub_helper.pad_width(gpa, &sub_helper, sub),
    );
    try testing.expectEqual(
        @as(usize, "--very-long-thing-bigger-than-others".len),
        try sub_helper.longest_global_option_term_length(gpa, &sub_helper, sub),
    );
}

//
// Goal: a description is preformatted when a line break is followed by a space or tab, and a
// preformatted option description is kept as written.
// Method: the cases of help.preformatted.test.js.
//
test "preformatted descriptions" {
    const gpa = testing.allocator;
    const helper: Help = .{};
    try testing.expect(!helper.is_preformatted(&helper, "a b c"));
    try testing.expect(!helper.is_preformatted(&helper, " a b c"));
    try testing.expect(!helper.is_preformatted(&helper, "a\nb\nc"));
    try testing.expect(!helper.is_preformatted(&helper, "a\r\nb\r\nc"));
    try testing.expect(helper.is_preformatted(&helper, "a\n  b"));
    try testing.expect(helper.is_preformatted(&helper, "a\r\n  b"));
    try testing.expect(!helper.is_preformatted(&helper, "a\n\n"));
    try testing.expect(!helper.is_preformatted(&helper, "a\r\n\r\n"));

    var program: Command = .{};
    defer program.deinit(gpa);

    program.help_configuration.help_width = 80;
    _ = program.option(gpa, "-t, --time <HH:MM>",
        \\select time
        \\Time can also be specified using special values:
        \\  "dawn" - From night to sunrise.
        \\
    , .{});
    const text = try program.help_information(gpa, .{});
    defer gpa.free(text);

    try testing.expectEqualStrings(
        "Usage:  [options]\n\nOptions:\n  -t, --time <HH:MM>  select time\n" ++
            "  Time can also be specified using special values:\n" ++
            "    \"dawn\" - From night to sunrise.\n  \n" ++
            "  -h, --help          display help for command\n",
        text,
    );
}

//
// Returns 100, 30 or the width in the context, for the width tests.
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
// Goal: descriptions wrap only when the space left is at least `min_width_to_wrap`.
// Method: the cases of help.minWidthToWrap.test.js, with the output width set by
// `get_out_help_width`.
//
test "minimum width to wrap" {
    const gpa = testing.allocator;
    const Case = struct {
        description: []const u8,
        width: usize,
        min_width_to_wrap: usize,
        expected: []const u8,
    };
    const cases = [_]Case{
        .{
            .description = "x " ** 110,
            .width = 100,
            .min_width_to_wrap = 40,
            .expected = "\n" ++ "x " ** 49 ++ "x\n" ++ "x " ** 49 ++ "x\n" ++ "x " ** 9 ++ "x\n",
        },
        .{
            .description = "x " ** 50,
            .width = 30,
            .min_width_to_wrap = 40,
            .expected = "x " ** 50,
        },
        .{
            .description = "x " ** 40,
            .width = 30,
            .min_width_to_wrap = 20,
            .expected = "\n" ++ "x " ** 14 ++ "x\n" ++ "x " ** 14 ++ "x\n" ++ "x " ** 9 ++ "x\n",
        },
    };
    for (cases) |case| {
        var width = case.width;
        var program: Command = .{
            ._name = "program",
            ._description = case.description,
        };
        defer program.deinit(gpa);

        program.output.get_out_help_width = .{
            .context = &width,
            .get_fn = width_from_context,
        };
        program.help_configuration.min_width_to_wrap = case.min_width_to_wrap;
        const text = try program.help_information(gpa, .{});
        defer gpa.free(text);

        try testing.expect(std.mem.indexOf(u8, text, case.expected) != null);
    }
}

//
// Wraps `text` to `width` with the default `Help` and checks the result is `expected`.
//
fn expect_wrapped(gpa: Allocator, text: []const u8, width: usize, expected: []const u8) !void {
    const helper: Help = .{};
    const result = try helper.box_wrap(gpa, &helper, text, width);
    defer gpa.free(result);

    try testing.expectEqualStrings(expected, result);
}

//
// Goal: line breaks and whitespace are kept or trimmed as commander.js `Help.boxWrap` does.
// Method: wrap the empty, line-break and whitespace cases from help.boxWrap.test.js at width 50.
//
test "box_wrap keeps line breaks and trims trailing whitespace" {
    const gpa = testing.allocator;
    try expect_wrapped(gpa, "", 50, "");
    try expect_wrapped(gpa, "\n\n\n", 50, "\n\n\n");
    try expect_wrapped(gpa, "\r\n\r\n\r\n", 50, "\n\n\n");
    try expect_wrapped(gpa, " \t  ", 50, "");
    try expect_wrapped(gpa, "  abc", 50, "  abc");
    try expect_wrapped(gpa, "123   456", 50, "123   456");
    try expect_wrapped(gpa, "123   456   ", 50, "123   456");
}

//
// Goal: text wider than the width breaks at whitespace, dropping the whitespace at the break, as
// in help.boxWrap.test.js.
// Method: wrap the word lists from that test at the widths it uses.
//
test "box_wrap breaks lines at whitespace" {
    const gpa = testing.allocator;
    try expect_wrapped(
        gpa,
        "123 567 901 345 789 123 567 901 345 789 123 567 901",
        45,
        "123 567 901 345 789 123 567 901 345 789 123\n567 901",
    );

    const text = "X" ** 39 ++ " 1 2 3";
    try expect_wrapped(gpa, text, 40, "X" ** 39 ++ "\n1 2 3");
    try expect_wrapped(gpa, text, 41, "X" ** 39 ++ " 1\n2 3");
}

//
// Goal: escape sequences take no width when deciding where to break, as in help.boxWrap.test.js.
// Method: wrap underlined text followed by words at width 44 and compare with that test's
// result.
//
test "box_wrap ignores escape sequences when measuring" {
    const gpa = testing.allocator;
    const underlined_text = "\x1b[4mXYZ\x1b[24m";
    try expect_wrapped(
        gpa,
        underlined_text ++ " ABC" ** 19,
        44,
        underlined_text ++ " " ++ "ABC " ** 9 ++ "ABC\n" ++ "ABC " ** 8 ++ "ABC",
    );
}

//
// Goal: a word longer than the width stays whole on its own line, as in help.boxWrap.test.js.
// Method: wrap a long first word and a long second word at width 40.
//
test "box_wrap keeps words longer than the width whole" {
    const gpa = testing.allocator;
    try expect_wrapped(gpa, "abc" ** 20, 40, "abc" ** 20);
    try expect_wrapped(gpa, "xyz " ++ "abc" ** 20, 40, "xyz\n" ++ "abc" ** 20);
}

//
// Goal: below the minimum width the text is returned unwrapped, and a smaller minimum lets it
// wrap, as in help.boxWrap.test.js.
// Method: wrap the same text at width 14 with the default minimum and with a minimum of 1.
//
test "box_wrap leaves text unwrapped below the minimum width" {
    const gpa = testing.allocator;
    const text = " x" ** 8 ++ " yy" ** 6;
    try expect_wrapped(gpa, text, 14, text);

    const helper: Help = .{
        .min_width_to_wrap = 1,
    };
    const wrapped = try helper.box_wrap(gpa, &helper, text, 14);
    defer gpa.free(wrapped);

    try testing.expectEqualStrings(" x x x x x x x\nx yy yy yy yy\nyy yy", wrapped);
}

//
// Wraps text on both paths of `box_wrap`, for the allocation failure test.
//
fn wrap_on_both_paths(gpa: Allocator) !void {
    try expect_wrapped(gpa, "one two\nthree four five six seven eight nine", 40, "one two\n" ++
        "three four five six seven eight nine");
    try expect_wrapped(gpa, "X" ** 39 ++ " 1 2 3", 40, "X" ** 39 ++ "\n1 2 3");
    try expect_wrapped(gpa, "short", 10, "short");
}

//
// Goal: a failed allocation while wrapping, or while copying unwrapped text, leaks no memory.
// Method: make each allocation fail in turn; the checker fails on any leak.
//
test "box_wrap frees its result when an allocation fails" {
    try testing.checkAllAllocationFailures(testing.allocator, wrap_on_both_paths, .{});
}

//
// Goal: long descriptions wrap under themselves, narrow help leaves them unwrapped, descriptions
// with their own indented lines are kept, and a term with no description stands alone.
// Method: format items at different widths.
//
test "format item wrapping" {
    const gpa = testing.allocator;
    const wide: Help = .{
        .help_width = 50,
    };
    const wrapped = try wide.format_item(gpa, &wide, .{
        .term = "-x",
        .term_width = 4,
        .description = "one two three four five six seven eight nine ten eleven twelve",
    });
    defer gpa.free(wrapped);

    try testing.expectEqualStrings(
        "  -x    one two three four five six seven eight\n        nine ten eleven twelve",
        wrapped,
    );

    const narrow: Help = .{
        .help_width = 20,
    };
    const narrow_text = try narrow.format_item(gpa, &narrow, .{
        .term = "-x",
        .term_width = 4,
        .description = "one two",
    });
    defer gpa.free(narrow_text);

    try testing.expectEqualStrings("  -x    one two", narrow_text);

    const too_narrow: Help = .{
        .help_width = 20,
        .min_width_to_wrap = 4,
    };
    const too_narrow_text = try too_narrow.format_item(gpa, &too_narrow, .{
        .term = "-x",
        .term_width = 30,
        .description = "one two",
    });
    defer gpa.free(too_narrow_text);

    try testing.expectEqualStrings("  -x                              one two", too_narrow_text);

    const default_width: Help = .{};
    const preformatted = try default_width.format_item(gpa, &default_width, .{
        .term = "-x",
        .term_width = 2,
        .description = "first\n  second",
    });
    defer gpa.free(preformatted);

    try testing.expectEqualStrings("  -x  first\n    second", preformatted);

    const term_only = try default_width.format_item(gpa, &default_width, .{
        .term = "-x",
        .term_width = 10,
        .description = "",
    });
    defer gpa.free(term_only);

    try testing.expectEqualStrings("  -x", term_only);
}

//
// The text written by `red`: `RED <text> DER`, plain characters so a failure message shows them.
//
fn red(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    _ = help;
    return std.fmt.allocPrint(gpa, "RED {s} DER", .{text});
}

//
// Counts the width of `text` without the `RED ` and ` DER` that `red` adds, so styled help lines
// up as plain help does, as the `displayWidth` of help.style.test.js does.
//
fn red_display_width(help: *const Help, text: []const u8) usize {
    _ = help;
    const marks = std.mem.count(u8, text, "RED ") + std.mem.count(u8, text, " DER");
    return text.len - marks * 4;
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
// Removes the `RED ` and ` DER` that `red` adds, as the `stripColor` of help.style.test.js does.
//
fn strip_red(gpa: Allocator, context: ?*anyopaque, text: []const u8) anyerror![]u8 {
    _ = context;
    const without_start = try std.mem.replaceOwned(u8, gpa, text, "RED ", "");
    defer gpa.free(without_start);

    return std.mem.replaceOwned(u8, gpa, without_start, " DER", "");
}

//
// Declares the program of help.style.test.js on `program`: a description, a described argument,
// a subcommand with an option and an argument, and an output that shows colour.
//
fn declare_style_program(gpa: Allocator, program: *Command) !void {
    _ = program.name("program");
    _ = program.description("program description");
    program.output.get_out_has_colors = .{
        .get_fn = colors_on,
    };
    _ = program.argument(gpa, "<file>", "arg description", .{});
    const sub = program.command(gpa, "subcommand", .{});
    _ = sub.description("sub description");
    _ = sub.option(gpa, "--suboption", "", .{});
    _ = sub.argument(gpa, "[subarg]", "", .{});
}

//
// Goal: replacing one style function styles exactly the parts commander.js styles with it.
// Method: the cases of help.style.test.js, each replacing one `style_...` field with `red` and
// comparing the whole help with what commander.js writes for the same replacement.
//
test "style overrides" {
    const gpa = testing.allocator;
    const plain = "Usage: program [options] [command] <file>\n\nprogram description\n\n" ++
        "Arguments:\n  file                           arg description\n\nOptions:\n" ++
        "  -h, --help                     display help for command\n\nCommands:\n" ++
        "  subcommand [options] [subarg]  sub description\n" ++
        "  help [command]                 display help for command\n";
    const cases = .{
        .{
            "style_title",
            "RED Usage: DER program [options] [command] <file>\n\nprogram description\n\n" ++
                "RED Arguments: DER\n  file                           arg description\n\n" ++
                "RED Options: DER\n  -h, --help                     display help for command" ++
                "\n\nRED Commands: DER\n  subcommand [options] [subarg]  sub description\n" ++
                "  help [command]                 display help for command\n",
        },
        .{
            "style_usage",
            "Usage: RED program [options] [command] <file> DER" ++ plain[("Usage: program " ++
                "[options] [command] <file>").len..],
        },
        .{
            "style_command_description",
            "Usage: program [options] [command] <file>\n\nRED program description DER" ++
                plain["Usage: program [options] [command] <file>\n\nprogram description".len..],
        },
        .{
            "style_option_description",
            "Usage: program [options] [command] <file>\n\nprogram description\n\n" ++
                "Arguments:\n  file                           arg description\n\nOptions:\n" ++
                "  -h, --help                     RED display help for command DER\n\n" ++
                "Commands:\n  subcommand [options] [subarg]  sub description\n" ++
                "  help [command]                 display help for command\n",
        },
        .{
            "style_subcommand_description",
            "Usage: program [options] [command] <file>\n\nprogram description\n\n" ++
                "Arguments:\n  file                           arg description\n\nOptions:\n" ++
                "  -h, --help                     display help for command\n\nCommands:\n" ++
                "  subcommand [options] [subarg]  RED sub description DER\n" ++
                "  help [command]                 RED display help for command DER\n",
        },
        .{
            "style_argument_description",
            "Usage: program [options] [command] <file>\n\nprogram description\n\n" ++
                "Arguments:\n  file                           RED arg description DER\n\n" ++
                "Options:\n  -h, --help                     display help for command\n\n" ++
                "Commands:\n  subcommand [options] [subarg]  sub description\n" ++
                "  help [command]                 display help for command\n",
        },
        .{
            "style_description_text",
            "Usage: program [options] [command] <file>\n\nRED program description DER\n\n" ++
                "Arguments:\n  file                           RED arg description DER\n\n" ++
                "Options:\n  -h, --help                     RED display help for command DER" ++
                "\n\nCommands:\n  subcommand [options] [subarg]  RED sub description DER\n" ++
                "  help [command]                 RED display help for command DER\n",
        },
        .{
            "style_option_term",
            "Usage: program [options] [command] <file>\n\nprogram description\n\n" ++
                "Arguments:\n  file                           arg description\n\nOptions:\n" ++
                "  RED -h, --help DER                     display help for command\n\n" ++
                "Commands:\n  subcommand [options] [subarg]  sub description\n" ++
                "  help [command]                 display help for command\n",
        },
        .{
            "style_subcommand_term",
            "Usage: program [options] [command] <file>\n\nprogram description\n\n" ++
                "Arguments:\n  file                           arg description\n\nOptions:\n" ++
                "  -h, --help                     display help for command\n\nCommands:\n" ++
                "  RED subcommand [options] [subarg] DER  sub description\n" ++
                "  RED help [command] DER                 display help for command\n",
        },
        .{
            "style_argument_term",
            "Usage: program [options] [command] <file>\n\nprogram description\n\n" ++
                "Arguments:\n  RED file DER                           arg description\n\n" ++
                "Options:\n  -h, --help                     display help for command\n\n" ++
                "Commands:\n  subcommand [options] [subarg]  sub description\n" ++
                "  help [command]                 display help for command\n",
        },
        .{
            "style_option_text",
            "Usage: program RED [options] DER [command] <file>\n\nprogram description\n\n" ++
                "Arguments:\n  file                           arg description\n\nOptions:\n" ++
                "  RED -h, --help DER                     display help for command\n\n" ++
                "Commands:\n  subcommand RED [options] DER [subarg]  sub description\n" ++
                "  help [command]                 display help for command\n",
        },
        .{
            "style_argument_text",
            "Usage: program [options] [command] RED <file> DER\n\nprogram description\n\n" ++
                "Arguments:\n  RED file DER                           arg description\n\n" ++
                "Options:\n  -h, --help                     display help for command\n\n" ++
                "Commands:\n  subcommand [options] RED [subarg] DER  sub description\n" ++
                "  help RED [command] DER                 display help for command\n",
        },
        .{
            "style_subcommand_text",
            "Usage: program [options] RED [command] DER <file>\n\nprogram description\n\n" ++
                "Arguments:\n  file                           arg description\n\nOptions:\n" ++
                "  -h, --help                     display help for command\n\nCommands:\n" ++
                "  RED subcommand DER [options] [subarg]  sub description\n" ++
                "  RED help DER [command]                 display help for command\n",
        },
        .{
            "style_command_text",
            "Usage: RED program DER [options] [command] <file>" ++ plain[("Usage: program " ++
                "[options] [command] <file>").len..],
        },
    };
    inline for (cases) |case| {
        var program: Command = .{};
        defer program.deinit(gpa);

        try declare_style_program(gpa, &program);
        @field(program.help_configuration, case[0]) = red;
        program.help_configuration.display_width = red_display_width;
        const text = try program.help_information(gpa, .{});
        defer gpa.free(text);

        try testing.expectEqualStrings(case[1], text);
    }

    var unstyled: Command = .{};
    defer unstyled.deinit(gpa);

    try declare_style_program(gpa, &unstyled);
    const unstyled_text = try unstyled.help_information(gpa, .{});
    defer gpa.free(unstyled_text);

    try testing.expectEqualStrings(plain, unstyled_text);
}

//
// Styles command text with `red` and records the call in the `bool` that `help.context` points
// to, so a test can tell the style function ran.
//
fn red_and_record(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    const is_called: *bool = @ptrCast(@alignCast(help.context.?));
    is_called.* = true;
    return red(gpa, help, text);
}

//
// Goal: help keeps the colour a style adds only when the output shows colour; otherwise the
// output's `strip_color` removes it, and the style function is still called.
// Method: the "overrides of color methods" cases of help.style.test.js, writing help to a
// collecting writer.
//
test "style and output colour" {
    const gpa = testing.allocator;
    for ([_]bool{ true, false }) |has_colors| {
        var test_output: TestOutput = .init(gpa);
        defer test_output.deinit();

        var is_called = false;
        var program: Command = .{
            ._name = "program",
            ._description = "program description",
            .output = test_output.configuration(),
        };
        defer program.deinit(gpa);

        _ = program.argument(gpa, "<file>", "arg description", .{});
        if (has_colors) {
            program.output.get_out_has_colors = .{
                .get_fn = colors_on,
            };
        } else {
            program.output.get_out_has_colors = .{
                .get_fn = colors_off,
            };
        }
        program.output.strip_color = .{
            .strip_fn = strip_red,
        };
        program.help_configuration.context = &is_called;
        program.help_configuration.style_command_text = red_and_record;
        program.help_configuration.display_width = red_display_width;
        try program.output_help(gpa, .{});

        const is_red = std.mem.indexOf(u8, test_output.out.written(), "RED program DER") != null;
        try testing.expectEqual(has_colors, is_red);
        try testing.expect(is_called);
    }
}

//
// Declares a program with every part help lists, then formats the help of the program and of a
// subcommand that shows global options, for the allocation failure test.
//
fn format_everything(gpa: Allocator) !void {
    var program: Command = .{
        ._name = "program",
        ._description = "program description",
    };
    defer program.deinit(gpa);

    program.help_configuration.show_global_options = true;
    program.help_configuration.sort_subcommands = true;
    _ = program.argument(gpa, "<file>", "the file", .{});
    _ = program.option(gpa, "-v, --verbose", "more output", .{});
    const sub = program.command(gpa, "sub <name>", .{});
    _ = sub.description("a subcommand");
    _ = sub.alias(gpa, "s");
    _ = sub.option(gpa, "--fast", "go fast", .{});
    try program.check_definition();

    const program_text = try format_at_80(gpa, &program);
    defer gpa.free(program_text);

    const sub_text = try format_at_80(gpa, sub);
    defer gpa.free(sub_text);
}

//
// Goal: a failed allocation anywhere while laying out help, including while making the help
// command, leaks no memory.
// Method: make each allocation fail in turn; the checker fails on any leak.
//
test "format help frees everything when an allocation fails" {
    try testing.checkAllAllocationFailures(testing.allocator, format_everything, .{});
}

//
// Lists a subcommand whose argument name is long enough that writing it needs more memory, for
// the allocation failure test.
//
fn subcommand_term_with_long_argument(gpa: Allocator) !void {
    var program: Command = .{
        ._name = "program",
    };
    defer program.deinit(gpa);

    _ = program.argument(gpa, "<" ++ "a" ** 300 ++ ">", "", .{});
    try program.check_definition();
    const helper: Help = .{};
    const term = try helper.subcommand_term(gpa, &helper, &program);
    defer gpa.free(term);

    try testing.expectEqualStrings("program <" ++ "a" ** 300 ++ ">", term);
}

//
// Goal: a failed allocation while writing a subcommand term, including while writing an argument
// name, leaks no memory.
// Method: make each allocation fail in turn; the checker fails on any leak.
//
test "subcommand term frees its result when an allocation fails" {
    try testing.checkAllAllocationFailures(
        testing.allocator,
        subcommand_term_with_long_argument,
        .{},
    );
}

//
// Goal: the building blocks `format_help` uses work on their own: a list gets a heading and a
// blank line, items are grouped under their headings in first-seen order, options compare by
// short flag else long flag, and descriptions join with their extra details.
// Method: call each on small inputs.
//
test "format help building blocks" {
    const gpa = testing.allocator;
    const helper: Help = .{};

    const lines = try helper.format_item_list(gpa, &helper, "Things:", &.{ "  a", "  b" });
    defer help_module.free_line_slice(gpa, lines);

    try testing.expectEqual(@as(usize, 4), lines.len);
    try testing.expectEqualStrings("Things:", lines[0]);
    try testing.expectEqualStrings("  b", lines[2]);
    try testing.expectEqualStrings("", lines[3]);
    const none = try helper.format_item_list(gpa, &helper, "Things:", &.{});
    defer help_module.free_line_slice(gpa, none);

    try testing.expectEqual(@as(usize, 0), none.len);

    const zeta = try Option.create(gpa, "--zeta", "");
    defer zeta.destroy(gpa);

    const beta = try Option.create(gpa, "-b, --beta", "");
    defer beta.destroy(gpa);

    const alpha = try Option.create(gpa, "--alpha", "");
    defer alpha.destroy(gpa);

    alpha.help_group_heading = "First:";
    try testing.expectEqualStrings("b", help_module.option_sort_key(beta));
    try testing.expectEqualStrings("zeta", help_module.option_sort_key(zeta));
    try testing.expectEqual(std.math.Order.lt, helper.compare_options(&helper, beta, zeta));
    try testing.expect(help_module.is_option_less(&helper, alpha, beta));
    try testing.expectEqual(@as(usize, "-b, --beta".len), try help_module.widest_option_term(
        gpa,
        &helper,
        &.{ zeta, beta, alpha },
    ));

    const items = [_]help_module.HelpItem{
        .{ .option = zeta },
        .{ .option = alpha },
        .{ .option = beta },
    };
    var groups = try helper.group_items(
        gpa,
        &helper,
        &items,
        items[0..2],
        help_module.option_group_heading,
    );
    defer help_module.free_help_groups(gpa, &groups);

    try testing.expectEqualStrings("Options:", groups.keys()[0]);
    try testing.expectEqualStrings("First:", groups.keys()[1]);
    try testing.expectEqual(@as(usize, 1), groups.values()[0].items.len);

    var first: Command = .{
        ._name = "apple",
    };
    var second: Command = .{
        ._name = "Banana",
    };
    try testing.expect(help_module.is_command_less({}, &first, &second));
    try testing.expectEqualStrings(
        "Commands:",
        help_module.command_group_heading(.{ .command = &first }),
    );

    const joined = try help_module.join_description(gpa, "text", "default: 1");
    defer gpa.free(joined);

    try testing.expectEqualStrings("text (default: 1)", joined);
    const indented = try help_module.indent_lines(gpa, "a\nb", 2);
    defer gpa.free(indented);

    try testing.expectEqualStrings("a\n  b", indented);
    try testing.expect(help_module.is_argument_word("<file>"));
    try testing.expect(help_module.is_argument_word("[file]"));
    try testing.expect(!help_module.is_argument_word("file"));
    try testing.expect(!help_module.is_argument_word(""));
}

//
// Goal: box_wrap breaks at Unicode whitespace and measures in UTF-16 code units, as
// commander.js `Help.boxWrap` does with `\s` and string lengths.
// Method: wrap text with a no-break space, with an ideographic space and with emoji at width 40
// and compare with what node prints for the same calls.
//
test "box_wrap treats Unicode as JavaScript does" {
    const gpa = testing.allocator;
    try expect_wrapped(gpa, "X" ** 20 ++ "\u{a0}" ++ "Y" ** 20, 40, "X" ** 20 ++ "\n" ++ "Y" ** 20);
    const ideographic = "X" ** 20 ++ "\u{3000}" ++ "Y" ** 19;
    try expect_wrapped(gpa, ideographic, 40, ideographic);
    try expect_wrapped(gpa, "😀" ** 19 ++ " ab", 40, "😀" ** 19 ++ "\nab");
    try expect_wrapped(gpa, "😀" ** 19 ++ " a", 40, "😀" ** 19 ++ " a");
}
