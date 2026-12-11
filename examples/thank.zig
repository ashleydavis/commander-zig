//
// An action handler that reads the command-argument, the options and the command itself. It is
// the Zig port of the commander.js example thank.js, which the commander.js README uses for its
// "Action handler" section. The `--debug` line goes to the error output.
//
//   $ thank John
//   Thank-you John
//
//   $ thank Doe --title Mr
//   Thank-you Mr Doe
//
//   $ thank --debug Doe --title Mr
//   Called thank with options { debug: true, title: 'Mr' }
//   Thank-you Mr Doe
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the argument and options, parses the command line and runs the action. Exits with the
// code commander chose when the parse stops for help or an error.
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
    _ = program
        .argument(gpa, "<name>", "", .{})
        .option(gpa, "-t, --title <honorific>", "title to use before name", .{})
        .option(gpa, "-d, --debug", "display some debugging", .{})
        .action(.{
            .action_fn = thank_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Thanks the person named by the argument, with their title when `--title` is given. With
// `--debug` it first writes the command name and option values to the error output.
//
pub fn thank_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 1);

    if (command.get_option_value("debug") != null) {
        const err_writer = command.output.err.?;
        try err_writer.print("Called {s} with options ", .{command.get_name()});
        try write_js_options(err_writer, command.opts());
        try err_writer.writeByte('\n');
        try err_writer.flush();
    }
    const name = command.processed_args.items[0].?.string;
    const writer = command.output.out.?;
    try writer.writeAll("Thank-you ");
    if (command.get_option_value("title")) |title| {
        try writer.print("{s} ", .{title.string});
    }
    try writer.print("{s}\n", .{name});
    try writer.flush();
}

//
// Writes the option values the way `console.log` shows the object commander.js `opts()` returns,
// such as `{ debug: true, title: 'Mr' }`, so the output matches the commander.js example.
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
        try writer.print("{s}: ", .{entry.key_ptr.*});
        switch (entry.value_ptr.*) {
            .boolean => |boolean| {
                if (boolean) {
                    try writer.writeAll("true");
                } else {
                    try writer.writeAll("false");
                }
            },
            .string => |text| {
                try writer.print("'{s}'", .{text});
            },
            else => unreachable,
        }
        index += 1;
    }
    try writer.writeAll(" }");
    assert(index == values.count());
}

test {
    _ = @import("thank.test.zig");
}
