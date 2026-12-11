//
// A default subcommand, which runs when the command line names no subcommand. It is the Zig port
// of the commander.js example defaultCommand.js.
//
//   $ default_command build
//   build
//
//   $ default_command serve -p 8080
//   server on port 8080
//
//   $ default_command -p 443
//   server on port 443
//
//   $ default_command --help
//   Usage: default_command [options] [command]
//
//   Options:
//     -h, --help       display help for command
//
//   Commands:
//     build            build web site for deployment
//     deploy           deploy web site to production
//     serve [options]  launch web server
//     help [command]   display help for command
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the subcommands, with `serve` as the default, parses the command line and runs the
// chosen one. Exits with the code commander chose when the parse stops for help or an error.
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

    _ = program.command(gpa, "build", .{})
        .description("build web site for deployment")
        .action(.{
            .action_fn = print_name_action,
        });

    _ = program.command(gpa, "deploy", .{})
        .description("deploy web site to production")
        .action(.{
            .action_fn = print_name_action,
        });

    _ = program.command(gpa, "serve", .{
        .is_default = true,
    })
        .description("launch web server")
        .option(gpa, "-p,--port <port_number>", "web port", .{})
        .action(.{
            .action_fn = serve_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Runs `build` or `deploy`: prints the name of the command.
//
pub fn print_name_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 0);

    const writer = command.output.out.?;
    try writer.print("{s}\n", .{command.get_name()});
    try writer.flush();
}

//
// Runs `serve`: prints the port, or `undefined` when none was given, as the commander.js example
// does.
//
pub fn serve_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 0);

    var port: []const u8 = "undefined";
    if (command.get_option_value("port")) |port_value| {
        port = port_value.string;
    }
    const writer = command.output.out.?;
    try writer.print("server on port {s}\n", .{port});
    try writer.flush();
}

test {
    _ = @import("default_command.test.zig");
}
