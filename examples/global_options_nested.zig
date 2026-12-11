//
// A program option that applies to its subcommands: the subcommand reads it with
// `opts_with_globals`, and its help lists it under "Global Options:". It is the Zig port of the
// commander.js example global-options-nested.js. For the same option added to every subcommand
// instead, see global_options_added.zig.
//
//   $ global_options_nested --global sub --local
//   {
//     opts: { local: true },
//     optsWithGlobals: { local: true, global: true }
//   }
//
//   $ global_options_nested sub --help
//   Usage: global_options_nested sub [options]
//
//   Options:
//     -l, --local
//     -h, --help    display help for command
//
//   Global Options:
//     -g, --global
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// The widest line `console.log` puts an object on before it puts each property on its own line.
// The JavaScript runtime uses this width, so matching its output needs the same one.
//
const js_line_width_max: usize = 80;

//
// Declares the program's `-g, --global` and the `sub` subcommand, parses the command line and runs
// `sub`. Exits with the code commander chose when the parse stops for help or an error.
//
pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const argv = try init.minimal.args.toSlice(init.arena.allocator());

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    var stderr_buffer: [4096]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(init.io, &stderr_buffer);

    var program: commander.Command = .{};
    defer program.deinit(gpa);

    program.output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
    };

    //
    // Subcommands copy the help configuration when they are made, so this goes first.
    //
    _ = program
        .configure_help(.{
            .show_global_options = true,
        })
        .option(gpa, "-g, --global", "", .{});

    _ = program.command(gpa, "sub", .{})
        .option(gpa, "-l, --local", "", .{})
        .action(.{
            .action_fn = print_option_values_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Runs `sub`: prints its own option values and the values including the program's, as the
// commander.js example prints an object holding `opts()` and `optsWithGlobals()`.
//
pub fn print_option_values_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    assert(command.parent != null);
    assert(command.processed_args.items.len == 0);
    _ = context;

    var with_globals = try command.opts_with_globals(gpa);
    defer with_globals.deinit(gpa);

    var opts_buffer: [256]u8 = undefined;
    var opts_text: std.Io.Writer = .fixed(&opts_buffer);
    try write_js_options(&opts_text, command.opts());
    var with_globals_buffer: [256]u8 = undefined;
    var with_globals_text: std.Io.Writer = .fixed(&with_globals_buffer);
    try write_js_options(&with_globals_text, &with_globals);

    const writer = command.output.out.?;
    try write_js_object(writer, &.{ "opts", "optsWithGlobals" }, &.{
        opts_text.buffered(),
        with_globals_text.buffered(),
    });
    try writer.writeByte('\n');
    try writer.flush();
}

//
// Writes an object with the property `keys` and their already-written `values` the way
// `console.log` does: on one line when it fits in `js_line_width_max`, otherwise with each
// property on its own indented line.
//
pub fn write_js_object(
    writer: *std.Io.Writer,
    keys: []const []const u8,
    values: []const []const u8,
) std.Io.Writer.Error!void {
    assert(keys.len == values.len);
    assert(keys.len > 0);

    //
    // `console.log` counts each property as `key: value`, adds two for each property and twelve
    // for the braces and spacing, and keeps the object on one line while that fits.
    //
    var width: usize = 12 + 2 * keys.len;
    for (keys, values) |key, value| {
        width += key.len + ": ".len + value.len;
    }
    if (width <= js_line_width_max) {
        try writer.writeAll("{ ");
        for (keys, values, 0..) |key, value, index| {
            if (index > 0) {
                try writer.writeAll(", ");
            }
            try writer.print("{s}: {s}", .{ key, value });
        }
        try writer.writeAll(" }");
    } else {
        try writer.writeAll("{\n");
        for (keys, values, 0..) |key, value, index| {
            if (index > 0) {
                try writer.writeAll(",\n");
            }
            try writer.print("  {s}: {s}", .{ key, value });
        }
        try writer.writeAll("\n}");
    }
}

//
// Writes the option values on one line the way `console.log` shows the object commander.js
// `opts()` returns, such as `{ local: true }`. This program's options are all flags.
//
pub fn write_js_options(
    writer: *std.Io.Writer,
    values: *const commander.OptionValueMap,
) std.Io.Writer.Error!void {
    if (values.count() == 0) {
        return writer.writeAll("{}");
    }
    try writer.writeAll("{ ");
    var iterator = values.iterator();
    var index: usize = 0;
    while (iterator.next()) |entry| {
        if (index > 0) {
            try writer.writeAll(", ");
        }
        assert(entry.value_ptr.* == .boolean);
        try writer.print("{s}: {}", .{ entry.key_ptr.*, entry.value_ptr.boolean });
        index += 1;
    }
    try writer.writeAll(" }");
    assert(index == values.count());
}

test {
    _ = @import("global_options_nested.test.zig");
}
