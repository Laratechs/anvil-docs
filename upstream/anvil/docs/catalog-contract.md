# Anvil catalog contract

A **catalog** tells Anvil what a service and each deployment are made of. The
catalog contract is the only interface between the Anvil engine and a catalog:
what a catalog may declare, and what it may rely on Anvil to do with it. This
document is the reference for catalog authors.

This document describes contract 5. It adds to contract 4 a
[default deployment, the deployment an option's value implies](#requesting-a-deployment),
and option descriptions. Contract 4 added
[deployments that stop](#stopping-a-deployment-contract-4) and the
`address` status key to contract 3, which added
[add-ons](#add-ons-contract-3) to contract 2. Anvil reads all four: a
contract 2 catalog is a contract 3 catalog without add-ons, a contract 3
catalog is a contract 4 catalog without `anvil.stopped` or `address`, and a
contract 4 catalog is a contract 5 catalog without `default_deployment`,
`implies` or `descriptions`. The contract is provisional until Anvil 1.0: it may
still break during v0.x, and every break is listed under **Breaking catalog
changes** in the [changelog](../CHANGELOG.md).

This document describes what Anvil implements. Where it and the code disagree,
the code is right and this document is a bug.

## The smallest catalog

A catalog is a directory, or the root of a Git repository. This one has a
single service definition built from a single Terraform module (a stand-in
that creates nothing real), and reports a repository URL:

```
catalog.hcl
definitions/service.hcl
components/repo/main.tf
```

```hcl
# catalog.hcl
catalog {
  contract = 3
}
```

```hcl
# definitions/service.hcl
service {
  component "repo" {
    module = "../components/repo"
    inputs = { name = anvil.name, org = anvil.org }
  }
  status {
    repository_url = "https://github.com/${anvil.org}/${anvil.name}"
  }
}
```

```hcl
# components/repo/main.tf
variable "name" { type = string }
variable "org" { type = string }

resource "terraform_data" "repo" { input = "${var.org}/${var.name}" }
```

Everything else in this document adds to that: where a service runs
(`deployment` blocks), what operators and requesters can choose, the Terraform
providers a definition needs, and what to do when a service is archived or
deleted. To check a catalog as you write it, render it without a server with
`anvil catalog render`, and see [Testing a catalog](testing.md#testing-a-catalog).

## Where to look

| To… | Read |
| --- | --- |
| Pin versions, or see how Anvil finds a catalog | [Versioning and requirements](#versioning-and-requirements) |
| Lay out a catalog's files | [Catalog layout](#catalog-layout) |
| Declare a service or a deployment | [Definition schema](#definition-schema), [Names a definition may reference](#names-a-definition-may-reference) |
| Let operators and requesters choose values | [Settings, bindings and options](#settings-bindings-and-options) |
| Report what was built | [Status](#status) |
| Control what survives an archive or delete | [Exports, archive and delete](#exports-archive-and-delete) |
| Offer a database or other shared infrastructure | [Add-ons](#add-ons-contract-3) |
| Let a deployment stop and start, keeping its data | [Stopping a deployment](#stopping-a-deployment-contract-4) |
| Choose which deployment a request gets | [Requesting a deployment](#requesting-a-deployment) |
| Move a catalog to a newer contract | [Moving to contract 5](#moving-to-contract-5), [Moving to contract 4](#moving-to-contract-4), [Moving to contract 3](#moving-to-contract-3), [Moving from contract 1](#moving-from-contract-1) |
| Decide what a template's CI publishes, and where | [Guidance for catalog and template authors](authoring.md) |

**Deployments and clouds.** A catalog declares where a service runs with
`deployment` blocks. A deployment is either platform-managed, on the shared
infrastructure the platform team runs, or self-managed, in a cloud of the
service's own such as a GCP project. A service has at most one. Some names
predate deployments, from when every deployment was called a cloud: the
`cloud_<name>` key, service bodies' `spec.clouds` and `status.clouds`, and a
binding's `provider`, which is the deployment's name. Where this document says
"cloud" for the engine's behavior, read "deployment".

## Purpose and scope

The contract is the only thing a catalog may rely on from Anvil, and the
only thing Anvil may rely on from a catalog.

- **Anvil owns** the resources (services, their deployments, and cloud
  bindings), their lifecycle phases and state machine, the status
  vocabulary, the API and CLI, running Terraform, and generating each
  service's root module.
- **A catalog owns** what a service and each deployment are made of: the
  schemas for settings, bindings and options; the providers its modules
  need and how binding values configure them; the Terraform modules
  (components) and their wiring; exports; and the values it reports for
  each status key.

## Versioning and requirements

A catalog declares the contract version it targets, and the Anvil and
Terraform versions it needs, in `catalog.hcl`. Anvil checks all three when
it loads the catalog, and the server refuses to start if any check fails,
naming the constraint and the actual version.

```hcl
# catalog.hcl, at the catalog root
catalog {
  contract           = 5
  requires_anvil     = ">= 0.1, < 0.2" # optional
  terraform_version  = ">= 1.9"        # optional
  default_deployment = "gcp"           # optional, contract 5
}
```

- **`contract`** (required): Anvil supports a range of versions, today
  2 to 5. A version outside the range is a load error that names the
  supported range.
- **`default_deployment`**: the deployment a request gets when it names
  none and the service's options imply none (see
  [Requesting a deployment](#requesting-a-deployment)). A name the catalog
  doesn't define is a load error.
- **`requires_anvil`**: a version constraint checked against Anvil's
  release version. Anvil tags releases `vMAJOR.MINOR.PATCH` from v0.1.0;
  until 1.0, minor versions may break, as semver allows for v0.x. A
  development build (any version that isn't a bare tag) counts as newer
  than every release and isn't checked.
- **`terraform_version`**: a version constraint checked against the
  server's Terraform at load, and added to the generated root module's
  `required_version` beside Anvil's own floor, `>= 1.7`, which always
  applies.
- A constraint that doesn't parse is a load error.

**Source and pinning.** The operator chooses the catalog with
`catalog { source = ... }` in the server configuration (or
`ANVIL_CATALOG`):

- a local directory, for development; or
- `git::<url>?ref=<tag or commit>`. The ref is required. A ref that names
  a branch is refused unless `allow_branch = true`
  (`ANVIL_CATALOG_ALLOW_BRANCH`), for development. Anvil fetches it as its
  GitHub identity, so the repository may be private.

The source is required: Anvil builds no catalog in. The Laratechs catalog
is [Laratechs/anvil-catalog](https://github.com/Laratechs/anvil-catalog), a
public repository. Its `tests/run.sh` tests its content with
`anvil catalog render`, and Anvil's CI runs it against the tag servers
run.

**Recording.** Each service records, as `status.catalog_revision`, the
catalog revision of its last successful apply: the commit SHA, or
`local`. A service last applied by an Anvil that still built a catalog in
keeps `builtin-<hash>` until its next apply.

**Additive within a version** (Anvil may ship them without a contract
version bump): new optional attributes or blocks, new names definitions may
reference, new status keys, new manifest fields.

**Breaking, needs a new version** (after Anvil 1.0): removing or renaming
anything in this document, changing a status key's meaning or type, making something
optional required, or changing generated root-module addresses
(`module.<key>_<component>`), which would move Terraform state. Anvil will
support the old version alongside the new one, so a catalog and Anvil
never have to change in the same step.

## Catalog layout

A catalog is a directory, or the root of a Git repository, with this
shape:

```
catalog.hcl              required: the catalog block
definitions/*.hcl        required: exactly one service block, any number of deployment blocks
components/<name>/       optional: local Terraform modules
  main.tf                required for a local module
  anvil.json             optional: the component manifest
```

- Definition files are read in name order. Only `definitions/*.hcl` is
  read; subdirectories are ignored.
- The service is defined once, and each deployment name at most once,
  across all files.
- A component's `module` is either a path starting `./` or `../`
  (resolved from the definition file; the directory must contain
  `main.tf`), or any other Terraform module source, such as `git::` or a
  registry address, passed through as written.
- Anvil copies a fetched catalog into its cache with `.git` removed.
  Modules must not depend on Git metadata or on files outside the catalog
  directory.

## Definition schema

A definition file holds `service { ... }` and
`deployment "<name>" { ... }` blocks. The name must match
`^[a-z][a-z0-9]{0,19}$`, the pattern the API accepts, so every deployment
that loads can be requested.

```hcl
deployment "gcp" {
  type  = "platform-managed"
  title = "Cloud Run service"
  # binding, settings, options, providers, components, exports, status
}
```

| Element | Kinds | Required | Meaning |
| --- | --- | --- | --- |
| `type` | deployment | yes | `"platform-managed"`: the service runs on the platform, the shared infrastructure the platform team runs, such as a Cloud Run service in the shared project. `"self-managed"`: the service gets a cloud of its own, such as a GCP project, which Anvil bootstraps and the service's team deploys into. A literal string. |
| `title` | both | no | Human name, such as "Cloud Run service". Defaults to the definition's name (`service`, `deployment "gcp"`). Anvil names the deployment by it in the API and CLI. |
| `settings { }` | both | no | Operator values, as Terraform type constraints with `optional()` defaults. For the service, values every service shares; for a deployment, how it is deployed wherever it lands, such as the gcp `public` default. |
| `binding { }` | deployment | no | The values a binding for this deployment carries: where it lands, such as the platform's project and region, or the folder new projects are created in. Same syntax as settings. An attribute may not be called `name`, which is the binding's own name. |
| `options { }` | both | no | Requester choices for one service, or for one service's deployment, same syntax as settings. The service and a deployment can't declare an option of the same name. |
| `choices` | both | no | The values an option accepts: an object from option name to a list of literal values, such as `{ template = ["go", "python"] }` (see [Options](#options)). |
| `immutable` | both | no | The options fixed once a service has them: a list of literal option names, such as `["template"]` (see [Options](#options)). |
| `descriptions` | both | no | One line about each option, for requesters: an object from option name to a string, such as `{ template = "The app the repository starts from" }` (contract 5, see [Options](#options)). |
| `implies` | service | no | What each value of one option with `choices` implies: a deployment, and options of it (contract 5, see [Requesting a deployment](#requesting-a-deployment)). |
| `enabled_when` | deployment | no | A boolean expression over `settings` only; false hides the deployment. |
| `provider "<name>" { source, version, config }` | both | at least `source` | A Terraform provider: `source` and `version` (a version constraint) are literal strings; `config` is an object of expressions. A definition declares a provider once. A deployment can't declare one the service declares; two deployments may declare the same one (see below). |
| `component "<name>" { module, inputs }` | both | at least one | A Terraform module: `module` is a literal string, `inputs` an object of expressions. Names are identifiers, unique per definition. |
| `exports` | deployment | no | An object of strings offered to the service (see [Exports, archive and delete](#exports-archive-and-delete)). |
| `status { }` | both | no | Values for the status keys Anvil declares (see [Status](#status)). |
| `lifecycle { archive_targets, destroy_on_delete, stateful }` | see [Exports, archive and delete](#exports-archive-and-delete) | no | Lists of definition-relative addresses. `archive_targets` is for the service only. |
| `import { to, id }` | service | no | A resource an existing repository is adopted into (see [Importing](#importing-an-existing-repository)). `to` is a literal definition-relative address, such as `"repository.github_repository.this"`; `id` is an expression, usually `anvil.name`. Repeat the block for more than one resource. |

Any other attribute or block is a load error, including `type`,
`binding`, `enabled_when` or `exports` on the service, `import` or
`implies` on a deployment, a deployment
without a `type`, a `cloud` block, `archive_targets` on a deployment, an
unknown status key, and the old `keep_on_delete` (now
`destroy_on_delete`). Literal-only fields (`type`, `title`, `source`,
`version`, `module`, the lifecycle lists, `choices`, `immutable`,
`descriptions`, `implies`) are evaluated without variables.

**Providers shared by deployments.** A managed deployment and a cloud on
the same provider both need its Terraform provider, configured
differently, so two deployments may each declare it. A service's root
module configures each provider once, and a service has one deployment,
so the two never meet. A service from before that rule with two
deployments that declare the same provider fails to render, naming both.

## Names a definition may reference

Expressions are Terraform expressions, evaluated by Terraform. Anvil only
checks which root names they use and rewrites them; any other root name
is a load error.

| Name | Available in | Value | Rewritten to |
| --- | --- | --- | --- |
| `anvil.name` | both | The service name, `^[a-z][a-z0-9-]*[a-z0-9]$`, 3 to 25 characters | `var.anvil.name` |
| `anvil.description` | both | The service description, may be `""` | `var.anvil.description` |
| `anvil.lifecycle` | both | `"active"` or `"archived"` | `var.anvil.lifecycle` |
| `anvil.org` | both | The GitHub organization Anvil serves | `var.anvil.org` |
| `anvil.imported` | both | `true` for a service made by `anvil service import`, for its whole life; `false` otherwise, and for an add-on's instance | `var.anvil.imported` |
| `anvil.stopped` | deployment (contract 4) | `true` while the service's deployment is stopped (`anvil service stop`), `false` otherwise. Referring to it is what makes a deployment one that can stop: see [Stopping a deployment](#stopping-a-deployment-contract-4) | `var.anvil.stopped` |
| `settings.<x>` | both | This definition's settings, defaults applied | `var.settings.<key>.<x>` |
| `binding.name` | deployment with a `binding { }` block | The name of the binding this deployment uses | `var.binding.<key>.name` |
| `binding.<x>` | deployment with a `binding { }` block | A value of the binding revision this deployment uses, defaults applied; `<x>` must be declared in the block | `var.binding.<key>.<x>` |
| `options.<x>` | both | This definition's options, defaults applied; an unset option without a default is `null` | `var.options.<key>.<x>` |
| `component.<c>.<output>` | both | An output of a component in the same definition | `module.<key>_<c>.<output>` |
| `children.deployment` | service | A list with one `{ name, type, binding, exports }` per deployment the service has; `binding` is `{ name, revision }`, or `null` for a deployment whose definition has no `binding { }` block | `local.children_cloud` |

`<key>` is `service` or `cloud_<name>`. A deployment's key keeps the
`cloud_` prefix contract 1 gave it, in generated addresses and in the
server's `settings "<key>" { }` blocks, so that moving a catalog to
contract 2 moved no Terraform state. All of Terraform's functions
are available, except in `enabled_when`, which Anvil evaluates itself with
only `length`, `contains` and `lower`.

A provider's `config` in a deployment may use only `anvil.*` and `binding.*`,
so one binding revision always configures the provider the same way. The
service's provider config has no such limit.

A definition cannot reference another deployment's components, binding or
options. Deployments reach the service only through exports.

## Settings, bindings and options

Three kinds of value reach a definition, one per audience. The catalog
declares each schema; Anvil supplies the values and checks them against
it.

| Value | Declared in | Supplied by | Answers | Where it lives |
| --- | --- | --- | --- | --- |
| Setting | `settings { }` in any definition | Operator | How every service, or every cloud of a provider, is deployed | Server configuration, `settings "<key>" { }` or the `ANVIL_SETTINGS` JSON file |
| Binding | `binding { }` in a deployment definition | Operator | Where its deployments land | A cloud binding resource in Anvil, for the provider named after the deployment |
| Option | `options { }` in any definition | Requester | What one service, or its deployment, chooses | Stored on the service |

### Settings

- Values are converted to the declared types, with defaults applied, when
  the server starts. A conversion failure, an attribute the definition
  doesn't declare, or a key the catalog has no definition for stops the
  server, naming the file and line when it can. A definition with no
  entry gets its defaults.
- One exception: an attribute the definition's `binding { }` block
  declares (and its `settings { }` block doesn't) is where clouds land,
  which bindings say now. The server starts, ignores the value, and warns,
  naming the file and line, asking to remove it and, while no valid
  binding for the provider exists, giving the `anvil binding create`
  command that holds the values.
- `enabled_when` is evaluated once, at start.
- The API never shows settings values.

### Cloud bindings

A cloud binding is an Anvil resource that says where one provider's
clouds land, such as the shared GCP project, region and Workload Identity
provider. Settings say how a cloud is deployed; its binding says where. A
service's cloud is a cloud definition plus, when the definition declares
a `binding { }` block, a binding revision. A cloud definition without the
block takes no binding.

- Operators create, update, list, show and delete bindings through the
  API (`/v1/bindings`) and CLI, for example
  `anvil binding create -deployment=gcp -set project_id=... gcp-shared`.
  Binding writes need no Terraform and answer at once. A write that
  repeats the latest revision's values changes nothing.
- Anvil checks a binding against its provider's `binding { }` block on
  every write (an undeclared attribute, a missing required one, a wrong
  type, or a provider the catalog has no cloud for is a field error naming
  it) and stores the values in the declared types, without defaults. It
  checks again on every read, against the loaded catalog, and reports the
  result as the binding's `status` (`valid`, `errors`). An invalid binding
  can't be chosen for new clouds, and applies that use it fail with an
  error naming the binding and revision. For a provider whose cloud
  declares no `binding { }` block, values are stored as given.
- A cloud definition with a `binding { }` block can be requested only
  while its `enabled_when` (if any) holds and at least one valid binding
  exists for its provider; `GET /v1/catalog` says which is missing.
- A new cloud records the binding it lands with and that binding's latest
  revision. Requesters choose it with `-binding` on `anvil service deploy`
  and `anvil service create`
  (`anvil service deploy -binding=gcp-shared orders`), or
  `binding` in the API request. Without one, the provider's only valid
  binding is used; none, or several, is a field error.
- Bindings are versioned. Updating one stores a new, immutable revision,
  which clouds created afterwards use. Existing clouds keep the revision
  they recorded, and applies, archives and service deletes render with it,
  so a binding update never re-applies running services. An existing
  cloud keeps its binding: naming another is a `409`.
- An operator moves a service to its binding's latest revision with
  `anvil service migrate NAME`, or `-all` for every outdated service. It
  records the latest revision and applies the service, so Terraform changes, or replaces,
  whatever the new values touch. The latest revision must be valid. A
  service body lists the deployments that are behind under
  `binding_updates`.
- Binding defaults are applied when a cloud renders, not stored, so a
  catalog that changes a `binding { }` default changes existing clouds on
  their next apply, as for options.
- Deleting a binding is refused (`409`) while any cloud records one of its
  revisions. Deleting a service releases its clouds' bindings.
- Binding values are configuration, not secrets: the API returns them, and
  credentials stay in the server environment (see
  [Known limitations](#known-limitations)).
- **Migration.** Clouds created before clouds recorded a binding are
  migrated onto one when the server starts, with no Terraform change
  ([Releases and upgrades](releases.md#deployments-created-before-bindings)).

### Options

- Requesters set options with `-option name=value` on
  `anvil service create` and `anvil service deploy`, or `options` in
  the API request. An unknown name or a value of the wrong type is
  rejected with a field error listing the valid names.
- The service's options and its deployment's are set with the same flag
  and field, and Anvil gives each to the definition that declares it. So
  a name belongs to one of them: a catalog whose service and one of its
  deployments both declare an option fails to load, naming both.
  `anvil service create` sets the service's options, with or without a
  deployment, and the deployment's when it asks for one.
  `anvil service deploy` sets only the deployment's, and refuses one of
  the service's. An add-on's options are set on their own command, so
  their names are free.
- `choices` lists the values an option accepts, so a bad one is refused
  when it is requested instead of failing in Terraform:

  ```hcl
  options {
    template = optional(string, "go")
  }
  choices = {
    template = ["go", "python", "rust", "typescript"]
  }
  ```

  A value outside them is a field error that lists them
  (`template must be one of go, python, rust, typescript`); `null`, which
  takes the default, is always accepted. These are load errors: a name
  that isn't a declared option, an option whose type isn't `string`,
  `number` or `bool`, a value that doesn't convert to the option's type,
  an empty list, and a default that isn't one of the choices.
- A stored value that a later catalog no longer lists fails the
  service's next apply, naming the option, the value and the choices.
  Anvil doesn't change or drop it: the requester sets an offered value,
  or `null`, and the apply goes through.
- Anvil stores only what the requester chose. Defaults are applied at
  every apply, so changing an option's default in the catalog changes
  existing services on their next apply. Catalog authors treat a default
  change as a migration, or make the option immutable.
- `immutable` lists options that are fixed once a service has them, the
  way a deployment's type is fixed, for a choice the service can't move
  away from, such as the template its repository was created from:

  ```hcl
  options {
    template = optional(string, "go")
  }
  immutable = ["template"]
  ```

  When the service, its deployment or its add-on is created, Anvil stores
  each immutable option's effective value: the requester's choice, or the
  catalog's default at that moment, so a later change of the default
  never moves it. One with no default that isn't chosen stores nothing
  and stays unset. Asking for the stored value again changes nothing;
  asking for another, or `null`, is a `409` naming the option and its
  value. A name that isn't a declared option is a load error.
- A service from before an option was immutable stores nothing for it,
  so its value is the catalog's default: Anvil refuses any other, and
  records the default at the service's next apply, without a new
  generation. There is no startup migration (see
  [Known limitations](#known-limitations)).
- If the catalog later removes a name from `immutable`, the stored value
  stays and can be changed like any other option.
- `descriptions` gives an option one line that says what it is for
  (contract 5). `GET /v1/catalog` returns it. A name that isn't a
  declared option, and text that is empty or spans lines, are load
  errors.
- `implies` on the service says what each value of one of its options
  implies, such as the deployment a game template runs on and the ports
  it opens (contract 5, see
  [Requesting a deployment](#requesting-a-deployment)).
- A stored option the catalog no longer declares, of the service or of
  its deployment, is dropped when
  rendering, with a warning in the apply log, on the operation, and in
  the service's `status.warnings`, until an apply no longer finds it.
  The warning gives the command that clears it:
  `anvil service deploy -option name=null NAME` unsets a stored option
  the catalog no longer declares, and `anvil service create` does the
  same for one of the service's. Any other value for it, and `null` for
  a name that is neither declared nor stored, is rejected like any
  unknown name.

`GET /v1/catalog` (`anvil catalog show`) lists each definition's title,
`type`, components, whether it can be requested and why not, each option's name,
type, default, choices and description and whether it is immutable, and each binding
schema. It never shows settings
values.

## Status

Anvil declares the status vocabulary below; a catalog only supplies values
for it. An unknown key is a load error, every key is optional, and a value
of the wrong type fails the apply. Lifecycle phases (such as ready and
archived) belong to Anvil's state machine and are never set by a catalog.

Status is replaced as a whole after each successful apply and kept as it
was after a failed one.

**Service** (`status { }` in the service definition)

| Key | Type | What Anvil does with it |
| --- | --- | --- |
| `repository_url` | string, `https://github.com/<org>/<repo>` | Shown by `service get` and `service list`. The CLI derives the GitHub repository from it to follow CI. |
| `ci_commit` | string, a commit SHA | After an apply, the CLI waits for GitHub Actions runs on this commit before reporting the service deployed. Needs `repository_url` and a cloud with a `url`. |
| `image` | string, an image reference without a tag | Shown by `service get`. When the service is deleted, if it is `ghcr.io/<org>/<package>`, Anvil deletes that package first, or prints the command to when its GitHub identity can't. |

**Deployment** (`status { }` in each deployment definition)

| Key | Type | What Anvil does with it |
| --- | --- | --- |
| `provider` | string | Defaults to the deployment's name. Set it only to that name: Anvil doesn't check it. |
| `kind` | string | Stored and returned by the API, such as `cloud_run_service`. Not interpreted. |
| `id` | string | The cloud's identifier, shown by the CLI and in delete summaries. |
| `url` | string | Where the service answers. The first cloud with a `url` is the deploy target: the CLI waits for CI and prints it. |
| `address` | string (contract 4) | Where the service is reached when that isn't a URL, such as `34.1.2.3:25565`. Shown by `service get` and `service list`. Unlike `url`, it doesn't make the CLI wait for CI. |
| `public` | bool | Whether `url` answers without authentication. The CLI's hint changes from opening the URL to saying it needs credentials the cloud accepts. |
| `console_url` | string | A link to the provider console, shown by the CLI. |

The API returns status only under each service (`status`) and each cloud
(`status.clouds`, each with its definition's `title`). An archived
service reports no cloud in `status.clouds`, as its clouds are torn down.
Anvil adds `stopped` to a deployment's status itself. It is `true` once an
apply that stopped the deployment succeeded, and a catalog can't set it.

## Exports, archive and delete

**Exports.** A deployment's `exports` is an object of strings it offers
its service; without one it exports `{}`. The service sees every
deployment it has as `children.deployment`, a list of
`{ name, type, binding, exports }`, and decides what to do with them. The Laratechs catalog merges them into the
repository's Actions variables.

**Lifecycle addresses** are written relative to the definition: a
component name (`run`), or a component name and a resource address inside
it (`repository.github_repository.this`). Anvil rewrites them to
root-module addresses.

| Attribute | Kinds | When Anvil uses it |
| --- | --- | --- |
| `archive_targets` | service | While the service is archived, applies run with `-target` for each address only. |
| `destroy_on_delete` | both | When the service is deleted, Anvil removes every other address from state (forgotten, not destroyed), then applies a configuration with the providers and no components, which destroys the listed addresses. |
| `stateful` | both, and add-ons | Addresses of resources that hold data, such as databases, buckets and image repositories. Anvil names them before it archives or deletes a service. For a service or deployment they never change what is applied. A developer needs [an admin's approval](how-it-works.md#deleting-data-takes-an-admin) to undeploy or archive a deployment that lists any. For an add-on they are also what Anvil [keeps](#kept-data) when it is removed. |

- **Archive** tears down every cloud's resources to save cost, using the
  same `destroy_on_delete` set as deleting the service: Anvil forgets the rest
  of each cloud's state, applies a configuration that has the service but
  no cloud components, targeted at those addresses, and then applies the
  service's `archive_targets`. The service and its clouds stay on record.
  **Restore** runs a full apply, which recreates the clouds.
- A `self-managed` deployment is never torn down by an archive: it is
  the service's own cloud, and restoring couldn't bring back what its
  team built there. Archiving its service is refused (`409`), and deleting
  the service destroys its `destroy_on_delete` addresses after a warning that
  everything in the cloud goes with them. So `destroy_on_delete` on a
  self-managed deployment means "deleting the service may delete this cloud".
- A cloud with no `destroy_on_delete` makes its service impossible to
  archive or delete (`409`): Anvil refuses rather than forget the
  cloud's resources or leave them running. A service archived by a release
  from before archive tore clouds down keeps such a cloud running when it
  is next applied, with a warning.
- **Data loss.** `anvil service delete` names the `stateful` resources
  whose data is lost before you confirm. An archive names only its
  clouds' stateful resources, as it keeps the service's own, and says
  that restoring the service doesn't bring the data back. A delete
  names all of them. A service body lists them under a top-level
  `stateful` array, each as `{ address, cloud? }`: the root-module
  `address`, and the `cloud` provider for a cloud's resource (absent for
  the service's own). An archived service lists only its own, as its
  clouds are torn down. `GET /v1/catalog` lists each definition's
  `stateful` addresses.
- **Admin approval.** When a deployment definition lists any `stateful`
  address, a developer can't undeploy or archive it without an admin's approval
  ([How Anvil works](how-it-works.md#deleting-data-takes-an-admin)). Anvil
  decides this from the definition, before anything runs, and treats every
  kind of resource the same. List each resource whose data can't be made
  again. Leave out one that can be rebuilt, unless a developer should have to
  wait for an admin before deleting it.
- The teardown configuration is rendered from the current catalog and the
  binding revision the cloud recorded, so a definition's providers must
  still be able to destroy resources that an older catalog created.

## Component manifest

An optional `anvil.json` at a module's root names its resource types in
requesters' terms for progress output. It never changes what is applied.

```json
{
  "labels": { "github_repository_file": "committing {key}" },
  "delete_labels": { "github_repository_file": "removing {key}" }
}
```

- `labels` maps a resource type to a label; `{key}` is replaced with the
  resource's `for_each` key.
- `delete_labels` replaces the default "deleting <label>" for a type.
- A type with no label is shown as its name without the provider prefix,
  with underscores as spaces: `google_service_account` reads "service
  account".
- Remote modules may carry a manifest too; Anvil reads it from
  `.terraform/modules` after `terraform init`. Resources in nested modules
  are labelled by the top-level component's manifest.
- Invalid JSON in a local manifest is a load error. Unknown fields are
  ignored.

## Importing an existing repository

A repository that predates Anvil can become a service
(`anvil service import`) when the catalog's service says what to adopt:

```hcl
service {
  # ...
  import {
    to = "repository.github_repository.this"
    id = anvil.name
  }
}
```

The block is additive: a catalog without it works as before, and
`anvil service import` is refused, saying the catalog has no import block.
Servers older than the release that reads the block fail to load a catalog
that declares it, so such a catalog sets `requires_anvil` to that release.

- **Rendering.** A service made by import has `spec.imported`, and Anvil
  renders each import block into the root module as Terraform's
  `import { to = module.service_<component>.<address>, id = ... }`. A
  service never made by import renders none. Terraform ignores an import
  for an object already in state, so the block stays for the service's life.
- **What the requester is shown.** Before it applies, Anvil plans the
  service's root module, with the import, in a scratch directory with no
  state lock, and reports the plan: attributes of the imported resources
  that would change (`github_repository`), and which `github_repository_file`
  resources would create a file the repository already has, which overwrites
  it. The requester confirms by naming the service. Nothing in the
  repository changes before that.
- **No code is seeded.** The module's template arguments must be ignored once
  a repository exists, as the Laratechs catalog's `ignore_changes` does, so
  the template's code never reaches an imported repository. The module can
  still commit files of its own, and the plan lists them.
- **`anvil.imported` says the repository was adopted.** It is `true` from
  the import on, so a module can tell an adopted repository from one it
  created, and add only the files the repository lacks. The Laratechs catalog
  does this, and adds its CI workflow only when the repository has none. Anvil
  doesn't require it, but the plan shows any file the module would overwrite.
  Servers older than the release that has it fail to plan a definition that
  reads it, so such a catalog sets `requires_anvil` to that release.
- **Import takes no deployment.** Give the service one afterwards, as for any
  service.
- **Deleting the service destroys the imported repository,** as for any service:
  `destroy_on_delete` doesn't know where a repository came from.

## Engine behaviours

**Generated root module.** For each service, Anvil writes `main.tf.json`
and `terraform.tfvars.json` into its work directory, then runs
`terraform init` and `terraform apply`.

- There is one root module per service, holding the service definition
  and each of its clouds, and one Terraform state per service.
- Module addresses are `module.<key>_<component>`. Renaming a component or
  a deployment moves state, so it is a migration for the catalog, not a free
  change.
- Status blocks become outputs named `service` and `cloud_<provider>`;
  exports become `local.cloud_<provider>_exports`.
- `required_version` is `>= 1.7`, plus the catalog's `terraform_version`
  when it declares one. The variables `anvil`, `settings`, `options` and
  `binding` are typed `any`; `binding` holds an entry only for clouds whose
  definition has a `binding { }` block.
- Providers from all included definitions go into one `required_providers`
  (with each `version` constraint) and one provider block per name,
  without aliases. A service has at most one cloud per provider, so one
  binding configures each provider.
- With a state bucket configured, the backend is `gcs` with prefix
  `<state prefix>/<service>`; otherwise state is local.

**Credentials.** Anvil gives Terraform one identity of its own:
`GITHUB_TOKEN`, fresh for every command, plus Git credentials for
`https://github.com/` so `git::` modules in the organization can be
fetched. Every other provider authenticates from the server's
environment, for example Application Default Credentials for Google, or
`CLOUDFLARE_API_TOKEN` for Cloudflare. A catalog must not expect
credentials in settings, bindings or options. If only some servers will
have a provider's credentials, use that provider only when a setting turns
its resources on, so other servers don't need them.

**Fetching.** Anvil fetches a `git::` catalog with a depth-1 fetch of the
ref and caches it under the data directory, once per commit. If the
remote is unreachable at start, Anvil loads the commit it last fetched for
that ref, and logs a warning.

## Add-ons (contract 3)

An **add-on** is extra infrastructure a service adds to its
platform-managed deployment, such as a database, which the platform team
maintains in the catalog. Every service that attaches an add-on on one
binding shares one **instance** of it, and each gets a **tenant** of its
own on that instance. Anvil creates the instance when the first service
attaches the add-on and destroys it when no service has a tenant or kept
data on it.

```hcl
addon "postgres" {
  title       = "PostgreSQL database"
  deployments = ["gcp"]            # platform-managed deployments it attaches to

  settings { tier = optional(string, "db-f1-micro") }  # the operator's, for instance and tenants
  options  { extensions = optional(list(string), []) } # a requester's, for one tenant

  instance {                       # one per binding, in a state of its own
    provider "google" { source = "hashicorp/google", config = { project = binding.project_id } }
    component "server" {
      module = "../components/cloudsql-instance"
      inputs = { name = anvil.name, project_id = binding.project_id, tier = settings.tier }
    }
    outputs = { connection_name = component.server.connection_name }
  }

  tenant {                         # one per service, in the service's state
    provider "postgresql" { source = "cyrilgdn/postgresql", config = { host = instance.connection_name } }
    component "database" {
      module = "../components/cloudsql-tenant"
      inputs = { service = anvil.name, instance = instance.connection_name }
    }
    exports = { ANVIL_DB_NAME = component.database.name }
  }

  lifecycle { stateful = ["database.postgresql_database.this"] }
}
```

- **`deployments`** (required) names platform-managed deployments. A
  self-managed service, or one without a deployment, is refused the
  add-on. The add-on's name may not be a deployment's.
- **`settings`**, **`options`**, **`choices`**, **`immutable`** and
  **`descriptions`** work as
  a deployment's; an immutable option is recorded when the add-on is
  attached. Settings are
  set in `settings "addon_<name>"` and reach both parts; options reach
  the tenant only.
- **`instance`** holds `provider` and `component` blocks and `outputs`,
  an object its tenants read. It may use `anvil` (`anvil.name` is the
  instance's own name, `<addon>-<binding>-<random>`, new each time the
  instance is created, because a provider may keep a deleted resource's
  name for days), `settings`, `binding` (the binding of the deployment it
  lands on: every listed deployment must declare each attribute it uses)
  and `component`. Its provider configurations may use only `anvil` and
  `binding`. **Outputs hold no secrets.** Anvil records them on the
  instance in plaintext, in its data directory and its backups, and writes
  them into each tenant's `terraform.tfvars.json`; they are not shown in
  the API. A tenant reads a secret by reference at apply time: the
  instance stores it where the tenant's provider can read it (a Secret
  Manager secret, for instance) and outputs its name. Anvil doesn't check
  what an output holds.
- **`tenant`** holds `provider` and `component` blocks and `exports`. It
  may use `anvil` (the service), `settings`, `options`, `instance.<output>`
  and `component`. Its provider configurations may use only `anvil` and
  `instance`. It uses the service's and its deployment's providers
  without declaring them, and may not redeclare one. Its exports are
  merged into its deployment's, so CI gets them as repository variables.
- **`lifecycle`** may only set `stateful`, the addresses of the tenant's
  resources that hold data. Anvil [keeps](#kept-data) them for a time when
  the add-on is removed. Without `stateful`, removing the add-on destroys
  the whole tenant at once.

**Engine behaviour.**

- An instance is keyed by add-on and binding: `<addon>-<binding>`, or
  `<addon>-<deployment>` for a deployment without a binding block. It
  records the binding revision it was created with, and isn't migrated.
- The instance's root module is in the server's data directory under
  `instances/<name>`, with the backend prefix beside the services' (the
  default `anvil/services` gives `anvil/instances/<name>`). Its outputs are
  the root output `instance`, marked sensitive, which keeps them out of
  Terraform's logs but not out of Anvil's records.
- A tenant renders in the service's root module as
  `module.addon_<name>_<component>`, with the instance's outputs as
  `var.instance.addon_<name>`. A service waits, without failing, until
  its instance is ready: its operations stay running with step
  `waiting`, and the instance queues it when ready. The first attach
  takes as long as creating the instance. If the instance's apply fails,
  the requests waiting for it fail with its error; repeating one retries
  the instance, as does a server restart.
- A detach renders the tenant's providers without its components, so the
  apply destroys the tenant, except the data it [keeps](#kept-data). An
  undeploy detaches every add-on the same way. Deleting the service destroys the
  tenant with the rest, and any kept data.
  Archiving a service with an add-on is refused: an archive would destroy
  the data, and a restore couldn't bring it back.
- The instance's tenants are counted from service records, never stored:
  a service whose spec attaches the add-on while active, or whose status
  records a tenant on it (one being destroyed, or partly applied) or kept
  data on it. The instance is applied when it isn't ready or the catalog changed, and
  destroyed when the count is zero. Before destroying it, Anvil marks it
  deleting and counts again, so a service attaching meanwhile is either
  counted or waits for a new instance.

### Kept data

When a service removes an add-on, Anvil keeps the tenant's `stateful` resources
for 30 days (the server's `kept_data.retention`) and destroys the rest of the
tenant. Attaching the add-on again on the same binding brings them back. When
you write an add-on, keep this in mind:

- **What the data depends on is kept too.** Anvil keeps every resource in the
  tenant that a `stateful` one depends on. A database can't exist without the
  role that owns it, for example, so the role is kept as well.
- **Access must not be kept.** Put whatever gives the service access, such as an
  IAM grant, in resources that the data doesn't depend on. They are destroyed
  when the add-on is removed.
- **Use `moved` blocks when you rename.** Kept data comes back at the addresses
  it had. If you rename a component or a resource without a `moved` block,
  attaching the add-on again destroys the data at the old address.
- **The providers must still work.** Anvil deletes kept data with the current
  catalog's providers for the add-on's tenant and its deployment, and without
  any components.

Kept data has a Terraform state of its own, with the prefix
`anvil/kept/<service>/<instance>` beside the services' prefix.
[How Anvil works](how-it-works.md#kept-data) describes the steps.

## Stopping a deployment (contract 4)

A deployment can stop when its definition refers to `anvil.stopped`. There
is nothing else to declare. `anvil catalog show` says whether each
deployment can stop. A requester stops one with `anvil service stop` and
starts it again with `anvil service start`. Each is an operation that
applies the service with `anvil.stopped` set to `true` or `false`.

Stopping turns the deployment's compute off and keeps everything else,
such as its disk, its static address and its identities. The definition
decides what that means by making only its compute depend on
`anvil.stopped`:

```hcl
deployment "vm" {
  type = "self-managed"

  component "server" {
    module = "./components/vm"
    inputs = {
      name    = anvil.name
      running = !anvil.stopped # stopped: the VM is off, its disk and address stay
    }
  }

  status {
    id      = component.server.id
    address = "${component.server.ip}:25565"
  }
}
```

- **It must keep data.** A stop is not a teardown. Changing
  `anvil.stopped` must not replace or destroy anything that holds data.
  Undeploying stays the destructive action.
- **Status follows the apply.** The service's status shows the deployment
  `stopped` only after the apply that stopped it succeeded. A failed stop
  leaves the status as it was, and repeating the request retries it.
- **Other changes keep it.** Deploying with new options, planning and
  migrating render a stopped deployment with `anvil.stopped = true`, so it
  stays stopped. Undeploying clears it, so a later deployment starts
  running.
- **Refusals.** Anvil refuses, saying why, to stop or start an archived
  service, a service with no deployment, or a service whose deployment's
  definition doesn't refer to `anvil.stopped`. A deployment left
  stopped after its definition stopped referring to it can still be
  started.
- **Only deployments.** The service, an add-on's instance and its tenant
  can't refer to `anvil.stopped`.

## Requesting a deployment

Requesters ask for a deployment with `anvil service deploy` or
`anvil service create -deploy`, and may name one with
`-deployment=<name>`. A deployment is offered when it is enabled and, if
its definition takes a binding, has a valid one. The request gets the
first of these that applies:

1. The deployment the service already has. A service has one, and keeps
   it until it is undeployed: a request for another is a `409`.
2. The one the request names.
3. The one the service's options imply.
4. The catalog's `default_deployment`.
5. The only one the server offers.

If none applies, the request is refused and the error lists the
deployments the requester can name. If the deployment chosen this way
isn't offered, the request is refused with the deployment's name and the
reason it was chosen. Anvil doesn't move on to the next rule.

`implies` on the service says what each value of one of its options
implies (contract 5). Only one option may have it. The option must have
`choices`, and each key is one of them, written the way a requester types
it:

```hcl
options {
  template = optional(string, "go")
}
choices = {
  template = ["go", "python", "vintagestory"]
}
implies = {
  template = {
    vintagestory = {
      deployment = "gcpvm"
      options    = { ports = "42420/tcp,42420/udp" }
    }
  }
}
```

- **The deployment** is rule 3 above. It applies when the request names
  no deployment and the service has none. The option's value counts
  whether the requester sets it now, the service stored it earlier, or it
  is the option's default. So `anvil service deploy NAME` picks the same
  deployment later.
- **The options** belong to that deployment, and apply only when the
  service's deployment is the implied one. They are defaults: what the
  requester sets wins, and `null` returns an option to the implied value.
- **Implied options are stored when the request is made.** If the catalog
  later changes an implied value, deployments that already exist keep the
  value they stored, and only new deployments get the new one.
- **Load errors.** `implies` on more than one option, an option that isn't
  declared or has no `choices`, a key that isn't one of its choices, a
  deployment the catalog doesn't define, and an option or value that
  deployment doesn't accept.

## Moving to contract 5

Nothing changes for a contract 4 catalog that sets `contract = 5`. It can
then declare `default_deployment` in `catalog.hcl`, and `descriptions` and
the service's `implies` in its definitions. A contract 4 catalog that uses
any of them is refused at load, naming the contract it needs. Anvil still
reads contracts 2 to 4.

Requests no longer ask for a type of deployment. They name a deployment or
leave it to Anvil. If your catalog has several deployments, set
`default_deployment` so that `anvil service create -deploy NAME` works
without `-deployment`.

## Moving to contract 4

Nothing changes for a contract 3 catalog that sets `contract = 4`. Its
deployments can then refer to `anvil.stopped`, so they can stop and start,
and set the `address` status key. A contract 3 catalog that uses either is refused
at load, naming the contract it needs. Anvil still reads contracts 2 and 3.

## Moving to contract 3

Nothing changes for a contract 2 catalog that sets `contract = 3`; it can
then declare add-ons. Anvil still reads contract 2.

## Moving from contract 1

Contract 1 declared where a service runs with `cloud "<provider>"` blocks
without a type, and Anvil no longer reads it. To move a catalog: set
`contract = 2`, rename each `cloud "<provider>"` block to
`deployment "<provider>"` with the same label, give it a `type`, and read
`children.deployment` (whose entries have `name` where they had
`provider`) in the service. Keeping the labels keeps every generated
address, so existing services re-apply with no Terraform changes.

## Known limitations

- **A deployment's type is fixed while it is deployed.** A service can't
  move from a platform-managed deployment to a self-managed one, or back,
  in one step. `anvil service undeploy` removes the deployment (deleting
  its resources, a self-managed one's whole cloud, and the tenants of its
  add-ons), after which the service can be deployed again, of either type.
- **Old names.** Service bodies and generated names still say `cloud`
  for a deployment, as described at the top.
- **Instances aren't migrated.** An add-on instance keeps the binding
  revision it was created with until it has no tenants left.
- **One add-on instance per binding.** Tenants of one add-on on one
  binding always share an instance; a catalog can't ask for more.
- **Immutable options of existing services follow the default until
  their next apply.** A service from before an option was immutable
  stores nothing for it until its next apply records the catalog's
  default. If the default changes first, the service records the new
  one.

Contract 2 knowingly couples Anvil to GitHub and to its server environment:

- **GitHub.** Anvil assumes the service is a GitHub repository in
  `anvil.org` and that CI is GitHub Actions: the CLI follows CI on GitHub,
  and deleting a service removes the `ghcr.io` package named by `status.image`.
  A catalog that builds services elsewhere loses those features but still
  works.
- **Credentials.** Provider credentials come from the server's
  environment, not from bindings, so one Anvil server holds one identity
  per provider. Bindings that need different identities, such as two GCP
  organizations, are not supported.
