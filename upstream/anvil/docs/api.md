# HTTP API

The API the CLI is built on, for scripts and portals. Every action the CLI
takes is one of these requests.

## Conventions

- **Authentication.** All `/v1` routes except `/v1/auth/config` take
  `Authorization: Bearer <access token>`: the token `anvil login` obtains
  from the organization's identity provider ([Sign-in](#sign-in)). Anvil
  accepts only tokens minted for it as the bearer token. An import must also
  carry the requester's GitHub token in a separate header, to prove what
  GitHub lets them do ([Proof from GitHub](#proof-from-github)). Every
  response carries an `Anvil-Version` header.
- **Desired state.** A write describes the state you want, so repeating it is
  safe. It answers `200` when nothing changes, or `202` with a queued
  operation when Terraform has work to do ([How Anvil works](how-it-works.md#idempotency)).
- **Operations.** A `202` body is `{"operation", "service"}` with
  `Location: /v1/operations/{id}`. Poll the operation, or long-poll it (see
  [Operations](#operations)).
- **Idempotency keys.** Writes accept an `Idempotency-Key` header, remembered
  for 24 hours per requester. A retry with the same key returns the original
  operation.
- **Errors.** `{"error", "fields"?, "approval"?}` with status:
  - `400`: invalid, with per-field messages in `fields`;
  - `401`: no access token, or one Anvil doesn't accept (expired, or not
    issued for Anvil), with a `WWW-Authenticate: Bearer` header. The reason
    is in the server's log, not the response;
  - `403`: the caller's [role](#roles) doesn't allow it, and the message
    names the group whose members may. An import also gets `403` without
    proof that the caller is an admin of the repository on GitHub
    ([Proof from GitHub](#proof-from-github)). When an admin can approve the
    request instead, `approval` holds the stored
    [approval request](#approval-requests);
  - `404`: no such service;
  - `409`: the service's lifecycle doesn't allow it, the name is an
    unmanaged repository, or `options` changes an immutable option
    (the message names it and its stored value).

  Terraform failures are reported on the operation and on the service's
  `Ready` condition, not as an HTTP error.

## Services

| Method and path | Body | Result |
| --- | --- | --- |
| `POST /v1/services` | `{"name","description"?,"deploy"?,"deployment"?,"options"?,"binding"?,"import"?}` | `200` service if unchanged, `202` operation queued |
| `POST /v1/import-plans` | the same body as the create, with no deployment | `200` `{"name","settings"?,"overwrites"?,"adds"?}`, `403` without a GitHub token that proves the requester is an admin of the repository, `409` if the name is already a service, `502` if Terraform couldn't plan |
| `GET /v1/services` | | `200` `{"services": [...]}` |
| `GET /v1/services/{name}` | | `200` service, with an `ETag` |
| `POST /v1/services/{name}/archive?confirm={name}` | | `200` if already archived, `202` operation queued, `400` without `confirm`, `403` with an [approval request](#approval-requests), `409` for a service with a cloud of its own, an add-on, or a deployment Anvil can't delete |
| `POST /v1/services/{name}/restore` | | `200` if not archived, `202` operation queued |
| `DELETE /v1/services/{name}?confirm={name}&permanent=true` | | `202` operation queued, `400` without `confirm` or `permanent=true`, `409` for a deployment Anvil can't delete. Never an approval request |
| `POST /v1/services/{name}/deployment` | `{"deployment"?,"options"?,"binding"?}` | `200` if unchanged, `202` operation queued, `409` for a second deployment |
| `DELETE /v1/services/{name}/deployment?confirm={name}` | | `200` if the service has no deployment, `202` operation queued, `400` without `confirm`, `403` with an [approval request](#approval-requests), `409` for an archived service or a deployment Anvil can't delete |
| `POST /v1/services/{name}/stop` | | `200` if already stopped, `202` operation queued, `409` for a service with no deployment, a deployment that can't stop, or an archived service |
| `POST /v1/services/{name}/start` | | `200` if already running, `202` operation queued, `409` as for `stop` |
| `POST /v1/services/{name}/migrate?confirm={name}&plan={operation}[&allow_replace=true]` | | `200` if unchanged, `202` operation queued, `400` without `confirm` or `plan`, `409` if the binding's latest revision isn't valid, or the plan doesn't match or loses data (see [Migrating](#migrating)) |
| `POST /v1/services/{name}/plan[?binding=latest]` | | `202` `{"operation","service"}` for a `plan` operation (see [Plans](#plans)), `400` for another `binding`, `409` for an archived or never-applied service, or a latest binding revision that isn't valid |

A service body has `id`, `spec`, `status` (with the derived `phase`) and
`generation`. The `id` (`svc_` and a time-sortable string) is given when the
service is created and stays the same through every change, including archive
and restore; a service created again under the same name after it was
deleted gets a new one. Services created before IDs have an empty `id`.
Status lives only under `status`: the repository and image in `status.repository_url` and
`status.image`, and each deployment, with its catalog definition's `title`, in
`status.clouds`.

### Importing a repository

`"import": true` on `POST /v1/services` makes the service from the
repository that already has its name, instead of creating one from a
template, and adopts it into the service's Terraform state. It takes no
deployment (`400`), is a `409` when the name is already a service made from a
template or when the server's catalog declares nothing to import, and needs `?confirm={name}`, as a delete
does. A create without it for a name an unmanaged repository has is a `409`
that names the import command.

`POST /v1/import-plans` says what that import would change, without
changing or recording anything. An empty list is left out:

- `settings`: the repository's attributes that would change, each with
  `resource`, `setting`, `from` and `to`. The last two are JSON.
- `adds`: the files Anvil would add, because the repository lacks them.
- `overwrites`: the existing files Anvil would replace. The Laratechs catalog
  adds only missing files, so it normally has none.

The plan doesn't list the files that Anvil leaves as they are. Show the plan to
the requester before you send the confirmed import. A service made by import
has `spec.imported`.

#### Proof from GitHub

To import a repository, the requester needs Anvil's developer role and must
be an admin of the repository on GitHub. Organization owners are admins of
every repository.

An import plan and an import both carry the proof: the requester's GitHub
token, in an `Anvil-GitHub-Token` header. `anvil service import` gets the
token and sends it for you. A client of your own does this:

1. Read `github.client_id` from [`GET /v1/auth/config`](#sign-in). It is the
   public client ID of Anvil's GitHub App.
2. Run GitHub's [device flow](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app#using-the-device-flow-to-generate-a-user-access-token)
   with that ID. The requester approves in a browser, and GitHub returns a
   token that starts with `ghu_`.
3. Send that token with the plan, and again with the import:

```
curl -X POST "$ANVIL_URL/v1/import-plans" \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Anvil-GitHub-Token: $GITHUB_USER_TOKEN" \
  -d '{"name":"orders"}'
```

Anvil uses the token to ask GitHub who the requester is and what they may do
on the repository. The import's operation records their GitHub login as
`github_login`, beside `requested_by`. Anvil sends the token only to GitHub,
and doesn't log or store it.

These requests are refused:

| Request | Answer |
| --- | --- |
| No `Anvil-GitHub-Token` header | `403`. The message says to use `anvil service import` |
| No header, and the server has no App client ID | `403`. The message names the setting its operator has to add, [`github.app.client_id`](server.md#configuration-reference) |
| A new service with a name the server reserves ([`github.reserved_repositories`](server.md#configuration-reference)) | `400`. The message names the entry it matches. Anvil checks this before it uses the token |
| The requester isn't an admin of the repository | `403`. The message gives their GitHub login and says what to do next |
| Another kind of token, such as a personal access token or the GitHub CLI's | `403` |
| A token GitHub doesn't accept, such as an expired one | `403` |
| The header on a create that isn't an import | `400` |

A refusal never reveals whether a private repository exists. Someone who
isn't an admin gets the same message whether they can read the repository,
can't see it, or named one that doesn't exist.

### Deployments

A **deployment** is where a service runs, named by the catalog. Its `type` is
`"platform-managed"` (on the platform, the shared infrastructure the platform
team runs) or `"self-managed"` (a cloud of the service's own). A request
names the deployment it wants in `deployment`. Without it, the server picks
the deployment the service's options imply, or else the catalog's default, or
else the only one it offers. If none of these applies, the answer is a `400`
that lists the deployments to choose from
([Requesting a deployment](catalog-contract.md#requesting-a-deployment)). If
the server picks a deployment it doesn't offer, the `400` names it and says
why it was picked.

- On `POST /v1/services`, `"deploy": true` or `deployment` also gives the
  new service a deployment.
- On the deployment route, an empty body asks for the deployment the service
  has or, without one, the one the server picks.
- Deployment options that the service's options imply are stored with the
  deployment, unless the request sets them. `null` returns one to the implied
  value.
- A service has one deployment, and keeps it until it is undeployed: a
  request for another deployment is a `409`.
- `DELETE` on the deployment route removes the deployment and keeps the
  service and its repository. Like a delete, it needs `confirm` repeating the
  service name. It deletes what deleting the service would delete of the
  deployment, which for a self-managed one is the whole cloud with everything
  in it. Its add-ons
  are detached, which keeps their data for a time ([Kept data](#kept-data)).
  Afterwards the service can be deployed again, of either type. The request is
  idempotent, and repeating it after a failure retries. Until it succeeds, a
  request for a deployment is a `409`.
- Archiving a service whose deployment is self-managed and can be deleted is a
  `409`: only deleting the service deletes its cloud.
- `POST /v1/services` on an archived service is a `409` that points to the
  restore route, and changes nothing. A restore takes no body: the service
  comes back with the options and deployment it was archived with.
- `DELETE /v1/services/{name}` deletes for good, so it needs `permanent=true`
  as well as `confirm`. CLIs up to v0.4.1 archived with `DELETE` and `confirm`
  alone, and deleted with `force=true`. The server refuses both with a `400`
  that says to update the CLI, so an old CLI never deletes a service it meant
  to archive.

Service bodies still list a deployment under `spec.clouds` and
`status.clouds`, from when a deployment was called a cloud. Each entry of
`status.clouds` has its `type`, and `url` or `address` where the service is
reached: `address` is for one that isn't a URL, such as `34.1.2.3:25565`.

### Stopping a deployment

`POST /v1/services/{name}/stop` stops a service's deployment. Its compute
is turned off, and everything else, such as its disk and address, is kept.
`POST /v1/services/{name}/start` starts it again. Neither takes a body or
`confirm`, because nothing is deleted.

- Each is an operation of kind `stop` or `start`, like any apply. It runs
  in the background, is recorded with the requester, is retried after a
  temporary failure, and can be cancelled.
- `spec.stopped` is what was asked. A deployment's entry in `status.clouds`
  has `stopped: true` only once the apply that stopped it succeeded.
- Only a deployment whose catalog definition can stop (`can_stop` in
  `GET /v1/catalog`) can be stopped. A request for an archived service,
  a service with no deployment, or a deployment that can't stop is a `409`
  that says why. A deployment left stopped after its definition stopped supporting it
  can still be started.
- Stopping a stopped deployment, or starting a running one, is a `200`
  with the service. Deploying with new options, planning and migrating
  keep a stopped deployment stopped, and undeploying clears `spec.stopped`.

### Add-ons

An **add-on** is extra infrastructure on a platform-managed deployment, such as
a database. Services that attach it on one binding share an instance, and each
gets a tenant.

| Method and path | Body | Result |
| --- | --- | --- |
| `POST /v1/services/{name}/addons/{addon}` | `{"options"?}` | `200` if unchanged, `202` operation queued, `409` for a service without a platform-managed deployment the add-on attaches to, or when [kept data](#kept-data) prevents it |
| `DELETE /v1/services/{name}/addons/{addon}?confirm={name}` | | `200` if unchanged (including an add-on the service doesn't have), `202` operation queued |
| `DELETE /v1/services/{name}/kept-data/{instance}?confirm={name}` | | Deletes [kept data](#kept-data) now: `202` operation queued, or the one already deleting it, `403` with an [approval request](#approval-requests) before its date, `404` if there is none, `409` while a detach or attach is unfinished or the service is being deleted |
| `GET /v1/addons` | | `200` `{"addons": [...], "kept_data_retention": "720h0m0s"}`: each add-on's `name`, `title`, `deployments` and `instances` |

- `spec.options` holds the options chosen for the service itself, and
  `spec.cloud_options` those chosen for its deployment, by the
  deployment's name. `options` in `POST /v1/services` carries both: the
  server gives each to the definition that declares it, and a deployment's
  option in a request without a deployment is a field error.
  `POST /v1/services/{name}/deployment` takes only the deployment's.
  A value outside an option's `choices` in the catalog is a field error
  on `options` that lists them.
- An option the catalog marks `immutable` is stored with its effective
  value, default included, when the service, its deployment or its
  add-on is created, and shows in `spec` like any other. Asking for
  another value, or `null`, is a `409`, on all three endpoints.
- `spec.addons` holds the attached add-ons by name, with their options.
  `status.addons` holds the tenants the service may have (`name`, `instance`),
  and a tenant's stateful resources are listed under `stateful` with `addon`.
- The first attach waits for the instance to be created. Meanwhile the
  operation's step is `waiting` and the service's `Reconciling` condition has
  reason `WaitingForAddon`.
- A detach destroys the tenant and keeps its data for a time, so it needs
  `confirm` ([Kept data](#kept-data)). Archiving a service with an add-on is a
  `409`.
- In `GET /v1/addons`, each instance has `name` (`<addon>-<binding>`),
  `resource_name`, `deployment`, `binding`, `phase` (`provisioning`, `ready`,
  `failed`, `deleting`) and `message`. `tenants` names the services that use it
  now, and `kept_data_services` those whose kept data it still holds. Its
  outputs are not shown.

### Kept data

After an add-on is detached, `status.kept_data` on the service lists the data
Anvil keeps, one entry for each add-on instance:

| Field | Meaning |
| --- | --- |
| `addon`, `instance` | The add-on, and the shared instance the data is on |
| `deployment`, `binding` | The deployment the add-on was attached to, and its binding revision |
| `options` | The options the add-on had |
| `resources` | The Terraform addresses of what is kept |
| `detached_at` | When the add-on was detached |
| `delete_at` | When Anvil deletes the data. Absent while a detach or a new attach is unfinished, and then the data isn't deleted |
| `purge_operation` | The operation that is deleting the data, while there is one |
| `purge_error`, `purge_failed_at` | Why and when the last attempt to delete it failed. Anvil tries again a day later |

Attaching the add-on again on the same binding uses the kept data. It starts
from the options the add-on had, and options in the request replace them. An
immutable option can't change, so asking for another value is a `409`.

An attach is also a `409` in two cases, and the error names the command to run:

- Anvil is already deleting the data. Wait for the operation, then attach the
  add-on again, which starts empty.
- An earlier detach on another binding hasn't finished. Finish it first.

`kept_data_retention` in `GET /v1/addons` is how long the data of an add-on
detached now would be kept, as a duration such as `720h0m0s`.

## Approval requests

Some requests delete data for good and take the admin role:

- `DELETE /v1/services/{name}/deployment` and `DELETE /v1/services/{name}`,
  when the deployment's definition declares `stateful` resources
- `DELETE /v1/services/{name}/kept-data/{instance}`, before the data's date

A developer who sends one gets a `403`. Anvil stores an approval request, and
returns it under `approval` in the body:

```json
{
  "error": "undeploying orders deletes data for good, which takes the admin role ...",
  "approval": {
    "id": "apr_0193a8f2c1d04e7f9a1b2c3d4e5f6a7b",
    "action": "undeploy",
    "service": "orders",
    "service_id": "svc_0193a1b2c3d44e5f8a9b0c1d2e3f4a5b",
    "generation": 4,
    "resources": [
      "module.cloud_gcpvm_vm.google_compute_disk.data",
      "module.cloud_gcpvm_vm.google_artifact_registry_repository.this"
    ],
    "state": "pending",
    "requested_by": "bob@example.com",
    "created_at": "2026-12-22T15:04:05Z",
    "expires_at": "2027-01-21T15:04:05Z"
  }
}
```

Sending the same request again returns the same approval request while it is
pending. Permanently deleting a service has no approval request.

| Method and path | Body | Result |
| --- | --- | --- |
| `GET /v1/approvals[?state=S]` | | `200` `{"approvals": [...]}`, newest first. An admin gets everyone's requests, and only the `pending` ones unless `state` is given. Everyone else gets their own, in every state unless `state` is given |
| `GET /v1/approvals/{id}` | | `200` the request, for anyone signed in |
| `POST /v1/approvals/{id}/approve?confirm={service}` | | `202` operation queued. Approving it again returns the same operation, with `200` once it has finished. `400` without `confirm`, `409` if the request was closed another way |
| `POST /v1/approvals/{id}/deny` | `{"reason"}` | `200` the request, `400` without a reason, `409` if it was already closed another way |
| `POST /v1/approvals/{id}/withdraw` | | `200` the request, `403` unless the caller made it, `409` if it was already closed another way |

The routes that take an `{id}` answer `404` for a request that doesn't exist.

An approval request has these fields:

| Field | Meaning |
| --- | --- |
| `id` | `apr_` and a string that sorts by creation time |
| `action` | The kind of operation that approving queues: `undeploy`, `archive` or `purge-kept-data` |
| `service`, `service_id`, `generation` | The service's name and ID. For an `undeploy` or `archive`, also its generation when the request was made |
| `addon`, `instance`, `detached_at` | The kept data that `purge-kept-data` deletes |
| `resources` | The Terraform addresses whose data is deleted |
| `state` | `pending`, then `approved`, `denied`, `withdrawn`, `expired` or `outdated` ([what each means](how-it-works.md#deleting-data-takes-an-admin)) |
| `requested_by`, `created_at`, `expires_at` | Who asked, when, and when the request expires: after 30 days, or on the kept data's date if that is sooner |
| `decided_by`, `decided_at`, `reason` | Who closed the request, when, and why. `decided_by` is absent when Anvil closed it |
| `operation` | The ID of the operation that was queued. That operation names the admin in `approved_by` and this request in `approval` |

## Operations

`GET /v1/operations/{id}[?wait=60s&revision=N]` returns the operation. A
finished operation is removed after the server's retention period (90 days by
default, `operations.retention`; see [Server](server.md)), except a stored
service's last operation, and then this is a plain `404`. A deleted
service's tombstone can name an operation that is gone; treat a `404` for an
operation you did not just create as "aged out".

When the server traces ([Traces](server.md#traces)), an operation has the
`traceparent` of the request that created it, as W3C Trace Context writes it;
its second field is the trace ID.

With `wait`, it long-polls (up to 5 minutes) until the operation's `revision`
differs from `N` (default: the current one), for example when it starts
running, makes progress or finishes. A running operation has:

- a `step`: `rendering`, `initializing`, `applying`, `deleting`, `finishing`,
  or `waiting` for an add-on's instance;
- while applying, `progress` (`done`, `total`, `current`), updated at most
  every 2 seconds.

An apply that failed for a transient reason (a rate limit, a 5xx from GitHub
or GCP, a network timeout) is `retrying`, which isn't a finished state: it has
`attempt` (the attempts made), `next_attempt_at` and `error` (the last
failure). The operation then ends `succeeded`, or `failed` once the retries run
out, with `attempt` set. The service's `Ready` condition has the reason
`Retrying` meanwhile. See [Retrying transient failures](how-it-works.md#retrying-transient-failures).

`POST /v1/operations/{id}/cancel` stops a `retrying` operation and returns it,
`failed`, with the last error and who cancelled it. It takes the admin
[role](#roles). It answers `409` for an operation that is queued, running or
finished, and `404` for one that doesn't exist.

A succeeded apply has `changes` (`add`, `change`, `destroy`, `import`),
Terraform's count of what it changed.

`GET /v1/services/{name}/operations` lists a service's operations and
`GET /v1/operations` lists every service's, newest first. Any signed-in user
may read them.

- Query: `state` (`queued`, `running`, `retrying`, `succeeded`, `failed`), `kind` (see
  below), `before` (an operation ID: only older ones) and `limit` (1 to 200,
  default 50; anything else is a `400`).
- Body: `{"operations": [...], "next": "op_..."}`. `next` is present when more
  remain: pass it as `before` for the next page.
- The service's list is a `404` for a service that doesn't exist, including
  one that was deleted. The all-services list leaves out the operations
  of deleted services and of add-on instances.
- A finished operation is kept for 90 days by default (`operations.retention`
  in [the server's configuration](server.md#configuration-reference)), and a
  stored service's last operation is kept however old.

An operation's `kind` says what the request did: `create` (a new service),
`import` (a new service from an existing repository), `update` (a create on an
existing service), `restore`, `deploy`, `undeploy`,
`stop`, `start`, `migrate`, `archive`, `delete`,
`attach-addon`, `detach-addon`, `plan` (see [Plans](#plans)) and
`purge-kept-data` (deleting [kept data](#kept-data): on its date, with `anvil`
as `requested_by`, or earlier because someone asked). It is absent from
operations recorded before kinds existed.

### Plans

`POST /v1/services/{name}/plan` queues a `plan` operation: what applying the
service would change now, with the server's catalog and settings and the
binding revisions the service records, or with each deployment's binding at
its latest revision for `?binding=latest`, which previews a migrate. It
changes nothing, so it takes no `confirm`, and it honors an `Idempotency-Key`.
It answers `202` with the operation, which carries the plan when it finishes.
Read it with `GET /v1/operations/{id}?wait=DURATION`.

When the operation succeeds it has `plan`:

```json
{
  "catalog": "v0.4.0",
  "settings": "b28fa3c1...",
  "bindings": {"gcp": 2},
  "add": 2, "change": 1, "replace": 1, "destroy": 0, "forget": 0,
  "changes": [
    {"address": "module.cloud_gcp.google_cloud_run_v2_service.this", "actions": ["update"]},
    {"address": "module.cloud_gcp.google_artifact_registry_repository.images", "actions": ["delete", "create"], "stateful": true}
  ],
  "stateful_affected": [
    {"address": "module.cloud_gcp.google_artifact_registry_repository.images", "actions": ["delete", "create"], "stateful": true}
  ]
}
```

`catalog` is the catalog revision the plan used, `settings` a digest of the
settings it used, and `bindings` the binding revision planned for each
deployment, by deployment name. `add`, `change`, `replace`, `destroy` and
`forget` count the
resources by what would happen to them. A forgotten resource is one Anvil
stops managing and leaves as it is, with any data in it.

`changes` lists every resource behind those counts, with Terraform's
`actions` for it:

| `actions` | Counted in |
| --- | --- |
| `["create"]` | `add` |
| `["update"]` | `change` |
| `["delete", "create"]` or `["create", "delete"]` | `replace` |
| `["delete"]` | `destroy` |
| `["forget"]` | `forget` |
| `["forget", "create"]` or `["create", "forget"]` | `add` and `forget`: a new resource is created and the old one is left in place |

`stateful_affected` is the changes that delete a resource the
catalog declares stateful, to replace it or for good: the data in those is
lost. A forgotten resource is never in it.

A plan that fails fails its operation with `planning failed: ...` and
is never retried. It changes nothing on the service: not its generation,
conditions or `status.last_operation`.

## Cloud bindings

A **cloud binding** says where one deployment lands for every service.
Its `provider` field holds the deployment's name. The field keeps its
older name so that stored bindings didn't have to change.

| Method and path | Body | Result |
| --- | --- | --- |
| `POST /v1/bindings` | `{"name","provider","values"?}` | `201` binding with a new revision (`Location: /v1/bindings/{name}?revision=N`), `200` if unchanged |
| `PATCH /v1/bindings/{name}` | `{"values"}` (`null` removes a value) | `201` new revision, `200` if unchanged |
| `GET /v1/bindings` | | `200` `{"bindings": [...]}`, each at its latest revision |
| `GET /v1/bindings/{name}[?revision=N]` | | `200` binding, latest revision by default |
| `DELETE /v1/bindings/{name}` | | `200` the deleted binding, `409` while a deployment uses any revision |

- A binding body has `kind` (`CloudBinding`), `name`, `revision`, `spec`
  (`provider`, `values`), `requested_by` and `created_at` of that revision, and
  `status` (`valid`, `errors`), checked against the server's catalog on every
  read.
- Revisions are immutable: a write that changes the values stores the next
  one, and an identical write stores nothing.
- Binding writes need no Terraform, so they answer at once, without an
  operation.
- Values are configuration, not secrets. Anyone signed in can read them;
  writing and deleting bindings takes the admin [role](#roles).

A deployment whose definition declares a `binding { }` block records the
binding revision it is created with. `binding` in a deployment request names
it; without one, its only valid binding is used, and none or several is a
`400` on `deployment`. The service's `spec.bindings` shows it as
`{"name", "revision"}`.

Applies, archives and service deletes render the deployment with that revision,
so updating a binding never re-applies existing deployments; deployments
created afterwards get the new revision. An existing deployment keeps its
binding: naming another one is a `409`.

A service body also says when the service was last applied with another
catalog revision than the server's, as `catalog_update`:
`{"applied": "<revision>", "current": "<revision>"}`. It is absent for a
service that is current, never applied, archived or deleted. The service's next
apply moves it to the current catalog.

It likewise says when the service was last applied with other settings than the
server's, as `settings_update`: `{"applied": "<digest>", "current": "<digest>"}`,
the first 12 characters of the digests of the settings its definitions read
(`status.settings_digest` holds the whole digest of the last apply). `applied`
is empty for a service applied before digests were recorded. It is absent under
the same conditions as `catalog_update`.

A service body lists the deployments that record an earlier revision than
their binding's latest under `binding_updates`, each as
`{"deployment", "binding", "revision", "latest"}`.

### Migrating

A migrate moves each of a service's deployments to its binding's latest
revision and applies the service, which also brings it to the current catalog
and settings. It is two requests:

1. `POST /v1/services/{name}/plan?binding=latest` plans the migration
   ([Plans](#plans)). Wait for the operation to succeed and read its plan.
2. `POST /v1/services/{name}/migrate?confirm={name}&plan={operation ID}`
   applies it. Add `allow_replace=true` if the plan replaces or destroys a
   stateful resource and you accept losing the data in it.

The server applies the migrate only if the plan still says what it will do.
It compares what the plan recorded with the service and the server now: the
service's record and generation, the catalog revision, the settings digest,
and the binding revision of each deployment. If any of them changed, or the
plan isn't a finished, successful `?binding=latest` plan of this service, the
migrate is a `409` and nothing changes. Plan again and migrate with the new
plan. The check runs on the record the migrate is stored against, so a change
that lands between the two requests is caught too.

A plan whose `stateful_affected` isn't empty is also a `409`, naming those
resources, unless the migrate says `allow_replace=true`. The migrate
operation's `request` records `plan` and `allow_replace`.

A migrate without `plan` is a `400`. That is what a CLI from before this check
sends, so update the CLI. A latest binding revision the catalog doesn't accept
is a `409`. With nothing to migrate, a migrate changes nothing, unless the
service's last apply failed, which it retries.

## Catalog

`GET /v1/catalog` lists each definition's components, a deployment's `type`
(`platform-managed` or `self-managed`), the options of the service and of
each deployment (`options`: each one's `name`, `type`, `default` and, when the catalog
limits it, `choices`, the values it accepts, `immutable: true` for
one fixed once set, and `description`, one line about it, when the catalog
gives one) and, for a deployment that
declares a `binding { }` block, its binding schema (`binding`: each
attribute's `name`, `type` and `default`). `can_stop` is `true` for a
deployment that can be stopped and started.

Values are checked against that schema: an undeclared attribute, a missing
required one or a value of the wrong type is a `400` naming the attribute, and
values are stored in the declared types. Such a deployment is `enabled` (can
be requested) only while its settings satisfy `enabled_when` and a valid
binding exists for it; its `reason` says which is missing. A
deployment without a binding block takes no binding.

## Sign-in

`GET /v1/auth/config` takes no token and answers `200` with
`{"issuer","client_id","audience","scopes","github"?}`: the issuer the server
trusts and the CLI's client there, which is what `anvil login` needs in order
to sign in ([Setting up sign-in with Okta](okta.md)). `github.client_id` is
the public client ID of Anvil's GitHub App, for the device flow that gets the
token an import proves itself with ([Proof from GitHub](#proof-from-github)).
Without an App client ID the server leaves `github` out, and nobody can
import a repository through it
([`github.app.client_id`](server.md#configuration-reference)).

`GET /v1/whoami` answers `200` with `{"subject","groups","role"}`: who the
server takes the caller to be, from the access token, and the role their
groups give them. The subject is what Anvil records as the requester of a
change.

The server checks each access token's signature against the issuer's
published keys, and that it was issued by that issuer, for Anvil's audience,
to the CLI's client, and hasn't expired. It keeps no sessions: a token works
until it expires.

## Roles

What a caller may do comes from the `groups` claim of their access token.
Roles are organization-wide, and each includes the ones above it:

| Role | Who | May |
| --- | --- | --- |
| viewer | anyone signed in | read services, operations, bindings, add-ons, the catalog and, by ID, approval requests |
| developer | members of the developer group (`anvil-developers`) | also create, deploy, stop, start, archive and restore services, add or remove their add-ons, and preview what an apply would change (plan), which runs Terraform with the server's credentials. A request that deletes data for good becomes an [approval request](#approval-requests) |
| admin | members of the admin group (`anvil-admins`) | also create, update and delete bindings, migrate services onto a binding's current values, cancel retrying operations, save and restore cluster snapshots, delete data for good, approve or deny [approval requests](#approval-requests), and permanently delete services |

In routes: every `GET`, and withdrawing your own approval request, takes a
viewer. `POST /v1/services`,
`POST /v1/import-plans`, `POST /v1/services/{name}/deployment`, `POST /v1/services/{name}/plan`,
`POST /v1/services/{name}/stop`, `POST /v1/services/{name}/start`, the
add-on and kept data routes, `POST /v1/services/{name}/archive` and `POST /v1/services/{name}/restore` take a developer. `DELETE /v1/services/{name}`,
`POST /v1/services/{name}/migrate`,
`POST /v1/operations/{id}/cancel`, approving and denying an approval request, both `/v1/cluster/snapshot` routes (the `GET` too: it returns secrets) and the binding writes take an admin. The role is checked before the request is looked at, so a
caller without it gets `403` whatever they sent. The group names are the
server's `auth.developer_group` and `auth.admin_group`. The exception is
`DELETE /v1/services/{name}`, which checks `confirm` and `permanent` before
the admin role, so that a developer with an old CLI learns to update it.

## Cluster snapshots

Both take the admin role. A snapshot file holds everything Anvil stores,
including binding values and add-on outputs: treat it as a secret.

`GET /v1/cluster/snapshot` takes a fresh snapshot and streams it as the
response body (`application/octet-stream`). The file starts with an 8-byte
header (the magic string `ANVSNAP` and a format version byte, currently 1)
followed by the state machine's snapshot stream.

`PUT /v1/cluster/snapshot[?force=true]` replaces every record with the
snapshot in the request body, up to 1 GiB, and returns `{"restored": true}`.
Records keep the versions the snapshot holds. After a restore the server
hands work the snapshot records as unfinished to its workers again.

- A body with the wrong header, a format version newer than the server reads,
  or contents that aren't a snapshot is `400`, nothing changes, and the message
  never repeats the body.
- While any operation is unfinished (queued, running or retrying) the restore
  is `409`, unless the request carries `force=true`.
- A restore doesn't touch Terraform state, so records may be behind what
  exists; repeating a service's last request brings its record back in line.

## Health

`GET /healthz` answers `200 ok`.

## Compatibility notes

- Deployments created before bindings were recorded are migrated when the
  server starts; see [Releases and upgrades](releases.md#deployments-created-before-bindings).
