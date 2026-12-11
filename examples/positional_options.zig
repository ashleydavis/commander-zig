//
// Positional options: program options are recognised only before the subcommand, so a subcommand
// can reuse their flags. It is the Zig port of the commander.js example positional-options.js.
//
//   $ positional_options upload test.js
//   Uploading test.js to port 80
//
//   $ positional_options -p upload test.js
//   Starting upload...
//   Uploading test.js to port 80
//   Finished upload
//
//   $ positional_options upload -p 8080 test.js
//   Uploading test.js to port 8080
//
//   $ positional_options -p upload -p 8080 test.js
//   Starting upload...
//   Uploading test.js to port 8080
//   Finished upload
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the program's `-p, --progress` and the `upload` subcommand's `-p, --port`, parses the
// command line and runs `upload`. Exits with the code commander chose when the parse stops for
// help or an error.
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
    _ = program.enable_positional_options(true).option(gpa, "-p, --progress", "", .{});

    _ = program.command(gpa, "upload <file>", .{})
        .option(gpa, "-p, --port <number>", "port number", .{
            .default = .{
                .integer = 80,
            },
        })
        .action(.{
            .action_fn = upload_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Runs `upload`: prints the file and port, with progress lines around it when the program's
// `--progress` is given.
//
pub fn upload_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 1);

    const program = command.parent.?;
    const is_progress_shown = program.get_option_value("progress") != null;
    const file = command.processed_args.items[0].?.string;
    const writer = command.output.out.?;
    if (is_progress_shown) {
        try writer.writeAll("Starting upload...\n");
    }
    try writer.print("Uploading {s} to port ", .{file});
    switch (command.get_option_value("port").?) {
        .integer => |port| {
            try writer.print("{d}\n", .{port});
        },
        .string => |port| {
            try writer.print("{s}\n", .{port});
        },
        else => unreachable,
    }
    if (is_progress_shown) {
        try writer.writeAll("Finished upload\n");
    }
    try writer.flush();
}

test {
    _ = @import("positional_options.test.zig");
}
