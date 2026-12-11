//
// Two ways to give every subcommand the same option: add it when each subcommand is made, or add
// it to every subcommand after they are all made. It is the Zig port of the commander.js example
// global-options-added.js, which subclasses `Command` and overrides `createCommand` for the first
// way. Here the program's `command_factory` makes each subcommand and adds the option. The help
// command is made the same way, so it has the option too, as in commander.js. For a program
// option that applies to its subcommands instead, see global_options_nested.zig.
//
//   $ global_options_added --help
//   Usage: global_options_added [options] [command]
//
//   Options:
//     -h, --help                display help for command
//
//   Commands:
//     print [options]
//     serve [options]
//     help [options] [command]  display help for command
//
//   $ global_options_added print --help
//   Usage: global_options_added print [options]
//
//   Options:
//     -v, --verbose  use verbose logging
//     --a4           Use A4 sized paper
//     -d, --debug
//     -h, --help     display help for command
//
//   $ global_options_added serve --help
//   Usage: global_options_added serve [options]
//
//   Options:
//     -v, --verbose        use verbose logging
//     -p, --port <number>  port number for server
//     -d, --debug
//     -h, --help           display help for command
//
//   $ global_options_added serve --debug --verbose
//   serve options: { debug: true, verbose: true }
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the `print` and `serve` subcommands, adds the shared options both ways, parses the
// command line and runs the chosen subcommand. Exits with the code commander chose when the parse
// stops for help or an error.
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
    program.command_factory = .{
        .create_fn = create_command_with_verbose,
    };

    _ = program.command(gpa, "print", .{})
        .option(gpa, "--a4", "Use A4 sized paper", .{})
        .action(.{
            .action_fn = print_options_action,
        });

    _ = program.command(gpa, "serve", .{})
        .option(gpa, "-p, --port <number>", "port number for server", .{})
        .action(.{
            .action_fn = print_options_action,
        });

    //
    // Options added after the subcommands are made come after their own options in help, unless
    // help sorts the options.
    //
    for (program.commands.items) |subcommand| {
        _ = subcommand.option(gpa, "-d, --debug", "", .{});
    }

    _ = try program.parse(gpa, argv, .{});
}

//
// Makes a subcommand with `Command.create` and adds the `-v, --verbose` option to it. Returns
// the subcommand owned by the caller. The option comes before the subcommand's own options in
// help, unless help sorts the options. The subcommand keeps the default factory, as the
// commander.js `createCommand` returns a plain `Command`.
//
pub fn create_command_with_verbose(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
    name: []const u8,
) commander.DefinitionError!*commander.Command {
    assert(context == null);
    assert(command.parent == null);
    const created = try commander.Command.create(gpa, name);
    errdefer created.destroy(gpa);

    _ = created.option(gpa, "-v, --verbose", "use verbose logging", .{});
    try created.check_definition();
    return created;
}

//
// Runs `print` or `serve`: prints the command name and its option values.
//
pub fn print_options_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 0);

    const writer = command.output.out.?;
    try writer.print("{s} options: ", .{command.get_name()});
    try write_js_options(writer, command.opts());
    try writer.writeByte('\n');
    try writer.flush();
}

//
// Writes the option values the way `console.log` shows the object commander.js `opts()` returns,
// such as `{ debug: true, port: '80' }`, so the output matches the commander.js example.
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
    _ = @import("global_options_added.test.zig");
}
