# Changelog

Releases are git tags `vMAJOR.MINOR.PATCH` ([Releases and upgrades](docs/releases.md)).
Until v1.0.0 a minor version may break, as semver allows for v0.x.

Each entry lists **Breaking catalog changes** explicitly: changes a catalog
(its `catalog.hcl`, definitions, modules or the values Anvil passes them)
must adapt to, or that change what an existing service's Terraform plans.
Other breaking changes, to the CLI, API or server configuration, are
listed under **Breaking changes**.

## v0.5.0 (2026-12-23)

Update the CLI together with the server. The new server refuses an older CLI
when it archives, deletes or migrates a service, or creates one with `-deploy`.
Then move the server to catalog `v0.8.0`, which needs this release and sets a
default deployment. Earlier catalogs still load.

### Breaking changes

- **A migrate names the plan it is based on.** `POST
  /v1/services/{name}/migrate` needs `plan={operation ID}`, a finished
  `?binding=latest` plan of the service. The server refuses it if the
  service, the catalog, the settings or a binding revision changed since. It
  also refuses a plan that replaces or destroys a stateful resource unless the
  request says `allow_replace=true`, as `anvil service migrate -allow-replace`
  now sends. An older CLI's migrate is refused with a `400`: update the CLI
  ([Migrating](docs/api.md#migrating)).
- **Deleting data for good takes the admin role.** This covers archiving or
  undeploying a service whose deployment declares `stateful` resources, which
  used to take the developer role. A developer who asks now gets a `403` and an
  approval request, and nothing changes until an admin approves it. Scripts
  that run these commands as a developer have to handle that
  ([Deleting data takes an admin](docs/cli.md#deleting-data-takes-an-admin)).
  Upgrade the catalog too, to `v0.8.0`, where only `gcpvm` and `gcpproject`
  deployments hold data. Earlier releases also declare the Cloud Run image
  repository `stateful`, so every Cloud Run service would need approval.
- **`anvil service plan -migrate`** replaces `-binding=latest`, so `-binding`
  names a binding on every command that takes it. The API is unchanged:
  the CLI still sends `?binding=latest`.
- **`anvil binding create -deployment=NAME`** replaces `-provider`. In the API
  and in stored records, a binding keeps its `provider` field, which holds
  the deployment's name. `anvil binding list` heads that column DEPLOYMENT,
  and `anvil binding get` shows it on a `Deployment:` line.
- **`anvil catalog show` lists what a developer can choose.** It shows the
  service, each deployment the server offers with its type and whether it can
  stop, and each add-on, with their options. An option without a default says
  `default set by the platform team`. Binding attributes, components and the
  deployments that aren't offered moved to `anvil catalog show -details`.
  Deployments are headed `deployment NAME` and add-ons `add-on NAME`, not
  `cloud` and `addon`. `-json` is unchanged.
- Messages say "deployment" where they said "provider" or "cloud" for one,
  such as `binding "gcp-shared" is for the gcp deployment, not aws`.
- **Archive, restore and delete are three commands.** `anvil service archive`
  archives (what `service delete` did), `anvil service restore` restores an
  archived service (what `service create` did to one), and
  `anvil service delete` always deletes for good (what `service delete -force`
  did). `-force` is gone from `service delete`. `service create` and
  `service import` refuse an archived service and point to `service restore`.
- **The API has the same three routes.** `POST /v1/services/{name}/archive`
  and `POST /v1/services/{name}/restore` are new. `DELETE /v1/services/{name}`
  only deletes, and needs `confirm={name}&permanent=true`. `force` is gone.
  `POST /v1/services` refuses an archived service with a `409`. A CLI up to
  v0.4.1 archives with `DELETE` and `confirm` alone, and deletes with
  `force=true`. The new server refuses both with a `400` that says to update
  the CLI, so an old CLI can't delete a repository it meant to archive.
  Update the CLI with the server.
- **A request names a deployment, not a type.** The `-type` flag is gone from
  `anvil service create` and `anvil service deploy`. Name the deployment with
  `-deployment=NAME` instead. In the API, `type` is gone from the bodies of
  `POST /v1/services` and `POST /v1/services/{name}/deployment`. Use
  `deployment`, or `"deploy": true` on `POST /v1/services` to ask for a
  deployment without naming one. Responses still report each deployment's
  type.
- **A request that names no deployment no longer gets the platform-managed
  one.** It gets the deployment the service's options imply, or else the
  catalog's default, or else the only one the server offers. If none of these
  applies, it is refused with a list of the deployments to choose from
  ([Requesting a deployment](docs/catalog-contract.md#requesting-a-deployment)).
  So on a server with several deployments and a catalog without
  `default_deployment`, `-deploy` alone is refused.

### Catalog changes

- **Catalog contract 5.** A catalog can now say three more things:
  - `default_deployment` in `catalog.hcl`: the deployment a request gets when
    it names none.
  - `implies` on the service: for one option with `choices`, the deployment
    and deployment options each value implies, such as the VM and ports a
    game template needs.
  - `descriptions`: one line about each option, which `GET /v1/catalog`
    returns.

  Anvil checks the names and values when it loads the catalog. Catalogs on
  contracts 2 to 4 load unchanged
  ([Moving to contract 5](docs/catalog-contract.md#moving-to-contract-5)).

### Added

- **Flags go anywhere.** `anvil service create orders -deploy` works, and so
  does `-help` after the name. `--` ends the flags.
- **Suggestions for typos.** A mistyped command or flag prints the error,
  the closest match (`services` gives `anvil service`, `ls` gives `list`)
  and the command that lists the rest, instead of the whole help.
- **`anvil help` takes a path.** `anvil help service create` prints the
  same as `anvil service create -help`.
- **Approval requests.** `anvil approval list`, `get`, `approve`, `deny` and
  `withdraw`, and the routes under `/v1/approvals`. The operation records who
  asked and who approved it. Restoring a snapshot closes the pending requests
  in it.
- **Kept data can be deleted before its date** with
  `anvil service addon purge ADDON NAME`. It takes the admin role, or an
  admin's approval.

### Changed

- **Shorter connection flags in help.** `-server` and `-tls-skip-verify`
  take one line each in every command's help. The full warning about
  `-tls-skip-verify` is in `anvil login -help` and
  [Using the CLI](docs/cli.md#servers-with-a-self-signed-certificate).
- **Help you can use at a glance.** Every command's help puts up to three
  examples right after what it does, and the `service` commands' help is
  about half as long, with the rest in [Using the CLI](docs/cli.md). Signing
  in is explained once, in `anvil -help`. `anvil catalog show` prints what
  each option is for when the catalog says, with one option per entry so it
  fits 80 columns.
- **Importing a repository asks GitHub for less.** `POST /v1/import-plans` and
  an import on `POST /v1/services` make their calls to GitHub together instead
  of one after another. Most of a preview's time is the catalog's own calls,
  so upgrade the catalog too, to `v0.8.0`.
- **Long polls have their own span name.** A request with `?wait` is traced as
  `GET /v1/operations/{id} (long poll)`, so the time it waits no longer counts
  as the route's latency. Update dashboards that select the old name.
  Waiting for another `terraform init` is now a span too.
- **An unsupported catalog contract reads plainly.** The server's refusal
  shows the contract as the catalog writes it, such as `6`, not a Go value.
  When the contract is newer than this Anvil reads, it says to upgrade Anvil.

## v0.4.1 (2026-12-22)

### Fixed

- **A server on a Mac starts with a catalog from GitHub.** Git tried to save
  the server's GitHub token in the macOS keychain, which could wait forever for
  a person to answer. Anvil no longer lets git save the token.

## v0.4.0 (2026-12-22)

### Breaking changes

- **The docs, the example configuration and CI use catalog `v0.7.0`.** It
  needs this release, so upgrade the server before you move its catalog. It
  also needs Terraform 1.16 or later. Remove `template_ref` from
  `settings "service"` first, or the server refuses to start. Catalogs on
  contract 2 or 3, such as `v0.5.0` and `v0.6.0`, still load.
- **Records live in an embedded Raft store.** The server no longer reads
  the records an earlier version kept as files in its data directory, and
  nothing migrates them ([Older
  releases](docs/releases.md#records-moved-into-an-embedded-store)).
- **The API's v0.1.0 leftovers are gone.** A service body no longer has the
  top-level `description` and `error`: read `spec.description` and the
  `Ready` condition under `status`. `?wait=true` no longer makes a write
  wait: every write that has work to do answers `202` with its operation,
  which you follow with `GET /v1/operations/{id}?wait=DURATION`. An error
  body no longer carries `service`. A `team` in a body is refused like any
  other unknown field, and `?team=` on the list is ignored.
- **Finished operations are removed after 90 days.** Asking for one that is
  gone is a `404`. A service's last operation is always kept. To change the
  period, set `operations { retention = "720h" }` or
  `ANVIL_OPERATION_RETENTION`, where `0` keeps every operation
  ([Configuration reference](docs/server.md#configuration-reference)).
- **Anvil needs Terraform 1.7.** The minimum was 1.6. The server refuses to
  start with an older version, and every service's root module requires it.
- **Removing an add-on keeps its data.** `anvil service addon remove` and
  `anvil service undeploy` used to destroy an add-on's data at once. They now
  keep it for 30 days, and the add-on's shared instance keeps running for as
  long. To delete the data at once, force delete the service.
- **A moved catalog tag stops the server.** The server records the commit a
  catalog tag names when it first fetches it. If the tag later names
  another commit, the server refuses to start, naming both, instead of
  running the new one; the unreachable-remote fallback doesn't hide it.
  Pin the commit you want, or remove the tag's entry from
  `<data_dir>/catalogs/refs.json` to accept the move ([Pin and protect the
  catalog](docs/server.md#pin-and-protect-the-catalog)).
- **You must be an admin of a repository on GitHub to import it.** `anvil
  service import` now signs you in to GitHub with a link and a code, and the
  server asks GitHub whether you are an admin of the repository. The
  developer role is still needed too. Update the CLI with the server: an
  older one can't import. A script can't import by itself, because a person
  has to approve the sign-in.

  In the API, `POST /v1/import-plans` and an import on `POST /v1/services`
  need the requester's GitHub App user token in an `Anvil-GitHub-Token`
  header, and answer `403` without it. The token is never logged or stored.
  The operation records the requester's GitHub login as `github_login`.

  To offer imports, a server needs a GitHub App with Device Flow enabled, and
  the App's client ID. Set the new `github.app.client_id`, unless
  `github.app.id` is already the client ID. `GET /v1/auth/config` serves it
  as `github.client_id`. A server without one warns at startup
  ([Proof from GitHub](docs/api.md#proof-from-github)).

### Breaking catalog changes

- **An add-on's `stateful` resources are kept when it is removed.** Until now
  Anvil only named them in warnings. It now keeps them for a time, with the
  tenant resources they depend on, and brings them back if the add-on is
  attached again. Check that they don't depend on a resource that gives the
  service access, because that would be kept too
  ([Kept data](docs/catalog-contract.md#kept-data)).
- **Teams own their Cloud Run configuration.** From the Laratechs catalog's
  `v0.7.0`, applying its gcp deployment no longer resets a service's memory,
  scaling or other runtime settings. New services from the `go`, `python`,
  `rust` and `typescript` templates keep them in a `service.yaml` in Cloud
  Run's own format. It replaces `.github/runtime-env.yaml` and
  `.github/runtime-secrets.txt`, which existing services can keep using
  ([Runtime configuration](docs/gcp.md#runtime-configuration)).
- **An add-on's instance outputs hold no secrets.** Anvil records them in
  plaintext and writes them into each tenant's Terraform variables, so the
  contract now forbids a secret there: the instance stores it where the
  tenant's provider can read it, such as a Secret Manager secret, and
  outputs its name. Anvil doesn't check. The Laratechs Postgres add-on
  already follows it: it outputs no secret
  ([Add-ons](docs/catalog-contract.md#add-ons-contract-3)).

### Added

- **Get a removed add-on's data back.** Any developer can attach the add-on
  again within 30 days, on the same binding, and it comes back with its data
  and options. `anvil service get` shows the kept data and when it will be
  deleted. On that date Anvil deletes it, as a `purge-kept-data` operation
  requested by `anvil` ([Remove an add-on](docs/cli.md#remove-an-add-on)).

  To change the 30 days, set `kept_data { retention = "720h" }` or
  `ANVIL_KEPT_DATA_RETENTION`. In the API, services have `status.kept_data`, and
  `GET /v1/addons` has `kept_data_retention` and, for each instance,
  `kept_data_services` ([Kept data](docs/api.md#kept-data)).
- **Stop and start a deployment.** `anvil service stop NAME` turns off the
  compute of a service's deployment and keeps everything else, such as its
  disk and address. `anvil service start NAME` turns it back on. The API
  routes are `POST /v1/services/{name}/stop` and `/start`, for the developer
  role. Each is an operation, retried and cancellable like any apply.
  `spec.stopped` is what was asked, and the deployment's status shows
  `stopped` once the apply succeeds. Deploying with new options, planning
  and migrating keep a stopped deployment stopped, and undeploying clears
  it. Only a deployment whose catalog definition supports it can stop. Any
  other request is a `409` that says why ([Stop and start a
  deployment](docs/cli.md#stop-and-start-a-deployment)).
- **Catalog contract 4.** A deployment definition may refer to
  `anvil.stopped`, which makes it one that can stop (`anvil catalog show`
  says `can stop`, the API `can_stop`), and its status may set `address`,
  where the service is reached when that isn't a URL. Contracts 2 and 3
  still load ([Moving to contract
  4](docs/catalog-contract.md#moving-to-contract-4)).
- **DNS names for VMs.** With the gcpvm deployment's `dns_zone` and
  `dns_domain` settings set, each gcpvm service gets a Cloudflare `A` record
  `<service>.<dns_domain>` to its static IP, and its address shows that
  name. The server needs `CLOUDFLARE_API_TOKEN` in its environment, and
  only then. Existing services get their record at their next apply, or
  with `anvil service migrate -all` ([VMs for game
  servers](docs/gcp-setup.md#vms-for-game-servers)).
- **A deployment without a URL reads well.** `anvil service get` shows a
  deployment's `address` and where to connect, and no longer prints an
  empty line for a deployment without a console link. `anvil service list`
  has an ADDRESS column (the URL, or the address) and marks a stopped
  deployment `(stopped)`.
- **Back up and restore the server's records.** An admin can save everything
  the server stores to a file with `anvil cluster snapshot save FILE`, and
  replace the records with `anvil cluster snapshot restore FILE`. The API has
  `GET` and `PUT /v1/cluster/snapshot`. The file holds binding values and
  add-on outputs, so keep it like a secret. It doesn't hold Terraform state
  ([Backup and restore](docs/server.md#backup-and-restore)).
- **Server metrics.** With `metrics { listen = "127.0.0.1:9464" }` (or
  `ANVIL_METRICS_LISTEN`), the server serves Prometheus metrics at
  `/metrics` on a listener of their own, over plain http and without
  sign-in: unfinished operations by state and kind, finished operations
  and how long they took, each Terraform command's duration and result, the
  worker pool's queue and busy workers, API requests by route and status,
  and calls to GitHub and the identity provider by status
  ([Metrics](docs/server.md#metrics)).
- **Traces.** With `tracing { endpoint = "http://tempo:4318" }` (or
  `ANVIL_TRACING_ENDPOINT`), the server sends OpenTelemetry traces that follow
  a request through its operation and Terraform. Log lines carry the trace's
  ID. Traces are off by default ([Traces](docs/server.md#traces)).
- **Services have an ID.** A service's `id` in the API stays the same for its
  whole life. A service created again under the same name after a force delete
  gets a new one. Its operations carry it as `resource_id`.
- **`anvil.imported` in the catalog contract.** A definition can tell a
  service made by `anvil service import` from one created from a template,
  so its modules can leave an adopted repository's own files alone. A
  catalog that uses it sets `requires_anvil` to this release
  ([Importing](docs/catalog-contract.md#importing-an-existing-repository)).
- **The import preview says what stays the same.** `anvil service import`
  now says that files the repository already has stay as they are. If Anvil
  adds no CI workflow, the preview also says that the repository keeps its own
  CI, which can read Anvil's variables from `.github/anvil-ci.env`. If the
  catalog would overwrite a file, the preview still lists it ([Bring an
  existing repository under
  Anvil](docs/cli.md#bring-an-existing-repository-under-anvil)).
- **Reserved repositories.** `github.reserved_repositories` (or
  `ANVIL_GITHUB_RESERVED_REPOSITORIES`) lists the repositories that can
  never become services, by name or pattern. Creating or importing a
  service whose name matches one is refused for every role, and the error
  names the pattern. The default,
  `anvil*`, covers Anvil, its catalog, docs site and templates, so a
  service named `anvil-...` can no longer be created
  ([Configuration reference](docs/server.md#configuration-reference)).
  An import checks the name before it asks GitHub whether you are an admin of
  the repository, so you never have to get admin on one that can't be
  imported.
- **Plans show the resources Anvil would stop managing.** A new catalog
  revision can have Anvil forget a resource, which means it stops managing
  the resource and leaves it as it is. `anvil service plan` and the preview in
  `anvil service migrate` used to mark these with an unexplained `?`. They now
  mark them with `.` and count them as `to forget`. A plan in the API has the
  count as `forget` ([Preview a change](docs/cli.md#preview-a-change),
  [Plans](docs/api.md#plans)).

### Fixed

- **Progress never shows more resources done than planned.** The CLI could
  show a count like `9/6` during an apply that replaced a resource.
- **The operation list filters by `retrying`.** `anvil operation list
  -state=retrying` and `?state=retrying` on the API were refused with a
  `400`, though `retrying` is an operation state. They now list the
  operations waiting to retry, such as the ones to cancel.
- **The server stops promptly while a client connects.** A connection
  accepted as the server began to stop could hold shutdown open for 5
  seconds; it is now closed at once, like other connections that haven't
  sent a request.
- **An undeploy requested during an apply is no longer forgotten.** When that
  apply succeeded, Anvil lost its record of the deployment to tear down. If the
  undeploy then failed, you could deploy the service again while the old
  deployment still existed. Anvil now refuses a new deployment until the
  undeploy succeeds, even if you request both at the same moment
  ([How Terraform does it](docs/how-it-works.md#how-terraform-does-it)).

## v0.3.0 (2026-12-06)

### Breaking changes

- **The Laratechs catalog's template setting is now a requester option.**
  The docs, `catalog.Example` and CI move to anvil-catalog `v0.5.0`, whose
  service offers `-option template=go|python|rust|typescript` on
  `anvil service create`, fixed once a service has it. It needs this
  release or later. Moving a server to it: remove `template` from
  `settings "service" { }` first, or the server stops at start naming it.
  Existing services, all from the Go template, record `go` at their next
  apply and change nothing.

### Added

- **Releases have files to install.** Every `v*` tag now gets a GitHub
  release with the CLI and server for Linux and macOS (amd64 and arm64) and a
  `SHA256SUMS`, built by CI, so neither the server's host nor an engineer's
  machine needs Go. Install the CLI with `gh release download`
  ([Using the CLI](docs/cli.md#set-up)), and the server as a file per release
  run by systemd ([Install it on a host](docs/server.md#install-it-on-a-host));
  `make dist` builds the same files from a checkout
  ([Releases and upgrades](docs/releases.md#release-files)).

- **Guidance for catalog and template authors** ([docs/authoring.md](docs/authoring.md)):
  publish an artifact only when something consumes it and the platform can
  delete it, and say so in the docs. The templates now follow it: a
  service's image goes, with its SBOM and provenance, only to its
  deployment's own image repository, and a service without a deployment
  publishes nothing. New services no longer get a ghcr.io package.

- **The server can serve https, and the CLI can reach a server with a
  self-signed certificate.** Give the server a certificate and key
  (`tls { cert_file, key_file }`, or `ANVIL_TLS_CERT_FILE` and
  `ANVIL_TLS_KEY_FILE`) and it serves https instead of http, so engineers
  can sign in to it from their own machines. `-tls-skip-verify` (or
  `ANVIL_TLS_SKIP_VERIFY=true`) has the CLI accept the Anvil server's
  certificate without checking who signed it; the identity provider and
  GitHub are still checked. A certificate the CLI refuses says so, and
  names the flag.

- **Settings reach running services, and `anvil service migrate -all`
  converges every outdated one.** A service records a digest of the
  settings its definitions read (`status.settings_digest`); when the
  operator changes them, a repeated request re-applies the service at the
  same generation, `service list` marks it `settings` in the `OUTDATED`
  column, and the API body carries `settings_update`. A service applied
  before this release converges once. The `OUTDATED` column also says
  `binding` for a deployment behind its binding. `anvil service migrate`
  now brings a service to the current catalog, settings and binding
  revisions, and `-all` does it for every outdated service: it shows each
  one's changes and plan, asks you to type the number of services
  (`-confirm=N`), submits them together (the server's workers bound how
  many run at once), reports each, and exits non-zero if any failed. This
  loosens migrating bindings "one service at a time". **Migrate, one
  service or all, now refuses a plan that replaces or destroys a stateful
  resource unless you pass `-allow-replace`**; it only warned before.
- **`anvil service plan NAME` previews what an apply would change.** It
  runs Terraform's plan for the service as the server would apply it now,
  with its catalog, settings and recorded bindings (`-binding=latest` moves
  each deployment's binding to its latest revision, to preview a migrate),
  and prints the counts, the resources behind them, and the stateful
  resources that would be replaced or destroyed. `-json` prints every change.
  It is a `plan` operation (`POST /v1/services/{name}/plan`), queued behind
  the service's other work, never retried, and it records nothing on the
  service. Developers and admins may run it. `anvil service migrate` now
  shows the same plan before it asks you to confirm, and warns when it would
  lose data in a stateful resource. `service get` points to it for a service
  marked outdated.
- **`anvil service list` and `get` mark a service last applied with another
  catalog revision.** The list has an `OUTDATED` column after `BINDING`
  (`catalog`, or `-`), `service get` gives both revisions, and the API body
  carries `catalog_update` (`applied` and `current`). Any request applies a
  service on the server's catalog, so this shows who a new catalog tag hasn't
  reached yet, and what a repeated `service create` would pick up. Archived
  services and services never applied aren't marked.
- **`anvil operation list`** shows the operations that changed services,
  newest first: for one service with `-service=NAME`
  (`GET /v1/services/{name}/operations`), or for every service
  (`GET /v1/operations`), filtered by `-state` and `-kind`, with cursor
  pagination and `-json`. Operations now record a `kind` (`create`,
  `import`, `update`, `restore`, `deploy`, `undeploy`, `migrate`,
  `archive`, `delete`, `attach-addon`, `detach-addon`); earlier ones have
  none. `anvil service get` shows the latest failed operation. Operations
  of force-deleted services are not listed, but they stay in the server's
  records.
- **Anvil retries an apply that failed for a transient reason** instead of
  waiting for someone to repeat the request: a rate limit (429), a GitHub or
  GCP 5xx, a network timeout or reset, or a DNS failure. It retries three
  times, after 1, 4 and 16 minutes (`ANVIL_RETRY_BACKOFF`, or
  `retry_backoff` in the configuration file, changes the waits; `none`
  turns retries off). The operation has the new state `retrying`, with
  `attempt` and `next_attempt_at`, and `anvil service get` shows
  `Retrying`. Other failures fail at once, as before. An admin stops a retry
  with **`anvil operation cancel ID`** (`POST /v1/operations/{id}/cancel`).
  Add-on instances aren't retried.

- **`anvil service undeploy NAME`** removes a service's deployment and
  keeps the service and its repository (`DELETE
  /v1/services/{name}/deployment`). It deletes what a force delete would of
  the deployment, with the same warnings: a self-managed deployment's whole
  cloud, and the tenants of its add-ons. It is idempotent. A deployment's
  type is now fixed only while the service has one, so a service can be
  deployed again, of either type, after an undeploy. The template's CI
  must skip delivery once the deployment's variables are gone: see the
  catalog's release notes.

- **`anvil service import NAME`** brings a repository that predates Anvil
  under it, as the service of the same name. It never adds application
  code. It first shows what it changes: the existing files Anvil's managed
  files overwrite, the files it adds, and the repository settings the
  catalog manages differently, and asks you to type the service name. The
  service then works as any other. `POST /v1/import-plans` returns the
  preview, and `POST /v1/services` takes `"import": true` with `?confirm=`.
  Terraform adopts the repository through a catalog's new `import { to, id }`
  block on its service, an additive part of contract 3: a catalog without it
  can't be imported into, and the Laratechs catalog's block needs this
  release or later. `anvil catalog render -import` renders it. The choice of
  whether Anvil's CI replaces an existing one waits for team-owned CI.

## v0.2.0 (2026-11-13)

### Breaking changes

- **`-option` on `anvil service create` no longer asks for a deployment.**
  An option may now belong to the service, so `-option` alone creates a
  service with nowhere to run, and a deployment's option without `-deploy`
  (or `-type`, `-deployment`, `-binding`) is refused, naming the
  deployment. Add `-deploy`.

- **Roles from the identity provider's groups: viewer, developer, admin.**
  Until now anyone who could reach Anvil could do everything. Now everyone
  signed in may read; members of `anvil-developers` may create and change
  services; and only members of `anvil-admins` may create, update or delete
  bindings, migrate services, and permanently delete them (`-force`). A
  caller without the role gets `403` naming the group. The groups come from
  the access token's `groups` claim, which the authorization server must be
  set up to send ([Okta setup](docs/okta.md#4-create-the-groups-and-the-groups-claim));
  without it everyone is a viewer. `auth.developer_group` and
  `auth.admin_group` (`ANVIL_AUTH_DEVELOPER_GROUP`,
  `ANVIL_AUTH_ADMIN_GROUP`) name other groups. `anvil whoami` and
  `GET /v1/whoami` show the role ([Roles](docs/api.md#roles)).

- **Anvil no longer takes GitHub tokens: sign in with `anvil login`.** The
  API accepts only access tokens the organization's identity provider
  minted for Anvil, and verifies them against the issuer's published keys:
  issuer, audience, expiry, and the CLI's client ID. A caller's GitHub
  token, which every request used to carry, is answered `401`. The CLI sends
  the token `anvil login` stored, refreshing it when it expires, and only to
  an `https` server or one on this machine; `ANVIL_TOKEN` is no longer read.
  The server refuses to start without `auth { issuer, client_id }`
  (`ANVIL_OIDC_ISSUER`, `ANVIL_OIDC_CLIENT_ID`;
  [Setting up sign-in with Okta](docs/okta.md)). The requester recorded on
  operations and bindings is now the identity provider's login, not a
  GitHub login, and the check that a caller is an active member of the
  GitHub organization is gone: what a caller may do is their role (above). New: `GET /v1/whoami`, which
  `anvil whoami` now shows.

### Fixed

- **An option the catalog no longer declares can be cleared.** A service
  that stored an option its catalog later dropped warned about it on every
  apply, and nothing could remove it: `-option name=null` was refused as an
  unknown name. Now `anvil service deploy -option name=null NAME` (`null`
  in the API's `options`) unsets a stored option the catalog no longer
  declares, the next apply clears the warning, and the warning gives the
  command. A value for such an option, and `null` for a name that is
  neither declared nor stored, are still rejected with the valid names
  ([Options](docs/catalog-contract.md#options)).

### Added

- **`anvil catalog render -option name=value`** renders a service as a
  requester's choices make it: options of the service or of the `-cloud`
  deployments, routed by name and checked as the server checks them.
  `deployment.name=value` names the deployment where two rendered ones
  declare the same option. A catalog can now test its options.

- **Immutable options.** A catalog may list options that are fixed once
  a service has them with `immutable = [...]` beside `options { }`, on
  the service, a deployment or an add-on. Anvil stores an immutable
  option's effective value, default included, when the service,
  deployment or add-on is created, so a later default never moves it,
  and answers `409` to another value. A service from before the option
  has the default, which Anvil records at its next apply.
  `GET /v1/catalog` marks them `immutable`, and `anvil catalog show`
  says `fixed once set`.

- **Option choices.** A catalog may list the values an option accepts
  with `choices = { name = [...] }` beside `options { }`, on the service,
  a deployment or an add-on. A value outside them is refused when it is
  requested, with the list, instead of failing in Terraform; a stored
  value a later catalog no longer lists fails the next apply, naming it.
  `GET /v1/catalog` and `anvil catalog show` list each option's choices.
  Additive under contract 3.

- **Service options: the service definition may declare `options { }`.**
  A catalog can now let a requester choose something for the service
  itself, not only for its deployment, and read it as `options.<x>` in the
  service definition. Requesters set both kinds with `-option` on
  `anvil service create` (`options` in the API), and Anvil gives each to
  the definition that declares it; `anvil service deploy` sets only the
  deployment's. The service's are stored in `spec.options` and listed by
  `anvil catalog show`. A catalog whose service and one of its deployments
  declare an option of the same name fails to load
  ([Options](docs/catalog-contract.md#options)).

- **The CLI looks after stored credentials.** Commands running at once take
  turns refreshing an expired token, so the identity provider's refresh
  token rotation never signs one of them out. `anvil logout` revokes the
  sign-in at the identity provider as well as removing it from the machine.
  A credentials file other users can read is refused, and a sign-in the
  provider has ended is removed
  ([Signing in](docs/cli.md#signing-in)).

- **Sign in with Okta: `anvil login`, `anvil whoami`, `anvil logout`.**
  The first step of replacing the GitHub token callers send today. A server
  with an `auth { issuer, client_id }` block (`ANVIL_OIDC_ISSUER`,
  `ANVIL_OIDC_CLIENT_ID`) serves it at `GET /v1/auth/config`, and
  `anvil login` signs in with the OAuth device flow and stores the
  credentials in a file only the user can read
  ([Setting up sign-in with Okta](docs/okta.md),
  [Signing in](docs/cli.md#signing-in)).

### Breaking catalog changes

- **Catalog contract 3 adds add-ons.** A catalog that sets
  `contract = 3` may declare `addon "<name>"` blocks: an `instance` shared
  by every service on one binding and a `tenant` per service
  ([Add-ons](docs/catalog-contract.md#add-ons-contract-3)). Contract 2
  still loads. The generated root module gains the variable `instance`,
  which a definition can't name, and `addon_<name>` keys in `settings` and
  `options`, which a deployment can't be named.

- **Catalog contract 2 replaces contract 1,** which Anvil no longer
  reads. Where a service runs is declared with
  `deployment "<name>" { type = ... }` in place of `cloud "<provider>"`;
  `type` is required and is `"platform-managed"` or `"self-managed"`. The
  service reads `children.deployment`, whose entries have `name` and
  `type` where `children.cloud`'s had `provider`. Two deployments may now
  declare the same Terraform provider. To move a catalog, set
  `contract = 2`, rename the blocks keeping their labels, add a `type`
  and rename the reference; generated addresses don't change, so
  existing services re-apply with nothing to change
  ([Moving from contract 1](docs/catalog-contract.md#moving-from-contract-1)).
- A Terraform `provider "<name>"` may be declared by only one definition
  (and once in it). Previously a second declaration silently replaced the
  first's configuration; now the catalog fails to load, naming both files.
  Declare each provider in one definition.
- A cloud's provider label must match `^[a-z][a-z0-9]{0,19}$`, the pattern
  the API accepts for a provider, so every cloud that loads can be
  requested. Labels such as `my_cloud`, or longer than 20 characters, no
  longer load.
- A definition's `status { }` may only set the keys Anvil declares (a
  service: `repository_url`, `ci_commit`, `image`; a cloud: `provider`,
  `kind`, `id`, `url`, `public`, `console_url`). Any other key used to be
  ignored; now the catalog fails to load, naming the key.
- `lifecycle { archive_targets }` is only for the service. On a cloud it
  used to be accepted and ignored (clouds aren't archived on their own);
  now the catalog fails to load.
- `lifecycle { keep_on_delete }` is renamed `destroy_on_delete`: it lists
  the addresses a force delete destroys (they stay in state for the
  teardown; everything else is forgotten), which the old name said the
  opposite of. Behavior is unchanged. A catalog still using
  `keep_on_delete` fails to load, with an error naming the new attribute;
  rename it.
- A cloud's provider `config` may only use `anvil.*` and `binding.*`, so
  one binding revision always configures the provider the same way. A
  cloud whose provider config reads `settings.*` (or `options.*` or a
  component) no longer loads; move the value into the cloud's
  `binding { }` block and read it as `binding.<x>`. The service's provider
  config is unchanged. The built-in aws cloud did this: its `region` moved
  from settings to its binding block (see Breaking changes).
- The built-in gcp and aws clouds declare `binding { }` blocks and read
  where they land as `binding.*`: the gcp cloud's `project_id`,
  `region` and `workload_identity_provider`, and all of the aws cloud's
  former settings. Their component inputs read `var.binding.<key>` instead
  of `var.settings.<key>`, with the same values; component names and
  module addresses are unchanged, so no resource changes. The gcp cloud's
  `google` provider now gets `project` and `region` from the binding. The
  gcp cloud keeps `public` as a setting; the aws cloud has no settings.
- Every generated root module declares `variable "binding"`, and
  `terraform.tfvars.json` carries a `binding` object (each binding-needing
  cloud's binding by definition key). It changes no resource.
- Each element of `children.cloud` (the generated `local.children_cloud`)
  has a `binding` attribute next to `provider` and `exports`: the binding
  revision the cloud uses, as `{ name, revision }`, or `null` for a cloud
  whose definition takes no binding. A service definition that only reads
  `exports` is unaffected, and it changes no resource.

### Breaking changes

- **`anvil cloud` and `anvil project` are removed,** with
  `-cloud` on `anvil service create`. Use `anvil service deploy NAME` and
  `anvil service create -deploy NAME`; `-type` chooses the type, and
  `-deployment=<name>` a deployment by name on a server that offers
  several of a type. `anvil cloud get` has no replacement:
  `anvil service get` shows the deployment.
- **A service has one deployment.** A request for a second, or for
  another type, is a `409`. Services that already have two keep them.
- **API:** `POST /v1/services/{name}/deployment` replaces
  `POST /v1/services/{name}/clouds`, and takes `type` and `deployment`
  where that took `provider`. `POST /v1/services` takes `type` and
  `deployment` where it took `cloud`. `GET
  /v1/services/{name}/clouds/{provider}` and the deprecated
  `POST /v1/services/{name}/projects` are removed. Field errors name
  `deployment` where they named `cloud`.
- Anvil no longer builds a catalog in. Its content moved, with its
  history, to [Laratechs/anvil-catalog](https://github.com/Laratechs/anvil-catalog);
  tag `v0.1.0` is the catalog this release used to build in, unchanged.
  `catalog { source }` (`ANVIL_CATALOG`) is now required, and the server
  refuses to start without it or with `source = "builtin"`, saying what to
  set. Upgrade by setting it before starting the new release:

  ```hcl
  catalog {
    source = "git::https://github.com/Laratechs/anvil-catalog.git?ref=v0.1.0"
  }
  ```

  Existing services converge with no Terraform changes (the same modules
  at the same addresses; `TestUpgrade` checks it). Their
  `status.catalog_revision` changes from `builtin-<hash>` to the commit
  at their next apply. The catalog repository is public, so the server
  fetches it with no credentials; it needs git on its `PATH`. A dev
  server needs a checkout: `ANVIL_CATALOG=../anvil-catalog anvil server`.
  `anvil catalog render` needs `-catalog` too.
- The catalog's content tests (every cloud combination through terraform
  validate and an apply with mock providers) moved to the catalog
  repository as `tests/run.sh`, which renders with `anvil catalog render`.
  Anvil's CI runs it against the catalog tag servers run, and nightly
  against the catalog's `main`. `ANVIL_TEST_CATALOG` and
  `TestCatalogAppliesWithMocks` are gone.
- Where the built-in clouds land is a cloud binding now, not settings.
  A cloud is offered only while a valid binding for its provider
  exists, and its definition has no `enabled_when` any more:

  | Cloud | Binding (required in bold) | Settings |
  | --- | --- | --- |
  | gcp | **`project_id`**, `region` (`us-central1`), **`workload_identity_provider`** | `public` |
  | aws | **`email_template`**, `parent_id` (`""`), `portal_url`, `region` (`us-east-1`) | none |

  To upgrade, start the server with your settings unchanged: it migrates
  existing clouds onto a binding made from them (see below), then warns
  asking you to remove them from `settings "cloud_gcp"` /
  `settings "cloud_aws"`. With no existing clouds of a provider it makes
  no binding; the warning then gives the exact `anvil binding create`
  command, values included, and the cloud isn't offered until a binding
  exists. An aws binding made with only `region`
  becomes invalid, as `email_template` is required: add it with
  `anvil binding update -set email_template=... NAME`. With the same
  values, existing services re-apply with no Terraform changes.
- A setting attribute the catalog doesn't declare stops the server from
  starting, naming the definition and attribute, and the file and line when
  it comes from a `settings` block (or `ANVIL_SETTINGS` and its path).
  Before, it was silently dropped, so a setting the catalog renamed lost the
  operator's value. A server configuration with stale settings must remove
  or rename them; the error lists the settings the definition declares.
  One exception: an attribute the definition's `binding { }` block
  declares instead moved to bindings, so the server still starts (the
  binding is created through it), ignores the value and logs a warning
  with the file and line asking to remove it, and, while no valid binding
  for the provider exists, the `anvil binding create` command holding the
  values.
- The MVP's settings variables are removed. The server refuses to start
  while one is set, naming its replacement, so no value is silently lost.
  Set each in the configuration file's `settings` block (or
  `ANVIL_SETTINGS`), or in a cloud binding, instead:

  | Removed variable | Replacement |
  | --- | --- |
  | `ANVIL_REGISTRY` | `settings "service" { registry = ... }` |
  | `ANVIL_REPO_VISIBILITY` | `settings "service" { visibility = ... }` |
  | `ANVIL_AWS_REGION` | `region` of an aws binding (`anvil binding create -provider=aws -set region=...`) |
  | `ANVIL_AWS_PARENT_ID` | `parent_id` of an aws binding |
  | `ANVIL_AWS_EMAIL_TEMPLATE` | `email_template` of an aws binding |
  | `ANVIL_AWS_PORTAL_URL` | `portal_url` of an aws binding |
- API: service bodies no longer have the MVP's deprecated top-level
  `repository_url`, `image`, `gcp_project` and `aws_account`. Read
  `status.repository_url`, `status.image` and `status.clouds` (one entry
  per cloud, with its `provider`) instead. The CLI already read only
  `status`, so v0.1.0's CLI works against this server.
- Archiving a service (`anvil service delete` without `-force`, or
  `DELETE /v1/services/{name}` without `force=true`) now tears down its
  clouds' resources to save cost: the same `destroy_on_delete` set a force
  delete destroys (for Cloud Run, the Cloud Run service, its image
  repository with its images, and its service accounts), before archiving
  the repository. Before, clouds kept running. The service and its clouds
  stay on record, with no cloud in `status.clouds` while archived;
  restoring (`anvil service create`) runs a full apply that recreates
  them, so a restored Cloud Run service has a new image repository and
  serves the placeholder until CI deploys again. An archive is now
  refused (`409`), like a force delete, while the service has a cloud
  whose definition has no `destroy_on_delete` (the AWS account). A
  service archived by an earlier release is torn down the next time it is
  re-applied (archiving it again after an upgrade); one with an AWS
  account keeps it, with a warning.

### What's in it

- **Add-ons, starting with a database.** `anvil service addon add
  postgres NAME` gives a service with a platform-managed deployment a
  tenant on a shared PostgreSQL instance, created with the first tenant
  and deleted with the last; `anvil service addon remove` deletes the
  tenant and its data, after a confirmation, and `anvil addon list` shows
  the instances and their tenants. A service with an add-on can't be
  archived, and a force delete warns about its data. The API gains
  `POST`/`DELETE /v1/services/{name}/addons/{addon}` and `GET /v1/addons`;
  operations have a new step, `waiting`, while an instance is created.
  `anvil catalog render` takes `-addon`, `-instance-outputs` and
  `-instance`.
- **Self-managed GCP projects.** Catalog v0.3.0 has `gcpproject`:
  `anvil service deploy -type=self-managed NAME` gives a service a GCP
  project of its own, in the folder a `gcpproject` binding names, with an
  image repository and a CI identity, and sets the CI variables so the
  template's new `push` job publishes each merge's image there. Delivery
  is the team's: nothing deploys it
  ([Self-managed projects](docs/gcp-setup.md#self-managed-projects)).
  Examples and CI now pin catalog `v0.3.0`, which needs this release.
- **Deleting a service's own cloud.** `anvil service delete -force`
  deletes a self-managed deployment's cloud with everything in it, and
  says so before asking for the service name. Archiving such a service
  is refused, as an archive would delete the cloud and a restore couldn't
  bring its contents back. Service bodies give each deployment's `type`
  in `status.clouds`.
- **`anvil service migrate NAME`** moves a service's deployment to the
  latest revision of its binding and applies it, which is how a change
  to where deployments land reaches a running service. It names the
  values that change and the deployment's stateful resources, and asks
  for the service name. `anvil service list` has a `BINDING` column that
  marks services behind their binding, `anvil service get` says so too,
  and service bodies list them under `binding_updates`
  (`POST /v1/services/{name}/migrate`). Ordinary requests still never
  move a deployment.
- **Deployments.** Where a service runs is its deployment, which is
  platform-managed (on the shared infrastructure the platform team runs)
  or self-managed (a cloud of the service's own). `anvil service deploy`
  gives an existing service one, platform-managed unless `-type` says
  otherwise, and `anvil service create -deploy` does it at creation. A
  service has one deployment and its type can't change; a service
  without one can get either later. `anvil service get` shows the
  deployment's options and binding.
- The documentation is published at
  <https://laratechs.github.io/anvil-docs/>, from this repository's docs
  which every push to `main` that changes docs updates (the
  `publish-docs` workflow, with a deploy key on `anvil-docs`; see the
  README's "Publishing the docs"). The README is now a short entry
  point: what was in it is one file per page under `docs/` (how Anvil
  works, the CLI, the API, running the server, releases and upgrades,
  decisions and limitations), Cloud Run is split into
  [what a service gets](docs/gcp.md) and the operators'
  [setup](docs/gcp-setup.md), and [docs/testing.md](docs/testing.md)
  explains how Anvil is tested. `go test ./...` checks the docs' links and
  refuses internal hosts and names in them, and CI builds the site from
  every change's docs.
- The catalog contract v1 is published as
  [docs/catalog-contract.md](docs/catalog-contract.md): what a catalog
  may declare and rely on, as implemented, and its known limitations.
  `CONTEXT.md` defines a cloud binding (where a provider's clouds
  land) and narrows a setting to how something is deployed, and
  `anvil binding` help no longer describes a binding in GCP terms, nor
  the deprecated `anvil project create -cloud` help a provider as
  "gcp" or "aws".
- Existing clouds are migrated onto bindings when the server starts. For
  each cloud definition with a `binding { }` block, clouds that record no
  binding get one made from the values the block declares in the server's
  settings for that definition (`settings "cloud_gcp"` as configured,
  though the catalog otherwise ignores them now that clouds read bindings): the
  binding named after the provider (`gcp`) at revision 1, or the revision
  of it that already says the same. Recording it is not a new generation,
  queues nothing and changes no Terraform. Settings that say how a cloud is
  deployed (gcp `public`) stay settings. A second start changes nothing,
  and a provider without such clouds gets no binding. When the settings
  are missing or not a valid binding, or the provider's binding says
  something else, the server starts, warns naming each unbound cloud and
  why, and their applies, archives and force deletes fail with an error
  saying to fix the settings and restart; such clouds no longer render
  with the provider's only valid binding.
- A cloud references a binding revision. A new cloud whose definition
  takes a binding records the binding it lands with and that binding's
  current revision: `anvil cloud create -binding NAME` (and
  `anvil service create -cloud ... -binding NAME`, `"binding"` in the API
  requests) chooses it, and without one the provider's only valid binding
  is used; none, or several, is a field error. Applies, archives and
  force deletes render the cloud from its recorded revision, so updating
  a binding never re-applies existing clouds, and only clouds created
  afterwards get the new revision. `anvil cloud get` and the cloud body's
  `spec.binding` show it as `{name, revision}`. An existing cloud keeps
  its binding (naming another is a `409`); force delete releases it, so
  the binding can then be deleted. Clouds created before this release
  record none and keep rendering with the provider's only valid binding
  until the migration described above gives them one.
- Cloud definitions declare what a binding for their provider carries in a
  `binding { }` block (Terraform type constraints with `optional()`
  defaults, like settings and options), and read it as `binding.<x>`, with
  defaults applied, and `binding.name`. Binding writes are checked against
  the block (an undeclared attribute, a missing required one, or a wrong
  type is a field error naming the attribute) and stored in the declared
  types. A cloud with a binding block can be requested only while a valid
  binding exists for its provider; a cloud without one takes no binding.
  `GET /v1/catalog` and `anvil catalog show` list each binding schema, and
  `anvil catalog render -bindings FILE` supplies bindings to render with.
- A provider block takes an optional `version` constraint, written into
  the generated root module's `required_providers`.
- A definition can mark the resources that hold data with
  `lifecycle { stateful = [...] }` (component-relative addresses, checked
  like `destroy_on_delete`), on the service and on clouds. `anvil service
  delete` names them before you confirm: a force delete all of them, an
  archive its clouds'. Service bodies list them under `stateful` (each
  with its root-module `address`, and its `cloud` provider for a cloud's),
  and `anvil catalog show -json` under each definition's `stateful`. The
  built-in gcp cloud marks its image repository. This changes no
  Terraform, so existing services plan no changes.
- `catalog.hcl` takes two optional version constraints, checked when the
  catalog loads: `requires_anvil` (against Anvil's release; development
  builds aren't checked) and `terraform_version` (against the server's
  Terraform, and added to the generated root module's `required_version`
  beside Anvil's `>= 1.6`). The server refuses to start, naming the
  constraint and the actual version, when one isn't met.
- Concurrent requests no longer fail with "Failed to load plugin schemas".
  A new service's first `terraform init` reused the cached provider
  only after downloading it again and rewriting the cached binary in
  place, which broke it for any service applying at that moment. The
  server now sets `TF_PLUGIN_CACHE_MAY_BREAK_DEPENDENCY_LOCK_FILE=true`
  with its plugin cache, so inits reuse what is cached (a service's
  `.terraform.lock.hcl` then records only the server platform's hash), and
  runs one `terraform init` at a time; applies still run in parallel.
- A cloud carries its catalog definition's `title`: `title` on
  `GET /v1/services/{name}/clouds/{provider}` and on each of a service's
  `status.clouds`. The CLI names clouds by it ("Cloud Run service" for
  the built-in gcp cloud) instead of hard-coded labels, so a catalog's new
  provider shows its own name; before a cloud exists, progress lines name
  it by provider ("Applied (gcp cloud)").
- The CLI's hints and help are catalog-neutral: `anvil service get` no
  longer suggests `gcloud auth print-identity-token` for a private URL
  (it says the URL requires credentials its cloud accepts) or
  `go run .` after cloning, and `anvil cloud` help points to
  `anvil catalog show` instead of describing GCP and AWS.
- Re-applying a service with the gcp cloud no longer changes its Cloud Run
  service. The API returns a service-level `scaling` block (Cloud Run's
  default, 0 minimum instances) that the built-in `gcp-cloud-run`
  component didn't declare, so every re-apply, such as after a catalog
  change, planned removing it. The component now declares that default.
- Ctrl+C at `anvil service delete`'s confirmation prompt ends the command
  ("stopped at the confirmation; nothing was changed"). It used to be
  ignored until you pressed Return, and the terminal status
  (OSC 7501) kept showing the command as waiting on you.

## v0.1.0 (2026-11-06)

The first release: the baseline catalogs name in `requires_anvil` and the
upgrade scenario (`TestUpgrade`) upgrades from.

### Breaking catalog changes

None: this is the first release. The catalog contract (v1) is provisional
until anvil 1.0.

### What's in it

- `anvil server` runs the API and a worker pool, configured by an HCL file
  (`anvil server -config`, or `ANVIL_CONFIG`), or with no configuration in
  dev mode. It acts on GitHub as a GitHub App, or a token for development.
- `anvil service create|get|list|delete` create a repository from the
  template with CI that publishes a versioned image to ghcr.io, archive and
  restore it, and force delete it. Every change is an operation that is safe
  to repeat; `anvil operation wait` picks one back up. Services have no
  owning team.
- `anvil cloud create|get` add a cloud to a service. The `gcp` cloud is a
  Cloud Run service in the organization's shared project that the
  repository's CI deploys to, public by default (`-option public=false`
  per service, `cloud_gcp.public` for the default). The `aws` cloud is an
  AWS account.
- A catalog defines what services and clouds are made of. The default
  catalog is built in; a server can pin another with `catalog.source`.
  `anvil catalog show` and `anvil catalog render` inspect it.
- `anvil version` prints the client's and the server's versions.
