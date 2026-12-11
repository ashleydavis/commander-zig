//
// Command-arguments declared one at a time with descriptions, one required and one optional with
// a default. It is the Zig port of the commander.js example argument.js.
//
//   $ argument --help
//   Usage: connect [options] <server> [user]
//
//   Example program with argument descriptions
//
//   Arguments:
//     server      connect to the specified server
//     user        user account for connection (default: "guest")
//
//   Options:
//     -h, --help  display help for command
//
//   $ argument main.remote.site
//   server: main.remote.site
//   user: guest
//
//   $ argument main.remote.site admin
//   server: main.remote.site
//   user: admin
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the arguments, parses the command line and runs the action. Exits with the code
// commander chose when the parse stops for help or an error.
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
        .name("connect")
        .argument(gpa, "<server>", "connect to the specified server", .{})
        .argument(gpa, "[user]", "user account for connection", .{
            .default = .{
                .string = "guest",
            },
        })
        .description("Example program with argument descriptions")
        .action(.{
            .action_fn = connect_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Prints the server and the user account. The user has a default, so both always have a value.
//
pub fn connect_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 2);

    const server = command.processed_args.items[0].?.string;
    const user = command.processed_args.items[1].?.string;
    const writer = command.output.out.?;
    try writer.print("server: {s}\n", .{server});
    try writer.print("user: {s}\n", .{user});
    try writer.flush();
}

test {
    _ = @import("argument.test.zig");
}
