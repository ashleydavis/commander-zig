//
// Help groups: options and subcommands listed under their own headings. It shows the two ways to
// set the heading, and how to move the built-in help and version options and the help command. It
// is the Zig port of the commander.js example help-groups.js.
//
//   $ help_groups help docker1
//   Usage: help_groups docker1 [options] [command]
//
//   help groups created using .optionsGroup() and .commandsGroup()
//
//   Options:
//     -h, --hostname <name>  container host name
//     -p, --port <number>    container port number
//     --help                 display help for command
//
//   Development Options:
//     -d, --debug            add extra trace information
//     -w, --watch            run and relaunch service on file changes
//
//   Commands:
//     run                    create and run a new container from an image
//     exec                   execute a command in a running container
//     help [command]         display help for command
//
//   Management Commands:
//     images                 manage images
//     volumes                manage volumes
//
//   $ help_groups help docker2
//   Usage: help_groups docker2 [options] [command]
//
//   help groups created using .helpGroup()
//
//   Options:
//     -h, --hostname <name>  container host name
//     -p, --port <number>    container port number
//     --help                 display help for command
//
//   Development Options:
//     -d, --debug            add extra trace information
//     -w, --watch            run and relaunch service on file changes
//
//   Commands:
//     run                    create and run a new container from an image
//     exec                   execute a command in a running container
//     help [command]         display help for command
//
//   Management Commands:
//     images                 manage images
//     volumes                manage volumes
//
//   $ help_groups help built-in
//   Usage: help_groups built-in [options]
//
//   help groups for help and version
//
//   Built-in Options:
//     -V, --version   output the version number
//     -h, --help      display help for command
//
//   Built-in Commands:
//     help [command]  display help for command
//

const std = @import("std");
const commander = @import("commander");

//
// The heading of the development options in both docker subcommands. Both use it, so they list
// those options together under the same heading.
//
const dev_options_heading = "Development Options:";

//
// The heading of the management subcommands in both docker subcommands, for the same reason.
//
const management_commands_heading = "Management Commands:";

//
// Declares the three subcommands with their help groups, then parses the command line. Exits with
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

    program.output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
    };


    const docker1 = program.command(gpa, "docker1", .{})
        .description("help groups created using .optionsGroup() and .commandsGroup()")
        .option(gpa, "-h, --hostname <name>", "container host name", .{})
        .option(gpa, "-p, --port <number>", "container port number", .{})
        .options_group(dev_options_heading)
        .option(gpa, "-d, --debug", "add extra trace information", .{})
        .option(gpa, "-w, --watch", "run and relaunch service on file changes", .{});

    _ = docker1.command(gpa, "run", .{})
        .description("create and run a new container from an image");
    _ = docker1.command(gpa, "exec", .{}).description("execute a command in a running container");

    _ = docker1.commands_group(management_commands_heading);
    _ = docker1.command(gpa, "images", .{}).description("manage images");
    _ = docker1.command(gpa, "volumes", .{}).description("manage volumes");

    const docker2 = program.command(gpa, "docker2", .{})
        .description("help groups created using .helpGroup()")
        .option(gpa, "-h, --hostname <name>", "container host name", .{})
        .option(gpa, "-p, --port <number>", "container port number", .{})
        .option(gpa, "-d, --debug", "add extra trace information", .{
            .help_group = dev_options_heading,
        })
        .option(gpa, "-w, --watch", "run and relaunch service on file changes", .{
            .help_group = dev_options_heading,
        });

    _ = docker2.command(gpa, "run", .{})
        .description("create and run a new container from an image");
    _ = docker2.command(gpa, "exec", .{}).description("execute a command in a running container");

    _ = docker2.command(gpa, "images", .{})
        .description("manage images")
        .help_group(management_commands_heading);
    _ = docker2.command(gpa, "volumes", .{})
        .description("manage volumes")
        .help_group(management_commands_heading);

    //
    // The built-in help and version options and help command take the group headings set when
    // they are configured.
    //
    _ = program.command(gpa, "built-in", .{})
        .description("help groups for help and version")
        .options_group("Built-in Options:")
        .version(gpa, "v2.3.4", .{})
        .help_option(gpa, .{
            .flags = "-h, --help",
        })
        .commands_group("Built-in Commands:")
        .help_command(gpa, .{
            .name_and_args = "help [command]",
        });

    _ = try program.parse(gpa, init.io, argv, .{});
}

test {
    _ = @import("help_groups.test.zig");
}
