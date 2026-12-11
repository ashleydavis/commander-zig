//
// Builds the commander library, its tests and its examples.
//
//   zig build test                       runs every unit test, of the library and of the examples
//   zig build test -Dcoverage=<dir>      also measures coverage with kcov; see docs/coverage.md
//   zig build examples                   builds every example into zig-out/bin
//   zig build run-example-<name> -- <args>  builds one example and runs it with <args>
//
// Other projects use the `commander` module this file registers; see README.md.
//

const std = @import("std");

//
// The examples under examples/, by file name without `.zig`. Each builds to an executable of the
// same name, so `zig build examples` checks they all compile against the library.
//
const example_names = [_][]const u8{
    "string_util",
    "split",
    "options_common",
    "options_defaults",
    "options_negatable",
    "options_boolean_or_value",
    "options_required",
    "options_variadic",
    "options_custom_processing",
    "options_env",
    "options_extra",
    "options_conflicts",
    "options_implies",
    "options_choices",
    "argument",
    "arguments_custom_processing",
    "arguments_extra",
    "nested_commands",
    "default_command",
    "alias",
    "hook",
    "pass_through_options",
    "positional_options",
    "global_options_added",
    "global_options_nested",
    "custom_help_text",
    "custom_help_text_all",
    "custom_help_description",
    "custom_version",
    "configure_help",
    "configure_output",
    "help_groups",
    "help_subcommands_usage",
    "color_help",
    "color_help_replacement",
    "custom_command_class",
    "help_centered",
    "man_style_help",
    "display_error",
    "pizza",
    "deploy",
    "thank",
    "action_this",
    "description",
};

//
// Registers the library module and the test and examples steps.
//
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const coverage_directory = b.option(
        []const u8,
        "coverage",
        "Run the unit tests under kcov, write the coverage report to this directory and fail " ++
            "when a line of src/, examples/ or tools/ is not run.",
    );

    const commander_module = b.addModule("commander", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const build_target: BuildTarget = .{
        .target = target,
        .optimize = optimize,
    };

    //
    // Zig runs only the tests of a test binary's root module, so the library, the examples, the
    // coverage check under tools/ and the forked-process code under tests/ each have a test
    // binary. kcov reads the line table of the LLVM backend; the line table of Zig's own backend
    // gives it nothing to count, so a coverage run builds the counted test binaries with LLVM.
    //
    const test_step = b.step("test", "Run every unit test, of the library and of the examples.");
    const is_coverage_run = coverage_directory != null;
    const unit_tests = add_unit_tests(b, build_target, is_coverage_run);
    const coverage_check_tests = b.addTest(.{
        .name = "coverage-check-tests",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/coverage_check.zig"),
            .target = target,
            .optimize = optimize,
        }),
        .use_llvm = is_coverage_run,
    });
    const counted_tests = [_]*std.Build.Step.Compile{
        unit_tests.library,
        unit_tests.examples,
        coverage_check_tests,
    };
    if (coverage_directory) |directory| {
        add_coverage_run(b, test_step, .{
            .coverage_directory = directory,
            .counted_tests = &counted_tests,
        });
    } else {
        for (counted_tests) |counted_test| {
            test_step.dependOn(&b.addRunArtifact(counted_test).step);
        }
    }
    const forked_process_tests = b.addTest(.{
        .name = "forked-process-tests",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/unit_tests.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(forked_process_tests).step);

    //
    // Each example also gets a `run-example-<name>` step that installs it and runs it.
    //
    const examples_step = b.step("examples", "Build every example.");
    for (example_names) |example_name| {
        add_example(b, commander_module, build_target, examples_step, example_name);
    }
}

//
// Builds the example `example_name`, importing `commander_module`, makes `examples_step` install
// it into zig-out/bin and adds the step `run-example-<example_name>`, which installs it and runs
// it with the arguments given after `--`.
//
fn add_example(
    b: *std.Build,
    commander_module: *std.Build.Module,
    build_target: BuildTarget,
    examples_step: *std.Build.Step,
    example_name: []const u8,
) void {
    const example_module = b.createModule(.{
        .root_source_file = b.path(b.fmt("examples/{s}.zig", .{example_name})),
        .target = build_target.target,
        .optimize = build_target.optimize,
    });
    example_module.addImport("commander", commander_module);
    const executable = b.addExecutable(.{
        .name = example_name,
        .root_module = example_module,
    });
    const install_example = b.addInstallArtifact(executable, .{});
    examples_step.dependOn(&install_example.step);

    const run_example = b.addRunArtifact(executable);
    if (b.args) |arguments| {
        run_example.addArgs(arguments);
    }
    const run_step = b.step(
        b.fmt("run-example-{s}", .{example_name}),
        b.fmt("Run the {s} example.", .{example_name}),
    );
    run_step.dependOn(&install_example.step);
    run_step.dependOn(&run_example.step);
}

//
// The directories whose lines kcov counts, relative to the project root. The test files
// (`*.test.zig`) in them are left out.
//
const counted_directories = [_][]const u8{
    "src",
    "examples",
    "tools",
};

//
// What `add_coverage_run` runs and where it writes the report.
//
const CoverageRun = struct {
    //
    // The directory the report goes in, relative to the project root or absolute.
    //
    coverage_directory: []const u8,

    //
    // The test binaries kcov runs, each built with LLVM.
    //
    counted_tests: []const *std.Build.Step.Compile,
};

//
// Makes `test_step` run each of `coverage_run.counted_tests` under kcov into its own directory
// under the coverage directory, merge the reports into `<coverage-directory>/merged`, then run
// tools/coverage_check.zig on the merged report, which fails the step when a counted line is not
// run. kcov runs the tests from the project root and follows the children they fork, so the
// lines a child runs count.
//
fn add_coverage_run(b: *std.Build, test_step: *std.Build.Step, coverage_run: CoverageRun) void {
    const coverage_path = b.pathFromRoot(coverage_run.coverage_directory);
    const merged_path = b.pathJoin(&.{
        coverage_path,
        "merged",
    });

    //
    // kcov writes each report into a directory that must exist, so the run makes it first.
    //
    const make_coverage_directory = b.addSystemCommand(&.{
        "mkdir",
        "-p",
        coverage_path,
    });
    const merge_coverage = b.addSystemCommand(&.{
        "kcov",
        "--merge",
        merged_path,
    });
    var include_paths: [counted_directories.len][]const u8 = undefined;
    for (&include_paths, counted_directories) |*include_path, directory| {
        include_path.* = b.pathFromRoot(directory);
    }
    const include_path_list = std.mem.join(b.allocator, ",", &include_paths) catch @panic("OOM");
    for (coverage_run.counted_tests) |counted_test| {
        const test_report_path = b.pathJoin(&.{
            coverage_path,
            counted_test.name,
        });
        const kcov = b.addSystemCommand(&.{
            "kcov",
            "--clean",
            b.fmt("--include-path={s}", .{include_path_list}),
            "--exclude-pattern=.test.zig",
            test_report_path,
        });
        kcov.addArtifactArg(counted_test);
        kcov.setCwd(b.path("."));
        kcov.step.dependOn(&make_coverage_directory.step);
        merge_coverage.addArg(test_report_path);
        merge_coverage.step.dependOn(&kcov.step);
    }

    const coverage_check = b.addExecutable(.{
        .name = "coverage_check",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/coverage_check.zig"),
            .target = b.graph.host,
            .optimize = .Debug,
        }),
    });
    const check_coverage = b.addRunArtifact(coverage_check);
    check_coverage.addArgs(&.{
        b.pathFromRoot("."),
        coverage_path,
    });
    check_coverage.addArgs(&counted_directories);
    check_coverage.step.dependOn(&merge_coverage.step);
    test_step.dependOn(&check_coverage.step);
}

//
// The target and optimization mode a binary is built for.
//
const BuildTarget = struct {
    //
    // The machine the binary runs on.
    //
    target: std.Build.ResolvedTarget,

    //
    // The optimization mode.
    //
    optimize: std.builtin.OptimizeMode,
};

//
// The test binaries of the library and of the examples.
//
const UnitTests = struct {
    //
    // The library's tests, from the root src/root.zig.
    //
    library: *std.Build.Step.Compile,

    //
    // Every example's tests, from the root examples/examples.test.zig.
    //
    examples: *std.Build.Step.Compile,
};

//
// Returns the test binaries of the library and of the examples, named `commander-tests` and
// `commander-example-tests`. The library tests import tests/forked_process.zig and the example
// tests tests/forked_main.zig, to run code that ends the process in a forked child. `use_llvm` is
// set for the coverage binaries, because kcov reads the line tables the LLVM backend writes.
//
fn add_unit_tests(
    b: *std.Build,
    build_target: BuildTarget,
    use_llvm: bool,
) UnitTests {
    const library_test_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = build_target.target,
        .optimize = build_target.optimize,
    });
    library_test_module.addImport("forked_process", b.createModule(.{
        .root_source_file = b.path("tests/forked_process.zig"),
        .target = build_target.target,
        .optimize = build_target.optimize,
    }));

    const examples_test_module = b.createModule(.{
        .root_source_file = b.path("examples/examples.test.zig"),
        .target = build_target.target,
        .optimize = build_target.optimize,
    });
    examples_test_module.addImport("commander", b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = build_target.target,
        .optimize = build_target.optimize,
    }));
    examples_test_module.addImport("forked_main", b.createModule(.{
        .root_source_file = b.path("tests/forked_main.zig"),
        .target = build_target.target,
        .optimize = build_target.optimize,
    }));
    return .{
        .library = b.addTest(.{
            .name = "commander-tests",
            .root_module = library_test_module,
            .use_llvm = use_llvm,
        }),
        .examples = b.addTest(.{
            .name = "commander-example-tests",
            .root_module = examples_test_module,
            .use_llvm = use_llvm,
        }),
    };
}
