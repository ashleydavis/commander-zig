//
// Listing subcommands in help with their usage, so a subcommand with a custom usage shows it.
// By default the list shows a usage built from the declaration. It is the Zig port of the
// commander.js example help-subcommands-usage.js, and replaces `subcommand_term` as that example
// replaces `subcommandTerm`. See also configure_help.zig, which lists subcommands by name alone.
//
//   $ help_subcommands_usage help
//   Usage: help_subcommands_usage [options] [command]
//
//   Options:
//     -h, --help                            display help for command
//
//   Commands:
//     make -root ROOTDIR [-abc] <FILENAME>  example command with custom usage
//     serve [options] <SERVICE>             example command with default simple
//                                           usage
//     help [command]                        display help for command
//

const std = @import("std");
const commander = @import("commander");
const output_color = @import("output_color.zig");

const assert = std.debug.assert;

//
// Declares the subcommands, one with a custom usage, and makes help list each with its usage,
// then parses the command line. Exits with the code commander chose when the parse stops for help
// or an error.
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

    //
    // With what `read_terminal_output` finds and the colour the environment gives, the help width
    // and colour are those of the real outputs, as commander.js does.
    //
    program.output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
        .color = output_color.output_color(init.environ_map),
    };
    try commander.read_terminal_output(init.io, &program.output);
    _ = program.configure_help(.{
        .subcommand_term = subcommand_with_usage,
    });

    _ = program.command(gpa, "make <FILENAME>", .{})
        .usage("-root ROOTDIR [-abc] <FILENAME>")
        .required_option(gpa, "--root <ROOTDIR>", "", .{})
        .option(gpa, "-a", "", .{})
        .option(gpa, "-b", "", .{})
        .option(gpa, "-c", "", .{})
        .summary("example command with custom usage")
        .description("this full description is  displayed in the full help and not " ++
            "in the list of subcommands");

    _ = program.command(gpa, "serve <SERVICE>", .{})
        .option(gpa, "--port <PORTNUMBER>", "", .{})
        .description("example command with default simple usage");

    _ = try program.parse(gpa, init.io, argv, .{});
}

//
// Returns a subcommand's name followed by its usage as the term help lists it by. Returns the
// text owned by the caller.
//
pub fn subcommand_with_usage(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    command: *commander.Command,
) anyerror![]u8 {
    assert(help.context == null);
    const usage = try command.get_usage(gpa);
    defer gpa.free(usage);

    return std.fmt.allocPrint(gpa, "{s} {s}", .{ command.get_name(), usage });
}

test {
    _ = @import("help_subcommands_usage.test.zig");
}
