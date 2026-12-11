//
// Tests for help_groups.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const help_groups = @import("help_groups.zig");

test "help_groups help docker1" {
    try forked_main.expect_main_run(help_groups.main, &.{
        .args = &.{ "help_groups", "help", "docker1" },
        .stdout =
        \\Usage: help_groups docker1 [options] [command]
        \\
        \\help groups created using .optionsGroup() and .commandsGroup()
        \\
        \\Options:
        \\  -h, --hostname <name>  container host name
        \\  -p, --port <number>    container port number
        \\  --help                 display help for command
        \\
        \\Development Options:
        \\  -d, --debug            add extra trace information
        \\  -w, --watch            run and relaunch service on file changes
        \\
        \\Commands:
        \\  run                    create and run a new container from an image
        \\  exec                   execute a command in a running container
        \\  help [command]         display help for command
        \\
        \\Management Commands:
        \\  images                 manage images
        \\  volumes                manage volumes
        \\
        ,
    });
}

test "help_groups help docker2" {
    try forked_main.expect_main_run(help_groups.main, &.{
        .args = &.{ "help_groups", "help", "docker2" },
        .stdout =
        \\Usage: help_groups docker2 [options] [command]
        \\
        \\help groups created using .helpGroup()
        \\
        \\Options:
        \\  -h, --hostname <name>  container host name
        \\  -p, --port <number>    container port number
        \\  --help                 display help for command
        \\
        \\Development Options:
        \\  -d, --debug            add extra trace information
        \\  -w, --watch            run and relaunch service on file changes
        \\
        \\Commands:
        \\  run                    create and run a new container from an image
        \\  exec                   execute a command in a running container
        \\  help [command]         display help for command
        \\
        \\Management Commands:
        \\  images                 manage images
        \\  volumes                manage volumes
        \\
        ,
    });
}

test "help_groups help built-in" {
    try forked_main.expect_main_run(help_groups.main, &.{
        .args = &.{ "help_groups", "help", "built-in" },
        .stdout =
        \\Usage: help_groups built-in [options]
        \\
        \\help groups for help and version
        \\
        \\Built-in Options:
        \\  -V, --version   output the version number
        \\  -h, --help      display help for command
        \\
        \\Built-in Commands:
        \\  help [command]  display help for command
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "help_groups frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(help_groups.main, &.{"help_groups"}, 0);
}
