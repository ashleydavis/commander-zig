//
// Tests for deploy.zig: each command line in its header comment, run through the example's `main`
// in a forked child, writes what the header shows and ends with the exit code commander.js ends
// with.
//

const forked_main = @import("forked_main");
const deploy = @import("deploy.zig");

test "deploy --help" {
    try forked_main.expect_main_run(deploy.main, &.{
        .args = &.{ "deploy", "--help" },
        .stdout =
        \\Usage: deploy [options] [command]
        \\
        \\Options:
        \\  -V, --version               output the version number
        \\  -c, --config <path>         set config path (default: "./deploy.conf")
        \\  -h, --help                  display help for command
        \\
        \\Commands:
        \\  setup [options] [env]       run setup commands for all envs
        \\  exec|ex [options] <script>  execute the given remote cmd
        \\  help [command]              display help for command
        \\
        ,
    });
}

test "deploy setup" {
    try forked_main.expect_main_run(deploy.main, &.{
        .args = &.{ "deploy", "setup" },
        .stdout =
        \\read config from ./deploy.conf
        \\setup for all env(s) with normal mode
        \\
        ,
    });
}

test "deploy setup prod -s fast" {
    try forked_main.expect_main_run(deploy.main, &.{
        .args = &.{ "deploy", "setup", "prod", "-s", "fast" },
        .stdout =
        \\read config from ./deploy.conf
        \\setup for prod env(s) with fast mode
        \\
        ,
    });
}

test "deploy exec --help" {
    try forked_main.expect_main_run(deploy.main, &.{
        .args = &.{ "deploy", "exec", "--help" },
        .stdout =
        \\Usage: deploy exec|ex [options] <script>
        \\
        \\execute the given remote cmd
        \\
        \\Options:
        \\  -e, --exec_mode <mode>  Which exec mode to use (default: "fast")
        \\  -h, --help              display help for command
        \\
        \\Examples:
        \\  $ deploy exec sequential
        \\  $ deploy exec async
        \\
        ,
    });
}

test "deploy -c my.conf ex async" {
    try forked_main.expect_main_run(deploy.main, &.{
        .args = &.{ "deploy", "-c", "my.conf", "ex", "async" },
        .stdout =
        \\read config from my.conf
        \\exec "async" using fast mode and config my.conf
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "deploy frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(deploy.main, &.{"deploy"}, 0);
}
