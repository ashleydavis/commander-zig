//
// Configuring output: where help, the version and errors are written, and how errors look. Both
// outputs go to stdout with a prefix showing which one wrote, and errors are coloured red. It is
// the Zig port of the commander.js example configure-output.js. `^[` below stands for the escape
// character of the colour codes.
//
//   $ configure_output --version
//   [OUT] 1.2.3
//
//   $ configure_output --unknown
//   [ERR] ^[[31merror: unknown option '--unknown'
//   ^[[0m
//
//   $ configure_output --help
//   [OUT] Usage: configure_output [options] [command]
//
//   Options:
//     -V, --version   output the version number
//     -c, --compress
//     -h, --help      display help for command
//
//   Commands:
//     sub-command
//     help [command]  display help for command
//
//   $ configure_output
//   [ERR] Usage: configure_output [options] [command]
//
//   Options:
//     -V, --version   output the version number
//     -c, --compress
//     -h, --help      display help for command
//
//   Commands:
//     sub-command
//     help [command]  display help for command
//

const std = @import("std");
const commander = @import("commander");
const output_color = @import("output_color.zig");

const assert = std.debug.assert;

//
// A writer that passes what it is given on to `target`, writing `prefix` first each time it is
// flushed. commander flushes once after each piece of help, version text or error, so each gets
// one prefix, as each call of a commander.js `writeOut` or `writeErr` does. A piece longer than
// the buffer is passed on in parts, each with a prefix.
//
pub const PrefixWriter = struct {
    //
    // The writer commander writes to.
    //
    interface: std.Io.Writer,

    //
    // The text written before each piece, such as "[OUT] ".
    //
    prefix: []const u8,

    //
    // Where the prefixed pieces go.
    //
    target: *std.Io.Writer,
};

//
// Makes a writer that writes `prefix` and then what it is given to `target`, collecting each
// piece in `buffer`.
//
pub fn prefix_writer_init(
    buffer: []u8,
    prefix: []const u8,
    target: *std.Io.Writer,
) PrefixWriter {
    assert(buffer.len > 0);
    assert(prefix.len > 0);
    return .{
        .interface = .{
            .vtable = &.{
                .drain = prefix_writer_drain,
            },
            .buffer = buffer,
            .end = 0,
        },
        .prefix = prefix,
        .target = target,
    };
}

//
// Passes on the buffered piece and `data` (the last slice repeated `splat` times) to the target,
// after the prefix, and flushes the target. Returns how many bytes of `data` were written.
//
pub fn prefix_writer_drain(
    writer: *std.Io.Writer,
    data: []const []const u8,
    splat: usize,
) std.Io.Writer.Error!usize {
    assert(data.len > 0);
    const prefix_writer: *PrefixWriter = @alignCast(@fieldParentPtr("interface", writer));
    const target = prefix_writer.target;
    try target.writeAll(prefix_writer.prefix);
    try target.writeAll(writer.buffer[0..writer.end]);
    writer.end = 0;

    var written: usize = 0;
    for (data[0 .. data.len - 1]) |bytes| {
        try target.writeAll(bytes);
        written += bytes.len;
    }
    const last = data[data.len - 1];
    for (0..splat) |_| {
        try target.writeAll(last);
        written += last.len;
    }
    try target.flush();
    return written;
}

//
// Writes an error message in red, as the commander.js example's `outputError` does.
//
pub fn write_error_in_red(
    context: ?*anyopaque,
    message: []const u8,
    writer: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(context == null);
    assert(message.len > 0);
    try writer.print("\x1b[31m{s}\x1b[0m", .{message});
}

//
// Configures the output, declares the version, an option and a subcommand, then parses the
// command line. Exits with the code commander chose when the parse stops for help, the version or
// an error.
//
pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const argv = try init.minimal.args.toSlice(init.arena.allocator());

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    var out_buffer: [4096]u8 = undefined;
    var out_writer = prefix_writer_init(&out_buffer, "[OUT] ", &stdout_writer.interface);
    var err_buffer: [4096]u8 = undefined;
    var err_writer = prefix_writer_init(&err_buffer, "[ERR] ", &stdout_writer.interface);

    var program: commander.Command = .{};
    defer program.deinit(gpa);

    //
    // With what `read_terminal_output` finds and the colour the environment gives, the help width
    // and colour are those of the real outputs, as commander.js does.
    //
    _ = program.configure_output(.{
        .out = &out_writer.interface,
        .err = &err_writer.interface,
        .color = output_color.output_color(init.environ_map),
        .output_error = .{
            .write_fn = write_error_in_red,
        },
    });
    try commander.read_terminal_output(init.io, &program.output);

    _ = program
        .version(gpa, "1.2.3", .{})
        .option(gpa, "-c, --compress", "", .{})
        .command(gpa, "sub-command", .{});

    _ = try program.parse(gpa, init.io, argv, .{});
}

test {
    _ = @import("configure_output.test.zig");
}
