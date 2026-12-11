//
// An action handler that reads the command-arguments and options from the command it is passed.
// It is the Zig port of the commander.js example action-this.js, which the commander.js README
// uses for its "Action handler" section. There the action is a `function` and reads them from
// `this`; Zig has no `this`, and the `command` parameter of the action is the command `this` is
// in commander.js. The line goes to the error output.
//
//   $ action_this serve --port 8080 index.js
//   Run script index.js on port 8080
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the `serve` subcommand with its argument, option and action, then parses the command
// line. Exits with the code commander chose when the parse stops for help or an error.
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
    _ = program.command(gpa, "serve", .{})
        .argument(gpa, "<script>", "", .{})
        .option(gpa, "-p, --port <number>", "port number", .{
            .default = .{
                .string = "80",
            },
        })
        .action(.{
            .action_fn = serve_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Writes the script and port to the error output, reading them from `command`, the subcommand
// the action belongs to, as the commander.js action reads `this.args` and `this.opts()`.
//
pub fn serve_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.args.items.len >= 1);

    const port = command.get_option_value("port").?.string;
    const err_writer = command.output.err.?;
    try err_writer.print("Run script {s} on port {s}\n", .{ command.args.items[0], port });
    try err_writer.flush();
}

test {
    _ = @import("action_this.test.zig");
}
