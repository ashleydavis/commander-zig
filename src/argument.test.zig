//
// Tests for argument.zig.
//

const std = @import("std");
const arg_parser_module = @import("arg_parser.zig");
const argument_module = @import("argument.zig");
const value_module = @import("value.zig");

const Allocator = std.mem.Allocator;
const Argument = argument_module.Argument;

//
// A declared argument name and what `Argument.create` makes of it.
//
const NameCase = struct {
    //
    // The name as declared, such as `<file...>`.
    //
    declared_name: []const u8,

    //
    // The name without brackets or dots.
    //
    name: []const u8,

    //
    // Whether the argument is expected to be required.
    //
    required: bool,

    //
    // Whether the argument is expected to be variadic.
    //
    variadic: bool,

    //
    // How usage is expected to show the argument.
    //
    usage: []const u8,
};

//
// Goal: brackets set whether the argument is required, a bare name is required, and `...` makes
// it variadic, as the commander.js `Argument` constructor does. Usage shows each form back.
// Method: create an argument from each form, check its fields and write its usage name.
//
test "Argument.create reads the declared name" {
    const gpa = std.testing.allocator;
    const cases = [_]NameCase{
        .{
            .declared_name = "<file>",
            .name = "file",
            .required = true,
            .variadic = false,
            .usage = "<file>",
        },
        .{
            .declared_name = "[file]",
            .name = "file",
            .required = false,
            .variadic = false,
            .usage = "[file]",
        },
        .{
            .declared_name = "file",
            .name = "file",
            .required = true,
            .variadic = false,
            .usage = "<file>",
        },
        .{
            .declared_name = "<files...>",
            .name = "files",
            .required = true,
            .variadic = true,
            .usage = "<files...>",
        },
        .{
            .declared_name = "[files...]",
            .name = "files",
            .required = false,
            .variadic = true,
            .usage = "[files...]",
        },
        .{
            .declared_name = "files...",
            .name = "files",
            .required = true,
            .variadic = true,
            .usage = "<files...>",
        },
    };
    for (cases) |case| {
        const argument = try Argument.create(gpa, case.declared_name, "input files");
        defer argument.destroy(gpa);

        try std.testing.expectEqualStrings(case.name, argument.name);
        try std.testing.expectEqualStrings("input files", argument.description);
        try std.testing.expectEqual(case.required, argument.required);
        try std.testing.expectEqual(case.variadic, argument.variadic);
        try std.testing.expectEqual(@as(?value_module.Value, null), argument.default_value);
        try std.testing.expect(argument.parser == null);
        try std.testing.expect(argument.arg_choices == null);
        try std.testing.expect(!argument.arg_choices_checked);

        var buffer: [32]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        try argument_module.write_human_readable_arg_name(&writer, argument);
        try std.testing.expectEqualStrings(case.usage, writer.buffered());
    }
}

//
// Creates and destroys an argument, for the allocation failure test.
//
fn create_and_destroy(gpa: Allocator) !void {
    const argument = try Argument.create(gpa, "<file>", "");
    defer argument.destroy(gpa);

    try std.testing.expectEqualStrings("file", argument.name);
}

//
// Goal: a failed allocation in `create` is returned and leaks no memory.
// Method: make each allocation fail in turn; the checker fails on any leak.
//
test "Argument.create returns the error when an allocation fails" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, create_and_destroy, .{});
}

//
// Goal: each setting method changes its field and returns the argument so calls chain, as in
// the commander.js test argument.chain.test.js.
// Method: call each method on one argument, checking the returned pointer and the field.
//
test "Argument setting methods chain and set their fields" {
    const gpa = std.testing.allocator;

    const argument = try Argument.create(gpa, "[size]", "");
    defer argument.destroy(gpa);

    try std.testing.expectEqual(argument, argument.default(.{
        .string = "small",
    }, "a small one"));
    try std.testing.expectEqualStrings("small", argument.default_value.?.string);
    try std.testing.expectEqualStrings("a small one", argument.default_value_description.?);

    try std.testing.expectEqual(argument, argument.arg_required());
    try std.testing.expect(argument.required);
    try std.testing.expectEqual(argument, argument.arg_optional());
    try std.testing.expect(!argument.required);

    const sizes = [_][]const u8{ "small", "large" };
    try std.testing.expectEqual(argument, argument.choices(&sizes));
    try std.testing.expectEqual(@as(usize, 2), argument.arg_choices.?.len);
    try std.testing.expect(argument.arg_choices_checked);

    try std.testing.expectEqual(argument, argument.arg_parser(arg_parser_module.integer));
    try std.testing.expectEqual(
        arg_parser_module.integer.parse_fn,
        argument.parser.?.parse_fn,
    );
    try std.testing.expect(!argument.arg_choices_checked);
}

//
// Goal: `choices` replaces a parser set earlier, so the choices check is used, as in
// commander.js where `choices` sets `parseArg`.
// Method: set a parser and then choices, and check the parser is gone and the check is on.
//
test "Argument.choices replaces an earlier parser" {
    const gpa = std.testing.allocator;

    const argument = try Argument.create(gpa, "<size>", "");
    defer argument.destroy(gpa);

    _ = argument.arg_parser(arg_parser_module.integer);
    _ = argument.choices(&.{"small"});
    try std.testing.expect(argument.parser == null);
    try std.testing.expect(argument.arg_choices_checked);
}

//
// Goal: `configure` applies every setting, with a parser winning over choices, as a later
// `argParser` does in commander.js.
// Method: configure an argument with a default, its description, choices and a parser.
//
test "Argument.configure applies every setting" {
    const gpa = std.testing.allocator;

    const argument = try Argument.create(gpa, "[port]", "");
    defer argument.destroy(gpa);

    const ports = [_][]const u8{ "80", "443" };
    argument.configure(.{
        .default = .{
            .integer = 80,
        },
        .default_description = "the web port",
        .parser = arg_parser_module.integer,
        .choices = &ports,
    });
    try std.testing.expectEqual(@as(i64, 80), argument.default_value.?.integer);
    try std.testing.expectEqualStrings("the web port", argument.default_value_description.?);
    try std.testing.expectEqual(@as(usize, 2), argument.arg_choices.?.len);
    try std.testing.expect(argument.parser != null);
    try std.testing.expect(!argument.arg_choices_checked);
}

//
// Goal: `configure` with only a default description sets that text and leaves the default
// missing, and with choices alone turns the choices check on.
// Method: configure one argument with a description and choices, and another with nothing.
//
test "Argument.configure with a description and no default" {
    const gpa = std.testing.allocator;

    const described = try Argument.create(gpa, "[mode]", "");
    defer described.destroy(gpa);

    described.configure(.{
        .default_description = "the configured mode",
        .choices = &.{ "fast", "slow" },
    });
    try std.testing.expectEqual(@as(?value_module.Value, null), described.default_value);
    try std.testing.expectEqualStrings(
        "the configured mode",
        described.default_value_description.?,
    );
    try std.testing.expect(described.arg_choices_checked);
    try std.testing.expect(described.parser == null);

    const plain = try Argument.create(gpa, "[mode]", "");
    defer plain.destroy(gpa);

    plain.configure(.{});
    try std.testing.expectEqual(@as(?value_module.Value, null), plain.default_value);
    try std.testing.expectEqual(@as(?[]const u8, null), plain.default_value_description);
    try std.testing.expect(plain.arg_choices == null);
}

//
// Goal: usage writing reports the writer's error when the name does not fit.
// Method: write a usage name into a buffer too small for it.
//
test "write_human_readable_arg_name returns the writer error" {
    const gpa = std.testing.allocator;

    const argument = try Argument.create(gpa, "<filename>", "");
    defer argument.destroy(gpa);

    var buffer: [4]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try std.testing.expectError(
        error.WriteFailed,
        argument_module.write_human_readable_arg_name(&writer, argument),
    );
}
