# gemini-cli-nix

Nix flake for [Gemini CLI](https://geminicli.com/) - Google's open-source AI agent for your terminal.

## Features

- **Built from source**: Compiles Google's tagged source and runs it with Node.js 22
- **Always up-to-date**: Hourly automated updates via GitHub Actions
- **Sandbox-compatible**: No network access during build
- **Binary caching**: Fast installs via Cachix (optional)
- **Version pinning**: Pin to specific versions, major versions, or latest
- **Test builds**: Optional packages for Google's [preview and nightly versions](#preview-and-nightly-builds)

## Quick Start

### Run directly

```bash
nix run github:sadjow/gemini-cli-nix
```

### Install to profile

```bash
nix profile install github:sadjow/gemini-cli-nix
```

### With Home Manager

```nix
{
  inputs.gemini-cli-nix.url = "github:sadjow/gemini-cli-nix";

  # In your home configuration:
  home.packages = [ inputs.gemini-cli-nix.packages.${system}.default ];
}
```

### With NixOS

```nix
{
  inputs.gemini-cli-nix.url = "github:sadjow/gemini-cli-nix";

  # In your system configuration:
  environment.systemPackages = [ inputs.gemini-cli-nix.packages.${system}.default ];
}
```

## Version Pinning

### Latest (auto-updates)

```bash
nix run github:sadjow/gemini-cli-nix
```

### Specific version

```bash
nix run github:sadjow/gemini-cli-nix?ref=v0.26.0
```

### Major version (tracks v0.x)

```bash
nix run github:sadjow/gemini-cli-nix?ref=v0
```

### In Flake Inputs

```nix
{
  inputs = {
    # Always latest (auto-updates)
    gemini-cli.url = "github:sadjow/gemini-cli-nix";

    # Pin to exact version
    gemini-cli.url = "github:sadjow/gemini-cli-nix?ref=v0.26.0";

    # Track major version (stays on v0.x)
    gemini-cli.url = "github:sadjow/gemini-cli-nix?ref=v0";
  };
}
```

## Preview and Nightly Builds

Two optional packages follow Google's test builds:

| Package | Command | Follows |
|---------|---------|---------|
| `gemini-cli-preview` | `gemini-preview` | The candidate for the next release, about once a week |
| `gemini-cli-nightly` | `gemini-nightly` | The newest nightly build, the least tested one |

```bash
# Try one without installing
nix run github:sadjow/gemini-cli-nix#gemini-cli-nightly

# Install one beside the stable version
nix profile install github:sadjow/gemini-cli-nix#gemini-cli-preview
```

- The stable `gemini` command stays on the stable version.
- All of them use the same settings in `~/.gemini`. To keep a test build apart, set `GEMINI_CLI_HOME` to another directory for it.
- They are updated once a day, after the new version starts on Linux and macOS.
- They are not in the binary cache, so Nix builds them on your machine, which takes a few minutes.
- They have no version tags. To stay on one version, pin a commit of this repository.
- Right after a stable release, a test build can be older than `gemini` until Google publishes the next one.

## Custom Binary Name

You can customize the binary name when building:

```nix
pkgs.gemini-cli.override { binName = "gem"; }
```

| Parameter | Default | Description |
|-----------|---------|-------------|
| `binName` | `gemini` | Binary name for the CLI |
| `disableTelemetry` | `false` | Disable telemetry when `true` |

### Disable Telemetry

```nix
pkgs.gemini-cli.override { disableTelemetry = true; }
```

## Binary Cache (Cachix)

For faster installs without building from source:

```bash
cachix use gemini-cli-nix
```

Or add to your Nix configuration:

```nix
{
  nix.settings = {
    substituters = [ "https://gemini-cli-nix.cachix.org" ];
    trusted-public-keys = [ "gemini-cli-nix.cachix.org-1:DzAIhrYktyRtR1OO0KjyYEKR5hjwsdZU2NwHlEBCcvI=" ];
  };
}
```

## Troubleshooting

### Auto-update notifications

The package never updates itself. When Google releases a newer version, Gemini CLI only shows a notice that asks you to update with Nix. To hide the notice:

1. Run `/settings` in Gemini CLI
2. Navigate to General settings
3. Disable "Auto Update Notifications"

Or add to `~/.gemini/settings.json`:

```json
{
  "general": {
    "enableAutoUpdateNotification": false
  }
}
```

### PATH issues after installation

If `gemini` command is not found:

```bash
# Check if nix-profile/bin is in PATH
echo $PATH | tr ':' '\n' | grep nix-profile

# Add to ~/.bashrc or ~/.zshrc
export PATH="$HOME/.nix-profile/bin:$PATH"
```

### macOS permission issues

On macOS, create a stable symlink to avoid re-granting permissions after updates:

```bash
mkdir -p ~/.local/bin
ln -sf $(which gemini) ~/.local/bin/gemini
# Add ~/.local/bin to PATH
```

## Comparison with Other Installation Methods

| Feature | npm global | Homebrew | This Flake |
|---------|------------|----------|------------|
| **Official Runtime** | Yes | Yes | Yes |
| **Latest Version** | Manual | Delayed | Hourly checks |
| **Survives Node Switch** | Lost on switch | Always available | Always available |
| **Binary Cache** | None | Bottles | Cachix |
| **Declarative Config** | No | Limited | Yes |
| **Version Pinning** | Manual | Formula version | Git tags |
| **Reproducible** | No | Mostly | Yes |
| **Sandbox Builds** | N/A | N/A | Yes |

## Development

### Build locally

```bash
nix build
./result/bin/gemini --version
```

### Update to latest version

```bash
./scripts/update-version.sh
```

### Check for updates

```bash
./scripts/update-version.sh --check
```

### Update a test build

```bash
./scripts/update-version.sh --channel preview
./scripts/update-version.sh --channel nightly
```

`--check` works with `--channel` too. The check exits with `0` when the packaged version is the latest release, with `2` when a newer release is available, and with `1` when the check fails.

The latest release is looked up through the GitHub API. Without a token, GitHub allows 60 lookups per hour for each IP address; set `GITHUB_TOKEN` to authenticate the lookup.

### Run the tests

```bash
# Build the package and check the version it reports
nix flake check

bash tests/test-update-version.sh
bash tests/test-update-moving-tags.sh
```

### Set up automated updates

The update workflows need repository settings and a repository secret. [.github/REPOSITORY_SETTINGS.md](.github/REPOSITORY_SETTINGS.md) lists them.

The stable version is checked every hour. The separate **Update Test Builds** workflow checks each test channel once a day and commits `preview.json` or `nightly.json` directly to `main`. A broken test build never holds back a stable release.

## Project Structure

```
gemini-cli-nix/
├── flake.nix          # Nix flake definition
├── package.nix        # Package derivation
├── release.json       # Version and hashes of gemini-cli
├── preview.json       # Version and hashes of gemini-cli-preview
├── nightly.json       # Version and hashes of gemini-cli-nightly
├── scripts/
│   ├── update-version.sh       # Version updater
│   ├── update-moving-tags.sh   # Moves latest and vMAJOR in one atomic push
│   └── setup-github-permissions.sh  # Prints the repository setup steps
├── tests/
│   ├── test-update-version.sh
│   └── test-update-moving-tags.sh
└── .github/workflows/
    ├── update-gemini-cli.yml   # Hourly updates
    ├── update-test-builds.yml  # Daily preview and nightly updates
    ├── build.yml               # CI builds
    ├── test-pr.yml             # PR validation
    ├── test-tagging.yml        # Tag update tests
    ├── test-update-version.yml # Version update tests
    └── create-version-tag.yml  # Auto-tagging
```

## Technical Details

This package builds Gemini CLI from the upstream tagged source and npm lockfile with Nix's `buildNpmPackage`, then runs the packaged CLI with Node.js 22. The derivation materializes the workspace runtime dependency on `@google/gemini-cli-core`, which makes the package robust against upstream release artifact layout changes.

### Environment Variables

The wrapper sets:
- `GEMINI_TELEMETRY_ENABLED=false` - Only when `disableTelemetry = true`

## Requirements

- Nix with flakes enabled
- Linux, or a Mac with Apple silicon

### Intel Macs

Intel Macs are not supported, because Nixpkgs 26.11 removed them. The last version available for them is v0.50.0:

```bash
nix profile install github:sadjow/gemini-cli-nix?ref=v0.50.0
```

That version gets no updates or security fixes.

## License

This Nix packaging is MIT licensed.

Gemini CLI itself is [Apache 2.0 licensed](https://github.com/google-gemini/gemini-cli/blob/main/LICENSE) by Google.

## Links

- [Gemini CLI Documentation](https://geminicli.com/docs/)
- [Gemini CLI GitHub](https://github.com/google-gemini/gemini-cli)
- [GitHub Releases](https://github.com/google-gemini/gemini-cli/releases)
