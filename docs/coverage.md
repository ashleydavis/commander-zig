# Coverage

The unit tests must run every line of `src/`, `examples/` and `tools/`. `zig build test -Dcoverage=<directory>` runs the counted test binaries under [kcov](https://github.com/SimonKagstrom/kcov), merges their reports and fails when a counted line is not run.

```sh
zig build test -Dcoverage=tmp/coverage
```

`<directory>` is relative to the root of the repository. `zig build test` without the option runs the same tests without kcov.

## What is counted

kcov counts the lines of `src/`, `examples/` and `tools/`, and leaves out:

- the test files (`*.test.zig`);
- the code under `tests/`, which runs a test in a forked child and is test code like the test files;
- `build.zig`.

Zig runs only the tests of a test binary's root module, so the library, the examples and the coverage check under `tools/` each have a test binary, and kcov runs each one. The build compiles them with the LLVM backend, because kcov reads the line table LLVM writes. kcov runs them from the root of the repository. A parse that stops ends the process, so the tests that need one run the code in a forked child. kcov follows forked children, so the lines a child runs count.

## The report

Each test binary writes its report to `<directory>/<test-binary>`, and `kcov --merge` joins them in `<directory>/merged/kcov-merged/`. `index.html` there shows the report line by line, and `cobertura.xml` holds the lines the check reads.

## The 100% check

After the merge, the build runs `tools/coverage_check.zig` on `cobertura.xml`. It counts a line as run when kcov lists it with a hit, and kcov can list one line more than once. It prints the lines of each counted directory the tests run, then the path of the HTML report:

```text
Lines of src/ run by the unit tests: <run> of <total>.
Lines of examples/ run by the unit tests: <run> of <total>.
Lines of tools/ run by the unit tests: <run> of <total>.
Report: <directory>/merged/kcov-merged/index.html
```

When a line is not run, it lists each one before the report path and exits with 1, which fails the build:

```text
Lines no test runs:
  src/command.zig:120
```

A failing test also fails the build.

## Installing kcov

The coverage run was checked with kcov v43 on Linux. Ubuntu's and Debian's package lists may not have kcov, so build it from source, as kcov's [INSTALL.md](https://github.com/SimonKagstrom/kcov/blob/master/INSTALL.md) describes. Install its build dependencies:

```sh
sudo apt-get install binutils-dev build-essential cmake libssl-dev libcurl4-openssl-dev libelf-dev libstdc++-12-dev zlib1g-dev libdw-dev libiberty-dev
```

`libstdc++-12-dev` names a version: on another release, install the `libstdc++-<version>-dev` that matches its compiler. Then build and install v43:

```sh
git clone --branch v43 git@github.com:SimonKagstrom/kcov.git
cd kcov
mkdir build
cd build
cmake ..
make
sudo make install
```

`kcov --version` should then print `kcov 43`.
