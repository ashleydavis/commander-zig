//
// Customising the commands a program makes: every subcommand added with `command` gets a
// `-t, --trace` option. It is the Zig port of the commander.js example custom-command-class.js,
// which subclasses `Command` and overrides `createCommand`. Here the program's `command_factory`
// makes each subcommand, adds the option, and gives the subcommand the same factory, as the
// subclass's `createCommand` returns another instance of the subclass. The program itself is
// made directly, so it has no `--trace`, as in commander.js.
//
// Each action prints the command, its operands and its option values the way the commander.js
// example's `console.log('opts: %o', ...)` does, for the strings and booleans these options hold.
//
//   $ custom_command_class --help
//   Usage: program [options] [command]
//
//   Options:
//     -v, --verbose
//     -h, --help                   display help for command
//
//   Commands:
//     serve [options] [params...]
//     build [options] <target>
//
//   $ custom_command_class serve --help
//   Usage: program serve [options] [params...]
//
//   Options:
//     -t, --trace          display extra information when run command
//     -p, --port <number>  port number
//     -h, --help           display help for command
//
//   $ custom_command_class serve -t -p 80 a b c
//   Called 'serve'
//   args: a,b,c
//   opts: { trace: true, port: '80' }
//
//   $ custom_command_class build --trace foo
//   Called 'build'
//   args: foo
//   opts: { trace: true }
//

const std = @import("std");
const commander = @import("commander");
const output_color = @import("output_color.zig");

const assert = std.debug.assert;

//
// Declares the program, its `serve` and `build` subcommands and their actions, then parses the
// command line. Exits with the code commander chose when the parse stops for help or an error.
//
pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const argv = try init.minimal.args.toSlice(init.arena.allocator());

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    var stderr_buffer: [4096]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(init.io, &stderr_buffer);

    var program: commander.Command = .{
        ._name = "program",
    };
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
    program.command_factory = .{
        .create_fn = create_command_with_trace,
    };
    _ = program
        .option(gpa, "-v, --verbose", "", .{})
        .action(inspect_command_action);

    _ = program.command(gpa, "serve [params...]", .{})
        .option(gpa, "-p, --port <number>", "port number", .{})
        .action(inspect_command_action);

    _ = program.command(gpa, "build <target>", .{}).action(inspect_command_action);

    _ = try program.parse(gpa, init.io, argv, .{});
}

//
// Makes a subcommand with `Command.create`, adds the `-t, --trace` option to it and gives it this
// factory, so its own subcommands get the option too. Returns the subcommand owned by the caller.
//
pub fn create_command_with_trace(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
    name: []const u8,
) commander.DefinitionError!*commander.Command {
    assert(context == null);
    const created = try commander.Command.create(gpa, name);
    errdefer created.destroy(gpa);

    created.command_factory = command.command_factory;
    _ = created.option(gpa, "-t, --trace", "display extra information when run command", .{});
    try created.check_definition();
    return created;
}

//
// Prints the name, operands and option values of the command that ran, as the commander.js
// example's `inspectCommand` does.
//
pub fn inspect_command_action(
    gpa: std.mem.Allocator,
    io: std.Io,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    _ = io;
    const writer = command.output.out.?;
    try writer.print("Called '{s}'\n", .{command.get_name()});
    try writer.writeAll("args: ");
    for (command.args.items, 0..) |arg, index| {
        if (index > 0) {
            try writer.writeByte(',');
        }
        try writer.writeAll(arg);
    }
    try writer.writeAll("\nopts: ");
    try write_js_options(writer, command.opts());
    try writer.writeByte('\n');
    try writer.flush();
}

//
// Writes option values as `console.log` writes an object with `%o`: `{}` when empty, otherwise
// `{ key: value, ... }`, with strings in single quotes.
//
pub fn write_js_options(
    writer: *std.Io.Writer,
    values: *const commander.OptionValueMap,
) std.Io.Writer.Error!void {
    if (values.count() == 0) {
        return writer.writeAll("{}");
    }
    try writer.writeAll("{ ");
    for (values.keys(), values.values(), 0..) |key, value, index| {
        if (index > 0) {
            try writer.writeAll(", ");
        }
        try writer.print("{s}: ", .{key});
        try write_js_value(writer, value);
    }
    try writer.writeAll(" }");
}

//
// Writes one option value as `console.log` writes it: a string in single quotes, a number or
// boolean as it is, and a list as `[ item, ..., [length]: count ]`, which `%o` adds.
//
pub fn write_js_value(writer: *std.Io.Writer, value: commander.Value) std.Io.Writer.Error!void {
    switch (value) {
        .boolean => |boolean| {
            try writer.print("{}", .{boolean});
        },
        .string => |text| {
            try writer.print("'{s}'", .{text});
        },
        .integer => |integer| {
            try writer.print("{d}", .{integer});
        },
        .float => |float| {
            try writer.print("{d}", .{float});
        },
        .list => |items| {
            try writer.writeAll("[ ");
            for (items) |item| {
                try write_js_value(writer, item);
                try writer.writeAll(", ");
            }
            try writer.print("[length]: {d} ]", .{items.len});
        },
    }
}

test {
    _ = @import("custom_command_class.test.zig");
}
