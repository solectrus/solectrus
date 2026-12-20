[![Build Status](https://github.com/solectrus/solectrus/workflows/Continuous%20integration/badge.svg)](https://github.com/solectrus/solectrus/actions)
[![Maintainability](https://qlty.sh/badges/d2716feb-b2cf-4a21-a44c-e07717730303/maintainability.svg)](https://qlty.sh/gh/solectrus/projects/solectrus)
[![Code Coverage](https://qlty.sh/badges/d2716feb-b2cf-4a21-a44c-e07717730303/coverage.svg)](https://qlty.sh/gh/solectrus/projects/solectrus)
[![wakatime](https://wakatime.com/badge/user/697af4f5-617a-446d-ba58-407e7f3e0243/project/ce8d6e54-7457-42e5-94a3-33a9d4021d45.svg)](https://wakatime.com/badge/user/697af4f5-617a-446d-ba58-407e7f3e0243/project/ce8d6e54-7457-42e5-94a3-33a9d4021d45)

# SOLECTRUS

SOLECTRUS is your smart solar dashboard, giving you real‑time insights into energy generation and consumption. It automatically calculates costs and savings, so you can maximize the performance of your PV system.

![Screenshot](screenshot.webp)

## Live Demo

Try it out at https://demo.solectrus.de

## Installation

SOLECTRUS is a self‑hosted solution — just bring your own server (a Raspberry Pi works great, but any Linux box will do).

The recommended way to install SOLECTRUS is [HELIOS](https://solectrus.de/install/), the companion app that manages your installation. HELIOS sets up the Docker containers, keeps the configuration in one place, and installs updates with one click. It also creates a support package with anonymized logs and configuration if you need help.

## Development

To contribute, set up a local development environment (this guide assumes macOS with Homebrew):

1. Clone the repository:

```bash
git clone git@github.com:solectrus/solectrus.git
cd solectrus
```

2. Install PostgreSQL, Redis, and Caddy (if not already present). On a Mac with HomeBrew, run this to install from the `Brewfile`:

```bash
brew bundle
```

Ensure that PostgreSQL is running:

```bash
brew services start postgresql@18
```

3. Setup the application to install gems and NPM packages and create the database:

```bash
bin/setup
```

4. Start the application locally:

```bash
bin/dev
```

This starts the app and opens https://solectrus.localhost in your default browser.

On the first run, Caddy will ask for your password to install its local CA certificate.

### Documentation

- [conventions.md](docs/conventions.md) — frontend and testing conventions (ViewComponent, forms, Tailwind in Slim, RSpec)
- [sensor-overview.md](docs/sensor-overview.md) — sensor architecture and core concepts
- [sensor-reference.md](docs/sensor-reference.md) — the sensor DSL and technical details
- [sensor-sql-queries.md](docs/sensor-sql-queries.md) — the SQL behind daily and longer timeframes

### Testing

After preparing development environment (see above):

```bash
bin/influxdb-restart.sh
bun vite build --mode test
PLAYWRIGHT_HEADLESS=true bin/rspec
open coverage/index.html
```

See [testing.md](docs/testing.md) for individual spec runs and the other test runners.

RuboCop:

```
bin/rubocop
```

TypeScript, linter:

```
bun run lint
```

TypeScript, type check:

```
bun run check
```

There is a shortcut to run **all** test and linting tools:

```bash
bin/ci
```

## AI access (Model Context Protocol)

SOLECTRUS can expose its data to AI clients (such as Claude) through a
[Model Context Protocol](https://modelcontextprotocol.io) server, so you can ask
natural-language questions about your PV system. This sponsor-only feature is
disabled by default. Access is read-only unless the admin also allows writing.
See [docs/MCP.md](docs/MCP.md)
for the available tools and how to connect a client.

## Performance Monitoring

The [Live Demo](https://demo.solectrus.de) is hosted at Hetzner Cloud. For performance monitoring, it uses [RorVsWild](https://www.rorvswild.com), which is free for OpenSource projects. You can see internal metrics like CPU, memory, and disk usage, as well as request times and errors here:
https://www.rorvswild.com/applications/136101/requests

## License

© 2020–2026 Georg Ledermann. Released under AGPL-3.0.

The source code is open source under AGPL-3.0. The **SOLECTRUS** name and logo
are trademarks of Georg Ledermann and are not covered by that license: forking and
contributing is welcome, but if you distribute a modified version or run it as a
service for others, it must use a different name. See [TRADEMARK.md](TRADEMARK.md)
for details.

### Third-party licenses

The icons are from [Font Awesome Free](https://fontawesome.com) by Fonticons, Inc.
They are licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) and are used unchanged.
SOLECTRUS keeps their path data in `config/icons.generated.yml` and draws each
icon on the server. See [the full license](https://fontawesome.com/license/free).
