# Running the server

`anvil server` runs the API and a pool of workers. It needs **Terraform 1.7+**
and **git** on its `PATH`, a **catalog**, and an **identity provider** that
engineers sign in to ([Setting up sign-in with Okta](okta.md)). Everything
else has a default.

## Try it locally

In a checkout, with the GitHub CLI signed in,
[Laratechs/anvil-catalog](https://github.com/Laratechs/anvil-catalog) cloned
beside it, and an Okta authorization server (the free Integrator plan is
enough; [Setting up sign-in with Okta](okta.md) creates one). Start the
server in one terminal, and sign in from another:

```
export ANVIL_OIDC_ISSUER=https://<your-okta-domain>/oauth2/<id>
export ANVIL_OIDC_CLIENT_ID=<the CLI application's client ID>
ANVIL_CATALOG=../anvil-catalog go run ./cmd/anvil server   # terminal 1

anvil login                                                # terminal 2
```

A dev server acts as your `gh auth token` and keeps records and Terraform state
in the `.anvil` directory. It creates repositories with CI. To offer
deployments such as Cloud Run, create a cloud binding
([below](#settings-bindings-and-options)).

## Deploy it

A deployed server has its own GitHub identity, a
[GitHub App](github-app.md), and a state bucket. Describe them in an HCL file:

```hcl
# /etc/anvil/anvil.hcl
data_dir = "/var/lib/anvil"

github {
  app {
    id               = "123456" # see github-app.md
    private_key_file = "/secrets/github-app.pem"
  }
}

catalog {
  source = "git::https://github.com/Laratechs/anvil-catalog.git?ref=v0.7.0"
}

terraform {
  state {
    bucket = "anvil-state"
  }
}
```

```
anvil server -config=/etc/anvil/anvil.hcl
```

[Install it on a host](#install-it-on-a-host) puts a release there and runs
it with systemd.

**[anvil.example.hcl](../anvil.example.hcl)** lists every attribute with its
default. The file is the preferred way to configure the server: it is one
reviewable, version-controlled description of the server. The server refuses to
start on an unknown attribute or block, naming the line, so a typo can't
silently fall back to a default.

How the server reads configuration:

- Relative paths in the file are relative to the file.
- Every attribute can also be set with an environment variable, which wins
  over the file (the server logs a note for each one it overrides). `-listen`
  and `-data-dir` win over both.
- The file holds no secrets. Anvil's GitHub identity in it is the App's ID and
  the *path* to its key. The one secret-valued setting, `ANVIL_GITHUB_TOKEN`,
  is accepted only from the environment.

## Install it on a host

Every [release](releases.md#release-files) has a Linux binary for amd64 and
arm64. Install each release as a file of its own and point `anvil` at the one
that runs, so an upgrade adds a file and moves a link, and the previous
release stays beside it. Download it wherever you're signed in to the GitHub
CLI as someone who can read Laratechs/anvil: on the host, or on your own
machine, then copy the two files over.

```
v=v0.4.1   # the release to install
cd "$(mktemp -d)"
gh release download "$v" -R Laratechs/anvil -p "anvil_${v}_linux_amd64.tar.gz" -p SHA256SUMS
sha256sum --ignore-missing -c SHA256SUMS
tar -xzf "anvil_${v}_linux_amd64.tar.gz" anvil
sudo install -m 0755 anvil "/usr/local/bin/anvil-$v"
sudo ln -sfn "anvil-$v" /usr/local/bin/anvil
```

The host also needs **Terraform**, at a version the catalog's
`terraform_version` allows ([Choose a catalog](#choose-a-catalog)), and
**git**, on the server's `PATH`. The server refuses to start with a
Terraform the catalog rules out.

### Run it with systemd

Run the server as an account of its own. It needs no home directory:
Terraform and git get theirs under the data directory.

```
sudo useradd --system --no-create-home --shell /usr/sbin/nologin anvil
```

The files the configuration names, such as the GitHub App's key and the TLS
key, must be readable by that account and nobody else: owned by `anvil`,
with mode `0600`. Then describe the service:

```ini
# /etc/systemd/system/anvil.service
[Unit]
Description=Anvil server
After=network-online.target
Wants=network-online.target

[Service]
User=anvil
ExecStart=/usr/local/bin/anvil server -config=/etc/anvil/anvil.hcl
# Makes /var/lib/anvil, the configuration's data_dir, owned by anvil.
StateDirectory=anvil
StateDirectoryMode=0700
Restart=on-failure
# On stop the server lets the Terraform applies it is running finish, and
# some (a Cloud SQL instance) take many minutes. Signal only the server,
# so Terraform isn't interrupted, and give it time.
KillMode=mixed
TimeoutStopSec=30min

[Install]
WantedBy=multi-user.target
```

```
sudo systemctl daemon-reload
sudo systemctl enable --now anvil
journalctl -u anvil -f
```

Environment variables the server reads, such as
`GOOGLE_APPLICATION_CREDENTIALS` on a host outside Google Cloud, or
`CLOUDFLARE_API_TOKEN` for DNS names on VMs, go in `Environment=` lines
under `[Service]`. Anyone on the host can read a unit file, so put a
secret such as the token in a file only root can read (mode `0600`) and
name that file with `EnvironmentFile=` instead. On a Google Cloud VM, the server uses
the VM's service account.

`anvil version`, run against the server, reports the release it runs. To
move it to another release, see
[Upgrading a server](releases.md#upgrading-a-server).

## Serve over https

The CLI sends sign-in credentials only over https, or over http to the same
machine, so engineers can't sign in to a server on another machine that
serves plain http. Either put a proxy or load balancer that terminates TLS
in front of it, or give the server a certificate and key, and it serves https
itself:

```hcl
tls {
  cert_file = "/secrets/anvil.crt" # PEM: the certificate, then any intermediates
  key_file  = "/secrets/anvil.key" # PEM: its private key; the file holds only the path
}
```

The server reads both when it starts and refuses to start if either is
missing or they don't match, so restart it after renewing the certificate.
Engineers then use `https://` in `ANVIL_URL`.

A certificate from an authority engineers' machines already trust needs
nothing more. For one they don't, such as a self-signed certificate while
trying Anvil out, the CLI refuses the server until told not to check it:
`-tls-skip-verify`, or `ANVIL_TLS_SKIP_VERIFY=true` ([Using the CLI](cli.md#servers-with-a-self-signed-certificate)).

## Metrics

The server can serve Prometheus metrics at `/metrics` on a listener of their
own, so you can see how much work is waiting, how long applies take, and
whether calls to GitHub or the identity provider are failing:

```hcl
metrics {
  listen = "127.0.0.1:9464" # or ANVIL_METRICS_LISTEN
}
```

Without it there is no metrics listener. It serves plain http and asks
nobody to sign in, because Prometheus can't sign in with Okta. What it shows
is counts and durations, never a service's name, a requester or a secret,
but choose an address only Prometheus can reach: the loopback interface with
Prometheus or an agent on the same host, or a private network. The API's own
listener doesn't serve `/metrics`. A taken address stops the server at
start.

| Metric | Type | Labels | What it shows |
| --- | --- | --- | --- |
| `anvil_operations` | gauge | `state`, `kind` | Unfinished operations, read from the store at every scrape. `state` is `queued`, `running` or `retrying`; every state and kind is reported, zero or not |
| `anvil_operation_duration_seconds` | histogram | `kind`, `outcome` | Time from an operation's request to its end, which is what its requester waits, retries included. `outcome` is `succeeded` or `failed` (a cancelled operation fails). Its `_count` is the operations finished |
| `anvil_terraform_command_duration_seconds` | histogram | `command`, `result` | Each terraform command: `command` is `init`, `apply`, `output`, `plan`, `show` or `state` (a teardown is an `apply`); `result` is `ok` or `error`. Calls to a cloud happen inside Terraform, so a failing cloud shows here |
| `anvil_queue_services` | gauge | | Services waiting for a worker. One waiting to retry, or behind another server's lease, isn't queued until its wait is over |
| `anvil_workers_busy` | gauge | | Workers running Terraform for a service |
| `anvil_workers` | gauge | | The size of the worker pool (`workers`) |
| `anvil_http_requests_total` | counter | `route`, `code` | API requests. `route` is the route's pattern, such as `GET /v1/services/{name}`, or `unmatched`; `code` is the status code |
| `anvil_outbound_request_duration_seconds` | histogram | `system`, `code` | Requests Anvil made itself. `system` is `github` or `identity_provider`; `code` is the status code, or `error` when there was no response |
| `anvil_build_info` | gauge | `version` | Always 1; `version` is the server's release |

`kind` is an operation's kind: `create`, `import`, `update`, `restore`,
`deploy`, `undeploy`, `stop`, `start`, `migrate`, `archive`, `delete`,
`attach-addon`, `detach-addon`, `plan` or `purge-kept-data`, or `unknown` for
one recorded before operations had kinds. The Prometheus client's own `go_*`
and `process_*` metrics are served too.

Some questions they answer:

- Is work piling up? `anvil_queue_services` stays above zero, or
  `anvil_workers_busy` equals `anvil_workers` for long.
- Are applies failing?
  `rate(anvil_terraform_command_duration_seconds_count{command="apply",result="error"}[1h])`.
- How long do developers wait? `histogram_quantile(0.9,
  sum by (le, kind) (rate(anvil_operation_duration_seconds_bucket[1d])))`.
- Is GitHub refusing Anvil? `anvil_outbound_request_duration_seconds_count`
  with `system="github"` and a `code` of `401`, `403`, `5xx` or `error`.

## Traces

The server can send OpenTelemetry traces over OTLP/HTTP to Grafana Tempo, or
to a collector in front of it:

```hcl
tracing {
  endpoint = "http://tempo:4318" # or ANVIL_TRACING_ENDPOINT
}
```

Without it nothing is traced. An endpoint without a path gets OTLP's
`/v1/traces`. The standard variables set the rest: `OTEL_SERVICE_NAME`
(default `anvil`), `OTEL_RESOURCE_ATTRIBUTES` (such as
`deployment.environment.name=prod`), `OTEL_TRACES_SAMPLER` (default: every
trace), and `OTEL_EXPORTER_OTLP_HEADERS` for an endpoint that wants a token.
An endpoint that is down loses spans, logs a warning and affects nothing else.

**One request is one trace.** The operation a request creates records its
`traceparent`, and the work done for it later joins that trace: the apply,
each retry, a plan, and a resume after a restart. When one apply carries out
several requests, it joins the newest one's trace and links to the others. A
caller that sends a `traceparent` header, such as a CI job, has the request
join its own trace.

| Span | What it is |
| --- | --- |
| `POST /v1/services`, ... | An API request, named by its route. `/healthz` isn't traced |
| `GET /v1/operations/{id} (long poll)` | A request with `?wait`, which takes as long as the change it waits for. Leave it out of latency panels and alerts |
| `reconcile service` | One apply attempt, or a teardown |
| `plan service` | One plan |
| `reconcile instance` | Creating, updating or destroying an add-on's shared instance. It starts a trace of its own |
| `wait for terraform init` | Waiting for another `terraform init` to finish, since the server runs one at a time |
| `terraform init`, `terraform apply`, ... | Each terraform command. Calls to a cloud happen inside it |
| `github GET`, `identity_provider GET`, ... | Each request Anvil made itself |

Spans name what they are about in `anvil.service.name`, `anvil.operation.id`,
`anvil.operation.kind`, `anvil.generation`, `anvil.attempt` and
`anvil.instance.name`. So in Tempo, `{ span.anvil.service.name = "orders" }`
finds a service's traces. The trace ID of an operation is the second field of
its `traceparent` (`anvil operation get -json <id>`).

A span is sent when it ends, so a running apply shows its finished terraform
commands before the apply itself. An apply cut off by a crash sends no span.

### Correlating in Grafana

- **Logs:** a line the server logs for a traced request or apply has
  `trace_id` and `span_id`.
- **Metrics:** with tracing on, `anvil_operation_duration_seconds`,
  `anvil_terraform_command_duration_seconds`,
  `anvil_outbound_request_duration_seconds` and `anvil_http_requests_total`
  carry [exemplars](https://prometheus.io/docs/specs/om/open_metrics_spec/#exemplars)
  labelled `trace_id`. Prometheus keeps them only when started with
  `--enable-feature=exemplar-storage`.

Point Grafana's data sources at each other, for example when provisioning them:

```yaml
apiVersion: 1
datasources:
  - name: Prometheus
    type: prometheus
    uid: prometheus
    url: http://prometheus:9090
    jsonData:
      exemplarTraceIdDestinations:
        - name: trace_id
          datasourceUid: tempo
  - name: Tempo
    type: tempo
    uid: tempo
    url: http://tempo:3200
    jsonData:
      tracesToMetrics:
        datasourceUid: prometheus
        queries:
          - name: Terraform apply p95
            query: histogram_quantile(0.95, sum by (le) (rate(anvil_terraform_command_duration_seconds_bucket{command="apply"}[5m])))
```

If the server's log goes to Loki, add a derived field there that matches
`"trace_id":"(\w+)"` and links to Tempo.

With tracing on, a scraper that asks for the OpenMetrics format gets it, which
is how exemplars travel; Prometheus asks. OpenMetrics writes a bucket's bound
as `le="1.0"` where the text format writes `le="1"`. Prometheus 3 stores both
the same way; on Prometheus 2, turning tracing on starts new bucket series, so
check queries that name an `le` value.

## Choose a catalog

`catalog { source = "..." }` is required: a directory, or a Git source pinned
to a tag or commit (`git::https://github.com/<org>/<catalog>.git?ref=v1.0.0`).
Anvil fetches a Git source as its own GitHub identity, so a private catalog
repository works when the GitHub App can read it.

### Pin and protect the catalog

The catalog is code the server runs with every credential it holds:
Terraform gets the GitHub App's token and the cloud credentials. Whoever can
change what the source names chooses that code, so:

- **Pin a commit for a deployed server**
  (`?ref=<the full 40-character commit>`). A commit can't move; a tag can.
  Read the change between the old and new commit before you pin a new one.
- **Protect the tags** of the catalog repository and of the template
  repositories its definitions read from, with a tag ruleset (Settings →
  Rules → Rulesets → New ruleset → New tag ruleset) that targets every tag
  and turns on *Restrict updates* and *Restrict deletions*. Protect the
  default branch too, so what a new tag names has been reviewed. Without
  rulesets, anyone who can push to the repository can move a tag, and an
  organization's base permission is often write.

The server records the commit each tag names the first time it fetches it,
in `<data_dir>/catalogs/refs.json`. If a tag later names a different commit,
the server refuses to start, naming the tag, both commits and the record.
Check what changed between the two commits, then either pin the commit you
want to run, or remove the tag's entry from `refs.json` to accept the new
commit, which is then recorded in its place. A branch, which only
`catalog.allow_branch` permits, is expected to move and isn't checked.

A catalog can name the versions it works with in its `catalog.hcl`, as
Terraform version constraints:

```hcl
catalog {
  contract          = 3
  requires_anvil    = ">= 0.2.0" # Anvil releases (development builds aren't checked)
  terraform_version = "~> 1.9"   # the server's Terraform
}
```

The server refuses to start, naming the constraint and the actual version, if
either rules out what it runs; a malformed constraint fails the catalog too.
`terraform_version` is also written into each service's root module as its
`required_version`, beside Anvil's own `>= 1.7`. Both are optional.

## Settings, bindings and options

Three kinds of value reach a catalog's definitions, one per audience:

| Value | Answers | Set by | Where |
| --- | --- | --- | --- |
| **Setting** | How is this deployed, for every service? | You, the operator | The `settings "<definition>"` block in the configuration file |
| **Binding** | Where do deployments land? | You, the operator | `anvil binding create`, stored in Anvil |
| **Option** | What does this one service choose? | The requester | `-option name=value` on `anvil service create` or `deploy` |

### Settings

A `settings "<definition>"` block holds your values for one catalog
definition: `service` or `cloud_<provider>`. The definition's own `settings`
block in the catalog lists what it accepts and its defaults. The server refuses
to start if a value doesn't fit, or names a definition or attribute the catalog
doesn't declare (so a renamed setting isn't silently dropped; the error names
the file and line).

```hcl
settings "service" {
  registry = "ghcr.io/laratechs"
}

settings "cloud_gcp" {
  public = false
}
```

Values are literals (strings, numbers, bools, lists and objects); there are no
variables or functions. `ANVIL_SETTINGS` can instead name a JSON file of the
same settings keyed by definition (`{"cloud_gcp": {"public": false}}`). For a
definition in both, the JSON file's entry replaces the block as a whole, with a
warning.

Settings apply to every service, but a running service picks up a change at its
next apply, or when you run `anvil service migrate -all`. Anvil records a
digest of the settings each service's definitions read, so after you change a
setting and restart, `anvil service list` marks the services that still have
the old value as outdated in `settings`. A setting of a deployment a service
doesn't use doesn't mark it.

### Bindings

A deployment lands where a **cloud binding** says, when its definition
declares a `binding { }` block, as both of the Laratechs catalog's deployments
do. A deployment is offered only when its definition's `enabled_when` (if any)
holds and a valid binding for it exists:

```
anvil binding create -deployment=gcp -set project_id=example-services \
  -set workload_identity_provider=projects/123456789012/locations/global/workloadIdentityPools/github/providers/laratechs gcp-shared
```

`anvil catalog show` lists the deployments that are offered.
`anvil catalog show -details` adds what each binding takes and why a
deployment isn't offered. [Setting up Cloud Run](gcp-setup.md) walks
through the GCP values.

### Options

Options are what one service's requester chooses for the service or for its
deployment, such as whether its Cloud Run service is public. The definition's
`options` block declares them. They are stored on the service and listed by
`anvil catalog show`. An option not chosen takes its declared default, or
`null`, which a definition can map to a setting. `catalog show` says
`default set by the platform team` for such an option.

## Configuration reference

| File attribute | Variable | Flag | Default | Purpose |
| --- | --- | --- | --- | --- |
| | `ANVIL_CONFIG` | `-config` | | The HCL configuration file |
| `listen` | `ANVIL_LISTEN` | `-listen` | `:8080` | Listen address |
| `metrics.listen` | `ANVIL_METRICS_LISTEN` | | | Address to serve Prometheus metrics on, at `/metrics`, over plain http and without sign-in ([Metrics](#metrics)). Unset serves none |
| `tracing.endpoint` | `ANVIL_TRACING_ENDPOINT` | | | OTLP/HTTP endpoint to send traces to, such as `http://tempo:4318` ([Traces](#traces)). Unset traces nothing |
| `tls.cert_file` | `ANVIL_TLS_CERT_FILE` | | | Path to the server's TLS certificate (PEM, followed by any intermediates). With `tls.key_file`, the server serves https instead of http ([Serve over https](#serve-over-https)) |
| `tls.key_file` | `ANVIL_TLS_KEY_FILE` | | | Path to the certificate's private key (PEM). Needs `tls.cert_file` |
| `data_dir` | `ANVIL_DATA_DIR` | `-data-dir` | `.anvil` | The embedded record store (`state.db` and `raft/`: services, add-on instances, bindings, operations, tombstones and idempotency keys), rendered Terraform and fetched catalog revisions. **Must be persistent.** The only path the server writes (with the system temp directory): Terraform and git run with `HOME`, the XDG directories, `TF_CLI_CONFIG_FILE` and `GIT_CONFIG_GLOBAL` under its `home/`, so the server's account needs no home directory, and an operator's `~/.terraformrc` or `~/.gitconfig` doesn't apply. Put CLI configuration Terraform should read, such as a provider mirror, in `home/.terraformrc`. A data directory from before the record store (v0.3.0 and earlier) is not read, and nothing migrates it ([Older releases](releases.md#records-moved-into-an-embedded-store)). |
| `workers` | `ANVIL_WORKERS` | | `4` | How many Terraform applies run at once |
| `retry_backoff` | `ANVIL_RETRY_BACKOFF` | | `1m,4m,16m` | The waits before each retry of an apply that failed for a [transient reason](how-it-works.md#retrying-transient-failures), as comma-separated durations such as `1s,2s,3s`: their number is the number of retries. `0` or `none` turns retries off |
| `operations.retention` | `ANVIL_OPERATION_RETENTION` | | `2160h` | How long a finished operation is kept, as a duration such as `720h` (90 days is `2160h`). Older finished operations are removed by a sweep at startup and then hourly, except the one a stored service shows as its last operation; unfinished operations are never removed. Closed [approval requests](how-it-works.md#deleting-data-takes-an-admin) are removed after the same period. `0` keeps operations and requests forever. Negative values and values that are not durations stop the server at startup. Expired idempotency keys are removed in the same sweep. A removed operation is a `404` from `GET /v1/operations/{id}` |
| `kept_data.retention` | `ANVIL_KEPT_DATA_RETENTION` | | `720h` | How long the data of a removed add-on is [kept](how-it-works.md#kept-data) before Anvil deletes it, as a duration such as `720h` (30 days). It must be longer than 0. A new value applies to add-ons removed from then on, and data already kept keeps its date |
| `github.organization` | `ANVIL_GITHUB_ORG` | | `Laratechs` | Organization |
| `github.reserved_repositories` | `ANVIL_GITHUB_RESERVED_REPOSITORIES` (comma-separated) | | `["anvil*"]` | Repositories in the organization that can never become services. Each entry is a repository name or a pattern with `*` and `?`, as in a shell, and case is ignored. Creating or importing a service whose name matches an entry is refused for every role, and the error names the entry. A list you set replaces the default, which covers Anvil, its catalog, docs site and templates, so keep `anvil*` in yours. An empty list (`[]`, or `none` in the variable) reserves nothing, and the server warns at startup. An existing service keeps working if an entry added later matches its name |
| `github.app.id` | `ANVIL_GITHUB_APP_ID` | | | ID or client ID of the [GitHub App](github-app.md) that is Anvil's GitHub identity. Preferred for any deployed server |
| `github.app.private_key_file` | `ANVIL_GITHUB_APP_PRIVATE_KEY_FILE` | | | Path to the App's private key (`.pem`) |
| `github.app.installation_id` | `ANVIL_GITHUB_APP_INSTALLATION_ID` | | the App's installation on the organization | Pins the installation |
| `github.app.client_id` | `ANVIL_GITHUB_APP_CLIENT_ID` | | `github.app.id`, when that is a client ID | The App's client ID (`Iv...`), served in `GET /v1/auth/config` so that `anvil service import` can sign the requester in to GitHub ([Proof from GitHub](api.md#proof-from-github)). Without a client ID nobody can import a repository, and the server warns at startup. Not a secret. Set it when `github.app.id` is the numeric App ID |
| *(environment only)* | `ANVIL_GITHUB_TOKEN` | | `$GITHUB_TOKEN`, else `gh auth token` | Without an App, a token Anvil acts as instead (development). Not allowed together with an App |
| `auth.issuer` | `ANVIL_OIDC_ISSUER` | | *(required)* | Issuer URI of the Okta authorization server engineers sign in to ([Setting up sign-in with Okta](okta.md)). Not its metadata URL. Needs `auth.client_id` |
| `auth.client_id` | `ANVIL_OIDC_CLIENT_ID` | | *(required)* | Client ID of the CLI's native application at the issuer. Not a secret. The server accepts only access tokens issued to this client |
| `auth.audience` | `ANVIL_OIDC_AUDIENCE` | | `api://anvil` | Audience of the access tokens the issuer mints for Anvil |
| `auth.developer_group` | `ANVIL_AUTH_DEVELOPER_GROUP` | | `anvil-developers` | The issuer's group whose members may create and change services ([roles](api.md#roles)) |
| `auth.admin_group` | `ANVIL_AUTH_ADMIN_GROUP` | | `anvil-admins` | The issuer's group whose members may also manage bindings, migrate services, cancel retrying operations, save and restore cluster snapshots, delete data for good, answer approval requests, and permanently delete services |
| `catalog.source` | `ANVIL_CATALOG` | | *(required)* | The catalog: a local directory, or `git::<url>?ref=<tag or commit>`, such as `git::https://github.com/Laratechs/anvil-catalog.git?ref=v0.7.0` |
| `catalog.allow_branch` | `ANVIL_CATALOG_ALLOW_BRANCH` | | `false` | Let the catalog source name a branch (development only) |
| `terraform.binary` | `ANVIL_TERRAFORM_BIN` | | `terraform` | Terraform executable |
| `terraform.state.bucket` | `ANVIL_TF_STATE_BUCKET` | | | GCS bucket for state. Unset keeps state on local disk (development only). |
| `terraform.state.prefix` | `ANVIL_TF_STATE_PREFIX` | | `anvil/services` | State prefix; each service gets `<prefix>/<name>` |
| `settings "<definition>"` | `ANVIL_SETTINGS` (a JSON file) | | the catalog's defaults | Settings for the catalog's definitions |

Variables from earlier releases that the server no longer reads are listed in
[Releases and upgrades](releases.md#removed-configuration).

## Changing where deployments land

A deployment keeps the binding revision it was created with, so
`anvil binding update` changes nothing that is running: only deployments
created afterwards use the new revision. To bring a running service to it,
migrate the service:

```
anvil binding update -set region=europe-west1 gcp-shared
anvil service list                 # BINDING shows "gcp-shared r1 (behind r2)"
anvil service migrate orders       # shows what changes, and asks you to confirm
```

`anvil service migrate` records the binding's latest revision on the service
and applies it. Terraform changes what it can in place and replaces the rest,
and the data in a replaced stateful resource is lost, so try a change on one
service before the others. Before you confirm, the command names the values
that differ and shows Terraform's plan for the move, warning when it replaces
or destroys a stateful resource. `anvil service plan -migrate NAME`
shows the same plan without migrating.

The server applies only the plan you saw, and refuses one that loses data
unless you pass `-allow-replace`, also when a script calls the API
([Migrating](api.md#migrating)).

Known limitations:

- **Every service, one operation each.** `anvil service migrate -all`
  migrates every outdated service that isn't archived or deleted, as one
  operation per service. It shows each one's changes and plan first, and
  refuses the whole run if any plan would replace or destroy a stateful
  resource, unless you add `-allow-replace`.
- **No way back by itself.** A failed migration leaves the service recording
  the new revision, in phase `failed`. Fix the cause and run the command
  again, or store the earlier values as a new revision and migrate to that.
- **Migrating takes the admin role,** as managing bindings does
  ([roles](api.md#roles)).

## Backup and restore

`anvil cluster snapshot save FILE` writes everything the server stores
(services, bindings, add-ons, operations) to a file, as it is at that moment,
and `anvil cluster snapshot restore FILE` replaces the server's records with
the file's. Both take the admin role ([roles](api.md#roles)). The API behind
them is [Cluster snapshots](api.md#cluster-snapshots).

```
anvil cluster snapshot save anvil-2026-12-06.snapshot
anvil cluster snapshot restore anvil-2026-12-06.snapshot
```

- **Treat the file as a secret.** It holds every record, including binding
  values and add-on outputs, which a catalog can fill with secrets. `save`
  writes it with mode 0600 and refuses to overwrite a file; keep copies where
  only administrators can read them. Anvil never prints or logs a file's
  contents, not even when it refuses one.
- **A restore replaces everything.** Records made since the snapshot are lost,
  and the ones it holds come back with the versions they had. The command asks
  you to type the server's address, or takes `-yes`.
- **Pending approval requests are closed,** as `outdated`, so an old request
  can't delete something newer. Developers who still need one ask again.
- **Unfinished work.** A restore is refused while any operation is queued,
  running or retrying, because the records would drop it. Wait, or pass
  `-force`. After a restore the server resumes the work the snapshot records
  as unfinished. That includes a deletion that was already approved, which then
  runs again on what exists now.
- **A bad file changes nothing.** A file with the wrong header, a format
  version newer than the server reads, or contents that aren't a snapshot is
  refused.
- **Terraform state isn't part of it.** A restore doesn't touch state, so
  Anvil's records may be behind what exists. Repeating a service's last request
  brings its record back in line. Back up the state bucket on its own.
- **Kept data can be lost track of.** If you restore a snapshot from before an
  add-on was removed, the service shows the add-on as attached, but its
  [kept data](how-it-works.md#kept-data) is still in a separate Terraform state,
  `anvil/kept/<service>/<instance>` in the state bucket. Before anyone changes
  the service, move the resources back to its own state by hand: `terraform
  state pull` both states, `terraform state mv` each resource after the ones it
  depends on, then `terraform state push`.
- **Restoring to a server of your own.** Stop the server, start one with an
  empty `data_dir`, and restore onto it; it needs no other preparation. This
  describes a single server, which is all Anvil runs today.

Scheduled snapshots and uploading to a bucket aren't built: run `save` from
your own scheduler and copy the file where you keep backups.

## Credentials

**GitHub.** Anvil has one GitHub identity. It uses it for its own API calls, to
fetch the catalog and `git::` modules, and in Terraform's GitHub provider
(Anvil passes it as `GITHUB_TOKEN`, fresh for each Terraform command).

- Preferably the identity is a **GitHub App** (`github.app`) with
  Administration, Contents, Workflows and Variables
  permissions. Anvil mints short-lived installation tokens, its commits come
  from `<app>[bot]`, and no person ends up as the admin of every repository.
  [Setting up a GitHub App](github-app.md) walks through creating, installing
  and verifying it.
- For development, a token with the `repo`, `read:org`, `workflow` and
  `delete_repo` scopes (`delete_repo` only for deletes). A server with
  a state bucket warns that it is using one. Without `workflow` (or
  Workflows), GitHub rejects the commit of `.github/workflows/ci.yml` with a
  `404`.

**Other providers** read their usual environment:

- **GCP:** Application Default Credentials for an identity with Cloud Run
  Admin, Artifact Registry Administrator, Service Account Admin and Service
  Account User on the shared project ([Cloud Run setup](gcp-setup.md)).
- **AWS:** credentials in the Organizations management account (or a
  delegated administrator) allowed to create accounts.
- **Cloudflare:** `CLOUDFLARE_API_TOKEN`, a token that can edit DNS in one
  zone. Only needed when the gcpvm deployment's `dns_zone` and
  `dns_domain` settings are set ([VMs for game
  servers](gcp-setup.md#vms-for-game-servers)).

Terraform's home is under `data_dir`, not the account's, so name credential
files with `GOOGLE_APPLICATION_CREDENTIALS`, `AWS_SHARED_CREDENTIALS_FILE` and
`AWS_CONFIG_FILE`, or use the platform's metadata server. For a dev server,
when those are unset and the account's home has the usual files
(`~/.config/gcloud/application_default_credentials.json` from
`gcloud auth application-default login`, `~/.aws/credentials`,
`~/.aws/config`), the server names them for Terraform and logs that it did.
It only reads them. AWS SSO sign-ins, whose token cache is found through the
home directory, aren't carried over: use a credentials file.

Requesters never get these credentials, and Anvil never gets theirs: a
requester sends an access token their identity provider minted for Anvil,
which the server verifies against the issuer's published keys
([Setting up sign-in with Okta](okta.md)). The server holds no secret for
this, and reads the issuer's metadata when it starts, so it refuses to start
if the issuer is wrong or unreachable.

What these credentials can do, who can make the server use them, and how to
protect them is in the [security model](security.md).
