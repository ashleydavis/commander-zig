//
// Options that cannot be used together. A conflict comes from values given on the command line or
// in an environment variable, while defaults are left out, and a negated option conflicts the
// same as its positive option. It is the Zig port of the commander.js example
// options-conflicts.js.
//
//   $ options_conflicts pay --cash --credit-card
//   error: option '--cash' cannot be used with option '--credit-card'
//
//   $ options_conflicts source
//   Running server on port: 80
//
//   $ options_conflicts source --interactive
//   What do you want to do today?
//
//   $ options_conflicts source --port 8080 --interactive
//   error: option '--interactive' cannot be used with option '-p, --port <number>'
//
//   $ PORT=8080 options_conflicts source --interactive
//   error: option '--interactive' cannot be used with environment variable 'PORT'
//
//   $ options_conflicts paint --colour=red --summer
//   error: option '--summer' cannot be used with option '--colour <shade>'
//
//   $ options_conflicts paint --no-colour --autumn
//   error: option '--autumn' cannot be used with option '--no-colour'
//
//   $ options_conflicts paint --autumn
//   Painting colour is autumn
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the `pay`, `source` and `paint` subcommands, parses the command line with the process
// environment and runs the chosen subcommand. Exits with the code commander chose when the parse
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

    //
    // A conflict names the attribute name of the other option, which is camel-cased.
    //
    _ = program.command(gpa, "pay", .{})
        .option(gpa, "--cash", "", .{
            .conflicts = &.{"creditCard"},
        })
        .option(gpa, "--credit-card", "", .{})
        .action(.{
            .action_fn = pay_action,
        });

    _ = program.command(gpa, "source", .{})
        .option(gpa, "-p, --port <number>", "port number for server", .{
            .default = .{
                .integer = 80,
            },
            .env = "PORT",
        })
        .option(gpa, "--interactive", "prompt for user input instead of listening to a port", .{
            .conflicts = &.{"port"},
        })
        .action(.{
            .action_fn = source_action,
        });

    //
    // `--no-colour` shares the attribute name `colour` with `--colour`, so conflicting with
    // `colour` covers both.
    //
    _ = program.command(gpa, "paint", .{})
        .option(gpa, "--summer", "use a mixture of summer colors", .{
            .conflicts = &.{ "autumn", "colour" },
        })
        .option(gpa, "--autumn", "use a mixture of autumn colors", .{
            .conflicts = &.{ "summer", "colour" },
        })
        .option(gpa, "--colour <shade>", "use a single solid colour", .{})
        .option(gpa, "--no-colour", "leave surface natural", .{})
        .action(.{
            .action_fn = paint_action,
        });

    _ = try program.parse(gpa, argv, .{
        .environ_map = init.environ_map,
    });
}

//
// Runs `pay`: prints the payment method chosen with `--cash` or `--credit-card`.
//
pub fn pay_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 0);

    const writer = command.output.out.?;
    if (command.get_option_value("cash") != null) {
        try writer.writeAll("Paying by cash\n");
    } else {
        if (command.get_option_value("creditCard") != null) {
            try writer.writeAll("Paying by credit card\n");
        } else {
            try writer.writeAll("Payment method unknown\n");
        }
    }
    try writer.flush();
}

//
// Runs `source`: prints a prompt for `--interactive`, otherwise the port the server would use.
//
pub fn source_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 0);

    const writer = command.output.out.?;
    if (command.get_option_value("interactive") != null) {
        try writer.writeAll("What do you want to do today?\n");
    } else {
        try writer.writeAll("Running server on port: ");
        switch (command.get_option_value("port").?) {
            .integer => |port| {
                try writer.print("{d}\n", .{port});
            },
            .string => |port| {
                try writer.print("{s}\n", .{port});
            },
            else => unreachable,
        }
    }
    try writer.flush();
}

//
// Runs `paint`: prints the colour chosen with `--colour`, `--no-colour`, `--summer` or
// `--autumn`.
//
pub fn paint_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 0);

    var colour: []const u8 = "not specified";
    if (command.get_option_value("colour")) |colour_value| {
        switch (colour_value) {
            .boolean => |is_coloured| {
                assert(!is_coloured);
                colour = "natural";
            },
            .string => |shade| {
                colour = shade;
            },
            else => unreachable,
        }
    } else {
        if (command.get_option_value("summer") != null) {
            colour = "summer";
        } else {
            if (command.get_option_value("autumn") != null) {
                colour = "autumn";
            }
        }
    }
    const writer = command.output.out.?;
    try writer.print("Painting colour is {s}\n", .{colour});
    try writer.flush();
}

test {
    _ = @import("options_conflicts.test.zig");
}
