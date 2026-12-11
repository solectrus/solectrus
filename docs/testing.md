# Testing

Every test runner of this repository, and what each one is for. `docs/conventions.md` says how to write a spec, this file says how to run one.

## The specs

`bin/rspec [path]` runs the specs. InfluxDB must run before they start. Start it with `bin/influxdb-restart.sh` and never by hand. The script recreates the `influxdb_v2` container with the org, the bucket and the token that the test environment expects. The local InfluxDB exists for the tests alone, so its data costs nothing to drop. Run the script whenever a spec cannot reach InfluxDB.

The specs tagged `:redis` need a Redis server on port 6379. `bin/redis-restart.sh` starts Redis 8 in the `redis_v8` container. HELIOS installs this version, and the GitHub workflow uses it too. `bin/ci` runs the script in its `Setup` step. Under `bin/ci`, a spec tagged `:redis` fails when it cannot reach Redis. A plain `bin/rspec` run without Redis skips it.

## Lookbook and the styling ratchet

`spec/components/previews_spec.rb` renders every scenario of every Lookbook preview, so a preview that no longer fits its component fails. It does not look at the result. To see the previews, open `/lookbook` in development. `spec/design_system/previews_spec.rb` fails when a `Ui::` component has no preview.

`spec/design_system/styling_spec.rb` counts the classes that bypass the design tokens in each folder of `app/views`, `app/components` and `app/helpers`: colors of the Tailwind palette, `dark:` variants, text sizes of their own (`text-[…]`), corners outside the roles, focus rings of their own, and outside the `Ui::` kit and the helpers the look of a part built by hand (`own_look`: a corner, a ground or a shadow). It runs one example for each folder. It compares the counts with `spec/design_system/baseline.yml`. A count that goes up or down fails until the baseline follows. A count goes up only for a reason that the commit names (see `docs/conventions.md`). Write the new baseline with `UPDATE_BASELINE=1 bin/rspec spec/design_system`.

## System specs

System specs drive Playwright and they are slow. Run them only when the change affects UI behavior or JavaScript, and when a request spec cannot cover it.

Always run them with `PLAYWRIGHT_HEADLESS=true`. Without it, browser windows open in the foreground and block the machine.

They run against compiled assets. After a change to the frontend, run `bun vite build --mode test` first.

For a display problem on iOS, the `ios-simulator` skill runs SOLECTRUS on an iPhone in the simulator. It opens the application as a page in Safari or as the installed PWA.

After an update of Turbo, run the system specs of the phone layout:

```bash
PLAYWRIGHT_HEADLESS=true bin/rspec $(grep -rl playwright_mobile spec/system)
```

The back button of the title bar and the way back after a save read `restorationIndex`. Turbo keeps this value in `history.state`, but it is not part of the documented API (see `app/frontend/utils/historyTrail.ts`). If Turbo changes it, the way back adds an entry to the history instead of going back. No error shows it.

## The full gate

`bin/ci` runs every linter, the security audits, the asset build and both spec runs. It does locally what GitHub CI does, and it adds the gem and package audits, which GitHub CI runs nightly. Use it before a release rather than after each change.

### Layout

`config/ci.rb` holds the steps and nothing else. `config/ci/parallel.rb` holds the class that runs a step on several processes. `bin/ci` loads both.

A step is one of three kinds:

- `step` runs one command. Rails ships this one.
- `parallel_step` takes a block of `check` lines, runs them at the same time, and reports them as one step.
- `spec_step` runs the specs of the given paths through `parallel_tests`.

Both `check` and `spec_step` take an `env:` hash. The command line gets it as an `env` prefix.

### How many processes

By default a step uses one process per CPU core. The unit specs stop at ten and the system specs at six. The comments in `config/ci.rb` give the measurements behind those two numbers.

`PARALLEL_TEST_PROCESSORS` sets the number for every step at once. It can go above the two limits. This is the variable that `parallel_tests` itself documents.

### Output

A green check prints its name and nothing else. Nine commands that write at the same time are unreadable, and on a green run none of it is worth reading. A check that fails prints everything it wrote.

The specs use `spec/quiet_formatter.rb`. It drops the progress dots and keeps the failures and the summary. The dots say nothing here, because `--serialize-stdout` holds back what a worker writes until that worker is done.

### How the work is split

`parallel_tests` splits the spec files over the processes. For the system specs, `bin/ci` writes how long each file took to `tmp/parallel_runtime_system.log` and reads it back on the next run. Every process then gets the same amount of work. After `rails tmp:clear` the first run is slower, because it must split the files by size instead.

The unit specs always split by size. The comment in `config/ci.rb` says why.

### Coverage

Every line of the app must run in at least one spec. SimpleCov also counts branches, the two sides of each `if`, `unless`, `case` and `&.`. At least 90 % of the branches must run. `bin/rake coverage:check` makes sure of both minimums. It reads the figures from `coverage/.last_run.json`.

The branch minimum is a floor, not a target of 100 %. Some branches are guards that no real data reaches, and some only choose a CSS class. A spec for them repeats the code. Write specs for the branches that guard against real edge cases, for example a day without data. Delete the guards that nothing reaches. When the figure goes up, raise the minimum in `lib/tasks/coverage.rake`.

A single run of `bin/rspec` covers only a part of the app, so it has no minimum. The figures are complete only after the system run merged its coverage with the coverage of the unit run. For this reason, `coverage:check` is the last step of `bin/ci`. On GitHub it is the last step of the job `coverage-report`, after the merge of all runs. That job is not a gate. A coverage below a minimum shows as a failed job, but the publish does not wait for it.

A line that runs only in development, for example a reload hook, stays out of the figure between the comments `# simplecov:disable` and `# simplecov:enable`. Use them for such lines only. A line that no spec reaches is dead code, or it needs a spec.

### Isolation

Every spec process gets its own Postgres database and its own InfluxDB bucket. Both carry the number that `parallel_tests` puts into `TEST_ENV_NUMBER`. The `Setup` step creates the databases, and `spec/support/influx_bucket.rb` creates the buckets. A plain `bin/rspec` run gets no such number and keeps the `solectrus_test` database and the `my-bucket` bucket.

`docs/conventions.md` says what this means for a spec you write.

## The Docker image

`bin/image-test.sh` runs the Docker image that the Dockerfile builds and checks that it works. GitHub CI runs it for each platform after building the image and pushing it by digest.

The script needs Docker. It builds the Docker image itself when you name none, and it takes one as its first argument. Run it locally when you change the `Dockerfile`, `docker/entrypoint.sh`, `config/docker_image.rb` or `config/image_integrity.rb`.

Building an image requires the private Ed25519 key that matches the public key in `config/image_integrity.rb`. Give the key to the script in one of two variables. `IMAGE_SIGNING_KEY` holds the key itself, for example from a password manager. `IMAGE_SIGNING_KEY_FILE` names a file that holds the key. If both are set, the script uses `IMAGE_SIGNING_KEY`. If both are empty and the Bitwarden CLI `bw` is installed, the script reads the key from the notes of a Bitwarden item. `IMAGE_SIGNING_KEY_ITEM` names the item, by default `solectrus-image-signing-key`. If the vault is locked, the script asks for the master password and locks the vault again after it reads the key.

The script passes the key as a BuildKit secret. CI reads the same key from the Actions secret `IMAGE_SIGNING_KEY`. The private key must stay outside the repository and the Docker build context. It must never be a build argument or an image file.

The build signs a manifest of the application files. Before loading Rails, a Docker image verifies the signature and the current file list and contents. Each process checks the files once more before it accepts a grant of the update server. The image tests check that a changed file, an added file and a changed manifest each stop the start. Runtime files in `log`, `tmp` and `storage` are outside the manifest.

## The MCP tools

`bin/llm-test` runs the LLM tests of the MCP server against the `claude` CLI. They cost subscription usage and they take minutes. Run them when a tool description or the server instructions change, and never as part of a normal test run.

Before you add prose to a description, `--ablate` measures what the sentence already there is worth. `spec/llm_test/README.md` describes the tests and the cases they run.

## Profiling

The profiler vernier is for a special analysis only, so the `Gemfile` has it as a comment. To use it, remove the comment from the line `gem 'vernier'`, run `bundle install` and start `bin/dev` again. When the analysis is done, put the comment back.

With the gem installed, add `?vernier` to the address of a page in development, for example `https://solectrus.localhost/inverter_power/day?vernier`. The server then returns the profile of the request as a file instead of the page. Open the file in the [Firefox Profiler](https://profiler.firefox.com).

A frame (stats, chart) answers only a request with the header `Turbo-Frame`, so request it with curl:

```bash
curl -sk -H "Turbo-Frame: x" -o profile.json.gz "https://solectrus.localhost/stats/inverter_power/day?vernier"
```

The profile shows each thread and the time that it waits for the GVL (the lock that lets only one Ruby thread run at a time). The summary build reads InfluxDB in threads, so a profiler without this view gives the wait to the wrong method. The profile also marks the SQL queries and the rendered views. `vernier_interval` sets the time between two samples in microseconds (200 by default).
