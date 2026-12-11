//
// Tests for color_help.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const color_help = @import("color_help.zig");

test "color_help --help" {
    try forked_main.expect_main_run(color_help.main, &.{
        .args = &.{ "color_help", "--help" },
        .stdout =
        \\Usage: color_help [options] [command]
        \\
        \\program description program description program description program description
        \\program description program description program description program description
        \\program description program description
        \\
        \\Options:
        \\  -s                          short description
        \\  --long <number>             long description long description long description
        \\                              long description long description long description
        \\                              long description long description long description
        \\                              long description
        \\  -h, --help                  display help for command
        \\
        \\Commands:
        \\  esses                       sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss
        \\  print [options] <files...>  print files
        \\  help [command]              display help for command
        \\
        \\This is additional help text.
        \\
        ,
    });
}

test "FORCE_COLOR=1 color_help help print" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "FORCE_COLOR",
            .value = "1",
        },
    };
    try forked_main.expect_main_run(color_help.main, &.{
        .args = &.{ "color_help", "help", "print" },
        .environment = &environment,
        .stdout =
        "\x1b[1mUsage:\x1b[22m \x1b[36mcolor_help\x1b[39m \x1b[36mprint\x1b[39m \x1b[32m[options"
        ++ "]\x1b[39m \x1b[33m<files...>\x1b[39m\n"
        ++ "\n"
        ++ "\x1b[35mprint files\x1b[39m\n"
        ++ "\n"
        ++ "\x1b[1mArguments:\x1b[22m\n"
        ++ "  \x1b[33mfiles\x1b[39m           \x1b[3mfiles to queue for printing\x1b[23m\n"
        ++ "\n"
        ++ "\x1b[1mOptions:\x1b[22m\n"
        ++ "  \x1b[32m--double-sided\x1b[39m  \x1b[3mprint on both sides\x1b[23m\n"
        ++ "  \x1b[32m-h, --help\x1b[39m      \x1b[3mdisplay help for command\x1b[23m\n",
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "color_help frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(color_help.main, &.{"color_help"}, 0);
}
