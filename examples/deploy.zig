//
// A deployment tool with a program option its subcommands read, a subcommand with an alias, and
// extra help text on a subcommand. It is the Zig port of the commander.js example deploy.
//
//   $ deploy --help
//   Usage: deploy [options] [command]
//
//   Options:
//     -V, --version               output the version number
//     -c, --config <path>         set config path (default: "./deploy.conf")
//     -h, --help                  display help for command
//
//   Commands:
//     setup [options] [env]       run setup commands for all envs
//     exec|ex [options] <script>  execute the given remote cmd
//     help [command]              display help for command
//
//   $ deploy setup
//   read config from ./deploy.conf
//   setup for all env(s) with normal mode
//
//   $ deploy setup prod -s fast
//   read config from ./deploy.conf
//   setup for prod env(s) with fast mode
//
//   $ deploy exec --help
//   Usage: deploy exec|ex [options] <script>
//
//   execute the given remote cmd
//
//   Options:
//     -e, --exec_mode <mode>  Which exec mode to use (default: "fast")
//     -h, --help              display help for command
//
//   Examples:
//     $ deploy exec sequential
//     $ deploy exec async
//
//   $ deploy -c my.conf ex async
//   read config from my.conf
//   exec "async" using fast mode and config my.conf
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the program options and the `setup` and `exec` subcommands, parses the command line
// and runs the chosen subcommand. Exits with the code commander chose when the parse stops for
// help, the version or an error.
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
        .name("deploy")
        .version(gpa, "0.0.1", .{})
        .option(gpa, "-c, --config <path>", "set config path", .{
            .default = .{
                .string = "./deploy.conf",
            },
        });

    _ = program.command(gpa, "setup [env]", .{})
        .description("run setup commands for all envs")
        .option(gpa, "-s, --setup_mode <mode>", "Which setup mode to use", .{
            .default = .{
                .string = "normal",
            },
        })
        .action(.{
            .action_fn = setup_action,
        });

    _ = program.command(gpa, "exec <script>", .{})
        .alias(gpa, "ex")
        .description("execute the given remote cmd")
        .option(gpa, "-e, --exec_mode <mode>", "Which exec mode to use", .{
            .default = .{
                .string = "fast",
            },
        })
        .action(.{
            .action_fn = exec_action,
        })
        .add_help_text(gpa, .after, .{
            .text = "\nExamples:\n  $ deploy exec sequential\n  $ deploy exec async",
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Runs `setup`: prints the config path from the program option and the environment and mode it
// would set up. The environment is `all` when none is given.
//
pub fn setup_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 1);

    var env: []const u8 = "all";
    if (command.processed_args.items[0]) |env_value| {
        env = env_value.string;
    }
    const config = command.parent.?.get_option_value("config").?.string;
    const setup_mode = command.get_option_value("setup_mode").?.string;
    const writer = command.output.out.?;
    try writer.print("read config from {s}\n", .{config});
    try writer.print("setup for {s} env(s) with {s} mode\n", .{ env, setup_mode });
    try writer.flush();
}

//
// Runs `exec`: prints the config path from the program option and the script and mode it would
// execute.
//
pub fn exec_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 1);

    const script = command.processed_args.items[0].?.string;
    const config = command.parent.?.get_option_value("config").?.string;
    const exec_mode = command.get_option_value("exec_mode").?.string;
    const writer = command.output.out.?;
    try writer.print("read config from {s}\n", .{config});
    try writer.print(
        "exec \"{s}\" using {s} mode and config {s}\n",
        .{ script, exec_mode, config },
    );
    try writer.flush();
}

test {
    _ = @import("deploy.test.zig");
}
