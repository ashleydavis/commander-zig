//
// Configuring help: subcommands listed alphabetically, and by name only instead of with their
// arguments. It is the Zig port of the commander.js example configure-help.js, which the
// commander.js README uses for its "More configuration" section of help. As there, it sets
// `sort_subcommands` and replaces `subcommand_term`. The commander.js example declares its
// subcommands as stand-alone executable subcommands, which the Zig port does not support, so here
// they are declared as subcommands with the same names, arguments and descriptions.
//
//   $ configure_help --help
//   Usage: configure_help [options] [command]
//
//   Options:
//     --pond
//     --river
//     -h, --help  display help for command
//
//   Commands:
//     aardvark    medium-sized, burrowing, nocturnal mammal
//     beaver      large, semiaquatic rodent
//     help        display help for command
//     zebra       African equines with distinctive black-and-white striped coats
//

const std = @import("std");
const commander = @import("commander");
const output_color = @import("output_color.zig");

const assert = std.debug.assert;

//
// Configures help, declares the subcommands and options, then parses the command line. Exits with
// the code commander chose when the parse stops for help or an error.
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
        .sort_subcommands = true,
        .subcommand_term = subcommand_name_only,
    });

    _ = program.command(gpa, "zebra <herd-size>", .{})
        .description("African equines with distinctive black-and-white striped coats");
    _ = program.command(gpa, "aardvark [colour]", .{})
        .description("medium-sized, burrowing, nocturnal mammal");

    //
    // In the commander.js example the options end up on the program, because declaring a
    // stand-alone executable subcommand returns the program. Here `command` returns the
    // subcommand, so the options are declared on the program in their own chain and the help is
    // the same.
    //
    _ = program.command(gpa, "beaver", .{}).description("large, semiaquatic rodent");
    _ = program
        .option(gpa, "--pond", "", .{})
        .option(gpa, "--river", "", .{});

    _ = try program.parse(gpa, init.io, argv, .{});
}

//
// Returns a subcommand's name alone as the term help lists it by, in place of its name and
// arguments. Returns the name owned by the caller.
//
pub fn subcommand_name_only(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    command: *commander.Command,
) anyerror![]u8 {
    assert(help.context == null);
    assert(command.get_name().len > 0);
    return gpa.dupe(u8, command.get_name());
}

test {
    _ = @import("configure_help.test.zig");
}
