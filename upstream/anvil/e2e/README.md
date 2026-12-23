# Validation harness

`e2e/` drives Anvil the way an engineer does: it builds the `anvil` binary from
this checkout, starts `anvil server` with its own data directory, runs CLI
commands, and checks what actually changed on GitHub. It complements the unit
tests, which use fake GitHub and Terraform: the harness catches what only shows
up against the real thing (Terraform providers, GitHub's API, the template
repository, the catalog, the binary's wiring).

It creates and deletes real repositories named `e2e-<random>` in the
organization, so it only runs when asked. `go test ./...` and CI skip it.

**Run it when** a change adds or changes something a user does. Add or extend a
scenario in the same commit ([Adding a scenario](#adding-a-scenario)).

## Running it

```
ANVIL_E2E=1 go test ./e2e/ -v -timeout 30m
ANVIL_E2E=1 go test ./e2e/ -v -run 'ServiceLifecycle/create'   # one scenario or step
```

**You need** what a dev server needs:

- Terraform on your `PATH`.
- `gh auth login` with the `repo`, `read:org`, `workflow` and `delete_repo`
  scopes. `TestCloudRun` also creates and deletes a Secret Manager secret
  with `gcloud`, so the identity behind your Application Default
  Credentials needs `roles/secretmanager.admin` on the shared project. Its
  image checks and cleanup also need `read:packages`
  and `delete:packages`:
  `gh auth refresh -s delete_repo,read:packages,delete:packages`.

The harness runs a fake identity provider, which its servers trust and its
CLI signs in to with the real `anvil login`; the CLI's credentials live in
the run's directory, not yours. It overrides `ANVIL_OIDC_*` and
`ANVIL_CONFIG_DIR` for this. A server named by `ANVIL_E2E_URL` has a real
identity provider instead: run `anvil login` against it first, as an admin.

The harness's CLI is signed in as an admin. A scenario about what a role may
do gets a CLI signed in as someone else from `h.as(t, authtest.User{...})`.

Otherwise the server reads the same environment as in production, so `ANVIL_CONFIG` (an
HCL configuration file, as `anvil server -config`) and any `ANVIL_*` variable
test those configurations. The exception is the metrics address: each server
the harness starts serves metrics on a free port of its own, whatever
`metrics.listen` or `ANVIL_METRICS_LISTEN` says, so it doesn't collide with a
server already running on this machine or with the scenario's other servers.
A scenario that tests metrics passes its own `ANVIL_METRICS_LISTEN`.

Servers the harness starts get a gcp binding (`e2e-gcp`) holding whatever
`settings "cloud_gcp"` in `ANVIL_CONFIG` still sets for `project_id`, `region`
and `workload_identity_provider`. Those moved to bindings, which is the step an
operator takes after upgrading ([Setting up Cloud Run](../docs/gcp-setup.md)).
A server named by `ANVIL_E2E_URL` needs its own gcp binding.

| Variable | Purpose |
| --- | --- |
| `ANVIL_E2E` | `1` to run the harness |
| `ANVIL_E2E_CATALOG` | The catalog under test (default `anvil-catalog` beside this repository; see [Catalogs](#catalogs)). Overrides `ANVIL_CATALOG` and `catalog { source }` for the harness's servers |
| `ANVIL_E2E_URL` | Test an already running server, such as a deployment, instead of starting one |
| `ANVIL_E2E_BASELINE_CATALOG` | Catalog the `TestUpgrade` baseline runs, when it has no built-in catalog (default `ANVIL_E2E_CATALOG`). Set it to the catalog the baseline was released with when the catalog under test needs a contract the baseline doesn't read, such as a contract 3 catalog after a contract 2 baseline |
| `ANVIL_E2E_BASELINE` | Ref `TestUpgrade` upgrades from (default the latest `v*` tag, else where `HEAD` branched from `main`, or `HEAD~1` on `main`) |
| `ANVIL_E2E_RELEASE` | Release `TestInstallRelease` installs (default the latest) |
| `ANVIL_E2E_RELEASE_REPO` | Repository whose releases `TestInstallRelease` installs (default `Laratechs/anvil`) |
| `ANVIL_E2E_GITHUB_USER_TOKEN` | A person's GitHub token for the steps that import a repository, which skip without it ([Importing](#importing)) |
| `ANVIL_GITHUB_ORG` | Organization to check repositories in (default `Laratechs`) |
| `GH_TOKEN`, `GITHUB_TOKEN` | Your GitHub token, for the harness's GitHub checks and for the CLI to follow CI (default `gh auth token`) |

### Importing

A person has to sign in to GitHub for an import, and the server has no bypass
for tests. To run the steps that import, get a token from the App's device flow
yourself and pass it to the harness. Sign in as an owner of the organization,
because the steps import repositories that you must be an admin of.

```sh
CLIENT_ID=Iv23li...   # the App's client ID (github.app.client_id)
device=$(curl -s -H 'Accept: application/json' https://github.com/login/device/code -d client_id=$CLIENT_ID)
echo "$device" | jq -r '"Open \(.verification_uri) and enter \(.user_code)"'
# Once you have approved:
export ANVIL_E2E_GITHUB_USER_TOKEN=$(curl -s -H 'Accept: application/json' https://github.com/login/oauth/access_token \
  -d client_id=$CLIENT_ID -d device_code=$(echo "$device" | jq -r .device_code) \
  -d grant_type=urn:ietf:params:oauth:grant-type:device_code | jq -r .access_token)
```

The token starts with `ghu_`. If the variable holds `null`, you hadn't approved
yet, so run the last command again. The token works for 8 hours: don't write it
to a file, and `unset ANVIL_E2E_GITHUB_USER_TOKEN` when you are done.

**When a run fails**, it keeps its directory (printed at the end) with
`server.log` and the server's data, including each service's Terraform logs.
A failed scenario also prints the logs of its repository's failed CI runs,
since cleanup deletes the repository and its runs with it.

Every scenario removes what it created, even when it fails. If a run is killed,
list leftovers with
`gh repo list Laratechs --json name --jq '.[].name' | grep '^e2e-'`.

## Catalogs

Scenarios run against one of two catalogs:

- **The catalog under test**, `ANVIL_E2E_CATALOG`. The harness's own server
  runs it, and so do the scenarios about what a real catalog builds
  (`TestServiceLifecycle`, `TestCloudRun`, `TestBindings`, `TestMovedSettings`,
  and this checkout's server in `TestUpgrade`). It takes any source
  `ANVIL_CATALOG` takes: a directory or a `git::https://...?ref=<tag>` source.
  It defaults to `anvil-catalog` beside this repository's main checkout
  (`../anvil-catalog`, also from a worktree), so test a catalog change by
  checking it out there, or point the variable at it:

  ```
  ANVIL_E2E_CATALOG=$HOME/src/anvil-catalog ANVIL_E2E=1 go test ./e2e/ -v -timeout 30m
  ANVIL_E2E_CATALOG='git::https://github.com/Laratechs/anvil-catalog.git?ref=v1.0.0' ANVIL_E2E=1 go test ./e2e/ -v -timeout 30m
  ```

- **The engine catalog**, [`testdata/catalog`](testdata/catalog), for scenarios
  that test Anvil itself (bindings, migrations, catalog loading, options,
  service delete) whatever catalog is deployed. Its service (whose `flavor` option shows as the tag of `status.image`), its `e2eslot` and
  `e2eplatform` deployments and its `e2edb` add-on are each made of
  `terraform_data`, so they download nothing and create nothing on GitHub or in
  a cloud account. It is on contract 5: `e2eplatform` is its default
  deployment, and `flavor=spicy` implies `e2eslot` with a `note`.
  `e2eplatform` can stop (contract 4). Its status `kind`
  ends in the state of its compute, `running` or `stopped`, and it reports
  an `address` instead of a URL. It exports one variable, `ANVIL_E2E_SLOT`. Its servers ignore `ANVIL_SETTINGS` and `ANVIL_CONFIG`, which
  configure a real catalog.

## Scenarios

Each scenario's doc comment, above its `Test` function, has the full steps and
what it asserts. "Own server" scenarios start their own server, so they skip
with `ANVIL_E2E_URL`.

| Scenario | Catalog | What it protects |
| --- | --- | --- |
| `TestServiceTemplate` | Under test | `service create -option template=python` creates the repository from the Python template, with the template's CI workflow and lint configuration. Both files are the team's after creation: edits to them survive another apply, and Anvil doesn't commit to them. `template=go` on the same service is refused naming python. Skips on a catalog without the template option |
| `TestServiceLifecycle` | Under test | The whole life of a service: create, a repeated request that changes nothing, `service archive`, a create of the archived service refused with a pointer to `service restore` and nothing changed, `service restore`, and `service delete`. Checks the repository, its topic and CI file, no team access, and that status lives only under `status`. `operation list` shows the service's create, archive and restore newest first with their requester, in the all-services list too, and honors `-limit`. A developer's delete is refused, naming the admin group |
| `TestServiceImport` | Under test | Importing a plain repository (its own code, workflow and lint file, and merge settings the catalog manages differently). A create for its name is refused and points to import. A developer's import and its plan with no proof from GitHub are refused, with the same answer as for a repository that doesn't exist, and change nothing. With `ANVIL_E2E_GITHUB_USER_TOKEN`, the plan lists the settings that change and the files it adds, and overwrites none. A wrong confirmation changes nothing. The import makes a ready service, applies the catalog's settings and topic, adds the lint file the repository lacks and `.github/anvil-ci.env`, keeps the repository's code, workflow and lint file, and doesn't add the template's code. A deployment's variables then reach the repository, as Actions variables and in `.github/anvil-ci.env`. The service then archives and deletes with its repository. Those steps skip without the token, or on a catalog without an `import` block. They call the API directly, because the CLI only takes a token from its own GitHub sign-in. To need no cloud account, the scenario runs its own server on a copy of the catalog with the engine catalog's `e2eplatform` deployment added, so the catalog must be on contract 4. With a `git::` catalog or `ANVIL_E2E_URL`, it uses the harness's server and skips the deployment step |
| `TestDeleteAfterFailedCreate` | Engine, own server | A create that fails before Terraform writes any state leaves the service `failed`, and `service delete` still removes the record. Also proves an HCL configuration file's settings reach Terraform, and that an undeclared attribute stops the server naming the file, line and attribute |
| `TestReservedNames` | Engine, own server | Reserved repositories can never become services. With `github.reserved_repositories` set to `anvil*` and a second pattern in an HCL file, an admin's create of a name that matches either one is refused with exit 1, naming the pattern. An import of `anvil-catalog` and its plan are refused the same way through the API, before the proof from GitHub is checked. `anvil service import` on this server, which has no GitHub App, exits 1 naming `github.app.client_id`. No refusal records a service, and a name no pattern matches is created as usual |
| `TestServiceDeploy` | Engine, own server | A service keeps its deployment while deployed: `service deploy` with two offered gets the catalog's default, then refuses a second deployment. `service undeploy` removes it and keeps the service, repeating changes nothing, and the service can then be deployed self-managed, with undeploy warning about the cloud it deletes. A self-managed service can't be archived, and its delete names and warns about its own cloud. `create -deploy` alone gets the default, and `create -deploy -option flavor=spicy` gets `e2eslot` and the `note` that value implies |
| `TestServiceStopStart` | Engine, own server | Stopping and starting a deployment. `catalog show` says e2eplatform can stop and e2eslot can't. A deployment reached at an address shows it on `create -deploy`. `service stop` applies `anvil.stopped`, `service get` and `service list` show the deployment stopped with the same slot and address, and `service start` brings it back running. Repeating either changes nothing. A service with no deployment and one on e2eslot (named by its title) are refused with exit 1. Undeploying a stopped deployment clears it, so the next deploy runs |
| `TestServiceOptions` | Engine, own server | Service options: `service create -option` sets an option of the service with no deployment and the value reaches Terraform, one request sets the service's and the deployment's, a deployment's option without a deployment and `service deploy` with a service option are refused, and `null` returns to the default. `catalog show` lists the service's options and their choices (and descriptions in `-json`), and a value outside the choices is refused with them |
| `TestImmutableOption` | Engine, own servers | An immutable option keeps the value the service was created with, the default included, after a server with a new default takes over; another value or `null` is refused naming the stored value, and the same value changes nothing. `catalog show` marks it `fixed once set` |
| `TestTransientRetry` | Engine, own server | Anvil retries only failures it can tell are transient: with `ANVIL_RETRY_BACKOFF=2s,2s,2s`, a cloud that fails once with a `googleapi: Error 503` shows `Retrying` in `service get` and is listed by `operation list -state=retrying`, then its operation succeeds on attempt 2 with no second request. A cloud that always fails with a `googleapi: Error 400` fails at once on attempt 1, and `operation cancel` on that finished operation is refused |
| `TestServerWithoutAHome` | Engine (a local Git repository), own server | A server whose account has no home directory (`HOME` names a missing directory, the XDG variables are blank) clones its catalog with git and runs Terraform's init, apply and destroy through a create, a deploy and a delete, and makes nothing at that `HOME`: Terraform and git get their home under the data directory |
| `TestClusterSnapshot` | Engine, own server | `anvil cluster snapshot save` writes a file with mode 0600 and refuses to overwrite one. After a service is archived and another created, a developer's save and restore are refused naming the admin group, a file that isn't a snapshot is refused with nothing changed, and `restore` asks for confirmation. `restore -yes` brings back the service as saved (active, same generation) and drops the later one, and the server still takes writes |
| `TestAddon` | Engine, own server | Add-ons: services share one instance and each gets a tenant. Archive is refused. When a developer removes the add-on, its database is kept for 30 days and `service get` shows it. Attaching again uses the same database, also after an undeploy and a new deploy. On a server with a 1-second retention, Anvil deletes it in an operation requested by `anvil`. Deleting the last tenant removes the instance |
| `TestDeletionApproval` | Engine with a stateful e2eplatform slot, own server | Deleting data for good takes an admin's approval. A developer's undeploy and archive, and their early purge of an add-on's kept data, exit 1 with an approval request in the `-json` body and change nothing. The developer can list and read the request but not approve it. A denied request runs nothing, a service change outdates one, and an approved one runs as the developer's operation, naming the admin. An admin undeploys without a request |
| `TestBindings` | Under test | An operator manages a binding through the CLI: schema validation, revisions, a repeated create storing nothing, update, list and delete |
| `TestCloudBinding` | Engine, own server | Bindings on deployments: a deployment records its binding's revision, a binding update re-applies nothing, `service migrate` moves one service on confirmation, and a binding in use can't be deleted |
| `TestBindingMigration` | Engine, own server | Deployments created before bindings are migrated onto one at start: same generation, nothing re-applied, a second start storing nothing. After a binding update, `service plan -migrate` shows the slot's change (the plain plan shows none, and neither changes the service), and the `service migrate` confirmation shows the same plan before the migration applies it |
| `TestMovedSettings` | Under test, own server | A configuration file that still sets where Cloud Run services land in `settings "cloud_gcp"` warns, with the `anvil binding create` command, and offers the gcp deployment only once that binding exists |
| `TestCloudRun` | Under test | The real Cloud Run path: create, deploy by CI (the image goes, with its SBOM and provenance, only to the service's own image repository, never to ghcr.io; [docs/gcp.md](../docs/gcp.md#how-ci-deploys)), a committed `service.yaml` that sets memory, maximum instances, an environment variable and a secret the service's runtime identity reads ([docs/gcp.md](../docs/gcp.md#runtime-configuration)), public and private, those settings unchanged by the applies in between, rolling back by re-running an earlier deploy job ([docs/gcp.md](../docs/gcp.md#rolling-back)), archive and restore, stateful resources named before a delete, and the delete's image cleanup. Runs only when the server offers the gcp deployment; reads GCP with Application Default Credentials |
| `TestServerMetrics` | Engine with an `e2eflaky` cloud, own server | A server given `ANVIL_METRICS_LISTEN` serves Prometheus metrics there and not on the API's address: the worker pool, unfinished operations at zero, the build and the identity provider's metadata read at start. A create then counts as succeeded with Terraform's init and apply ok and its request under `POST /v1/services`, and a deploy to a cloud that always fails counts as a failed deploy with a failed apply |
| `TestServerTracing` | Engine with an `e2eflaky` cloud, own server | A server given `ANVIL_TRACING_ENDPOINT` exports traces over OTLP/HTTP to a stand-in collector. A create is one trace holding the API request, the apply and its terraform commands; the operation records it, the log lines for it carry its `trace_id`, and an OpenMetrics scrape has it as an exemplar. A deploy that fails marks its spans failed in a trace of its own |
| `TestCatalogRequirements` | Engine, own server | A catalog whose `terraform_version` constraint rules out the server's Terraform stops the server, naming the file, constraint and version |
| `TestCatalogRenamedAttribute` | Engine, own server | A catalog still using a renamed attribute (`keep_on_delete`) stops the server, naming the file, the old attribute and the new one |
| `TestCatalogRequired` | Own server | Anvil builds no catalog in: with none configured, or `builtin`, the server refuses to start and says what to set |
| `TestOperationRetentionRejected` | Engine, own server | A negative `ANVIL_OPERATION_RETENTION`, or one that is not a duration, stops the server at startup and the error names the setting |
| `TestRemovedVariables` | Engine, own server | A variable removed after v0.1.0 stops the server and names its replacement |
| `TestDroppedOption` | Engine, own server | An option the catalog no longer declares is dropped with a warning in the status, and the service still applies. `-option name=null` clears it, and the warning with it; null for a name never stored is refused |
| `TestTLS` | Engine, own servers | A server given a certificate and key (`ANVIL_TLS_CERT_FILE`, `ANVIL_TLS_KEY_FILE`) serves https. The CLI refuses its self-signed certificate naming `-tls-skip-verify`; with `ANVIL_TLS_SKIP_VERIFY=true` an engineer signs in to the https URL and runs commands, and `-tls-skip-verify` works too. A certificate without a key stops the server, naming the key's variable |
| `TestSignIn` | Under test | Signing in and roles: a command before `anvil login` says to sign in, login stores credentials only the user can read, `whoami` shows who the server takes the caller to be and their role, a GitHub token or no token is answered `401`, a viewer can list but not create, a developer can't write bindings, and `logout` signs out and revokes the sign-in at the identity provider. Skips with `ANVIL_E2E_URL` |
| `TestCatalogConverge` | Engine (a local Git repository with two tags), own servers | Two services applied with one catalog revision are marked outdated (`catalog_update`, and `catalog` in the list's OUTDATED column) once a server on another revision takes over. `service plan -json` on one shows the new revision's one in-place change and leaves the service as it was (same generation and last operation), shows in `operation list -kind=plan`, and is refused for a viewer. `service migrate -all -confirm=2` converges both: the list shows `-` for each, and there is nothing left to plan |
| `TestSettingsConverge` | Engine with an `e2eslot` cloud, own servers | Two services on a cloud that reads a setting are marked outdated (`settings_update`, `settings` in OUTDATED, and `service get` says so) once the server restarts with another value. A plan shows the slot's change in place; `service migrate -all -confirm=2` re-applies both at the same generation with the new value, and a second `migrate -all` finds nothing to do |
| `TestBindingConverge` | Engine with a stateful `e2eslot` cloud, own servers | Two services on one binding are marked `binding` after `binding update`. A plan with `-migrate` shows the stateful slot replaced; `service migrate -all` refuses, naming it and `-allow-replace`, and changes nothing; with `-allow-replace` both move to the new revision and the list shows `-`
| `TestInstallRelease` | None | A release installs as the docs say: it has a file for every platform and a `SHA256SUMS` listing exactly those, `gh release download` fetches this platform's file, which matches its checksum, holds only `anvil`, and reports the release's tag as its version. Changes nothing on GitHub; skips while the release has no files (before v0.3.0) |
| `TestUpgrade` | Under test, own servers | Upgrades converge: a service made by the baseline release is repeated against this checkout's server and applies with nothing to add, change, destroy or import, keeping every status value. The service's `ci.yml` is unchanged by the upgrade (the team owns it); set `ANVIL_E2E_BASELINE_CATALOG` to the catalog from before the change to exercise the move off the managed list. Skips without creating anything when the baseline predates the Raft store (commit `5086bf1`), because this checkout's server can't read the baseline's data directory |

`TestUpgrade` can't see rendering changes made in Go that leave the catalog's
files alone, since those don't re-apply.

## Adding a scenario

The harness grows with Anvil: a change that adds or changes something a user
does adds or extends a scenario in the same commit, and a row above.

- **Pick the catalog by what the scenario protects.** Anvil's own behavior (the
  engine) runs on the engine catalog: `engineCatalog` copies it into the
  scenario's directory, where the scenario may change the copy, and
  `startEngineServer` runs a server on it. What a real catalog builds
  (repositories, Cloud Run, a binding schema) runs on `ANVIL_E2E_CATALOG`,
  through the harness's server or `h.catalog`. When an engine scenario needs
  something the engine catalog lacks, add it there, keeping it free of providers
  and real resources.
- **One file per capability** (`service_test.go`, `cloud_test.go`, ...), **one
  `Test` per user workflow**, with `t.Parallel()`.
- **Document the scenario** in the doc comment above its `Test` function: what
  it protects and each step it checks. The table above is the summary.
- **Get service names from `h.newService(t)`.** It registers the cleanup, and
  cleanup only ever deletes names it handed out.
- **Act through the CLI** (`h.mustAnvil`, `h.anvil` with stdin for prompts),
  never by calling the API or GitHub directly, so the harness tests what users
  run. The exception is `h.api`, for an import with no proof from GitHub or
  with a person's token, which the CLI can't send.
- **Assert on contracts, not prose:** exit codes, `-json` output (declared in
  the harness's own structs, not imported, so API changes show up here), and the
  state on GitHub (`h.repo`, `h.repoHasFile`; add helpers like them for other
  systems). The CLI's wording is the unit tests' job.
- **Use `steps`** for workflows whose steps depend on each other; it stops at
  the first failure.
- **Wrap reads of external systems** that lag behind a change in `eventually`.
- **Clean up what `service delete` can't.** A scenario that creates
  something `service delete` can't remove (an AWS account) must clean it up
  itself, and say how in its doc comment.
