# Release Policy

The port's version is the `version` in [build.zig.zon](../build.zig.zon), a [Semantic Versioning](http://semver.org/spec/v2.0.0.html) string as Zig requires. It moves independently of the commander.js version the port follows. The port has no policy on which changes go in which part of the version.

The port has no release schedule. It builds with the Zig version in the `minimum_zig_version` of `build.zig.zon`, or a newer one.

The port has no release notes or changelog of its own. It follows commander.js at the commit recorded in [upgrading.md](upgrading.md). The [commander.js changelog](https://github.com/tj/commander.js/blob/HEAD/CHANGELOG.md) lists the changes up to that commit. The `/upgrade-commander` command brings the port up to a newer commander.js commit and records the new commit, as [upgrading.md](upgrading.md) describes.

The port has no maintenance versions or support window.

| What | Where it is recorded |
| --- | --- |
| Port version | `version` in `build.zig.zon` |
| Oldest Zig version | `minimum_zig_version` in `build.zig.zon` |
| commander.js commit and version the port follows | The base commit table in [upgrading.md](upgrading.md) |
