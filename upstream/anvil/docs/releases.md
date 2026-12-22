# Releases and upgrades

How Anvil is versioned, and what to do when you move a server to a new
release.

## Releases

A release is a git tag `vMAJOR.MINOR.PATCH` on `main` with an entry in
[CHANGELOG.md](../CHANGELOG.md) that lists breaking catalog changes explicitly.
Until v1.0.0 a minor version may break, as semver allows for v0.x; patch
versions don't.

`anvil version` reports the tag for a binary built from it, whether
downloaded from the tag's [release files](#release-files) or built by
`go install github.com/Laratechs/anvil/cmd/anvil@v0.1.0`, `make build`, or
`go build` in a clean checkout of the tag. Any other build is a **development
build**, with a version that isn't a bare tag: `dev`, a `git describe` such as
`v0.1.0-3-gabc1234` or `v0.1.0-dirty`, or a Go pseudo-version such as
`v0.1.1-0.20261106120000-abcdef123456`. A development build counts as newer
than every release: a catalog's `requires_anvil` constraint isn't checked
against it, so run a release to test a catalog's constraint.

### Cutting a release

Move the changelog's `Unreleased` entries under the new version, then tag the
commit that lands it:

```
git tag -a v0.2.0 -m "anvil v0.2.0"
git push origin v0.2.0
```

Pushing the tag runs the release workflow
(`.github/workflows/release.yml`). It refuses a tag that
isn't a bare `vMAJOR.MINOR.PATCH` on `main` with a changelog section, runs the
tests, builds the [release files](#release-files), checks that they report
the tag as their version, and attaches them to a GitHub release of the tag,
with the version's changelog section as its notes. It needs no secret of its
own, and running it again replaces the release's files. Then check the
release installs as the docs say:

```
ANVIL_E2E=1 go test ./e2e/ -v -run TestInstallRelease
```

`make dist` builds the same files from a checkout, into `dist/`. To try a
change to the release itself, run the workflow by hand on a branch: it builds
the files as a workflow artifact and releases nothing.

`TestUpgrade` upgrades from the latest `v*` tag behind `HEAD`, so every release
becomes the next one's baseline.

### Release files

Every release has a file for each platform, holding the one binary that is
both the CLI and the server, and a checksum for each:

| File | For |
| --- | --- |
| `anvil_vX.Y.Z_linux_amd64.tar.gz`, `anvil_vX.Y.Z_linux_arm64.tar.gz` | The server's host, and Linux machines |
| `anvil_vX.Y.Z_darwin_arm64.tar.gz`, `anvil_vX.Y.Z_darwin_amd64.tar.gz` | Macs: Apple silicon and Intel |
| `SHA256SUMS` | The SHA-256 of each file above |

Each tarball holds one file, `anvil`. The repository is private, so the
releases are too: download them with the GitHub CLI as someone who can read
it. [Using the CLI](cli.md#set-up) installs the CLI and
[Running the server](server.md#install-it-on-a-host) installs the server.
There is no container image before 1.0; one could wrap the same binary.

## Upgrading a server

1. **Read the [changelog](../CHANGELOG.md)** entries between your release and
   the new one. **Breaking catalog changes** are what your catalog must adapt
   to; **Breaking changes** are what the CLI, API or server configuration did.
2. **Check your catalog.** If its `requires_anvil` is set, it must allow the new
   release.
3. **Start the new server.** Install the release's file beside the running
   one and move the `anvil` link to it, as in
   [Install it on a host](server.md#install-it-on-a-host), then
   `sudo systemctl restart anvil`. The running server lets its Terraform
   applies finish first. The new one refuses to start rather than run with a
   configuration or catalog it can't honor, and names what to change
   (`journalctl -u anvil`): a removed environment variable and the setting
   that replaced it, an attribute the catalog no longer declares, or a version
   constraint that rules it out. Moving the link back and restarting returns
   to the previous release, unless the new one changed Anvil's stored records;
   the changelog says when a release does.
4. **Existing services converge at their next apply.** They don't change on
   their own. Run `anvil service list` to see which services are outdated, then
   `anvil service migrate -all` to converge them: it shows each one's plan and
   asks you to confirm. A service last applied with another catalog revision
   re-applies at the same generation, as does a repeated request
   ([How Anvil works](how-it-works.md#idempotency)).

`TestUpgrade` in the [validation harness](../e2e/README.md) checks that this
converges with nothing to add, change or destroy.

Engineers then move their CLI to the same release, the way they installed it
([Using the CLI](cli.md#set-up)).

## Older releases

What changed in configuration and data across releases, for a server that
upgrades from one of them.

### Records moved into an embedded store

The server keeps its records (services, add-on instances, bindings,
operations, tombstones and idempotency keys) in an embedded Raft store in the
data directory, not in `service.json`, `instance.json` and other files beside
each service's Terraform. This is a breaking change: a data directory from an
earlier version is not read, and there is no migration. A server started on one
begins with no services, and the old records stay where they are. Anvil has no
users to migrate. The data directory must be a persistent volume.

### Sign-in replaced GitHub tokens

Callers no longer sign in with GitHub tokens. (The only GitHub token a caller
can still send is the proof that an import must carry. Anvil doesn't keep it:
[Proof from GitHub](api.md#proof-from-github).) Before upgrading a server:

1. Set up the identity provider and add an `auth { issuer, client_id }` block.
   The server refuses to start without it
   ([Setting up sign-in with Okta](okta.md)).
2. Create the developer and admin groups and the `groups` claim. Without the
   claim everyone is a viewer and can't change anything.
3. Tell engineers to run `anvil login`. `ANVIL_TOKEN` is no longer read, and a
   GitHub token is answered `401`.

From then on, the requester recorded on operations and bindings is the
identity provider's login, not a GitHub login. The GitHub App no longer needs
the organization **Members** permission.

### Removed configuration

v0.1.0's `ANVIL_REGISTRY`, `ANVIL_REPO_VISIBILITY` and `ANVIL_AWS_*`
variables are no longer read. The server refuses to start while one is set, and
names the setting that replaces it:

| Removed | Replacement |
| --- | --- |
| `ANVIL_REGISTRY` | `registry` in `settings "service"` |
| `ANVIL_AWS_PARENT_ID` | `parent_id` of an `aws` binding |
| `ANVIL_AWS_REGION` | `region` of an `aws` binding |

The error names the replacement for every removed variable; these are the
common ones. Some variables are simply ignored:

- `ANVIL_GCP_FOLDER_ID`, `ANVIL_GCP_ORG_ID`, `ANVIL_GCP_BILLING_ACCOUNT` and
  `ANVIL_GCP_APIS` configured a GCP project per service, which Anvil no longer
  creates. They are ignored with a warning.
- `ANVIL_GCP_MEMBER_TEMPLATE`, `ANVIL_GCP_ROLES`, `ANVIL_AWS_GROUP_TEMPLATE`
  and `ANVIL_AWS_PERMISSION_SET_ARNS` went with team access, and are ignored.

The [changelog](../CHANGELOG.md) has the rest.

### The built-in catalog

Anvil no longer builds a catalog in. `source = "builtin"` is refused, and the
error names the catalog to use instead,
`git::https://github.com/Laratechs/anvil-catalog.git?ref=v0.5.0`. A service
last applied by a release that still built one in keeps a `builtin-<hash>`
catalog revision until its next apply.

### Settings that moved to bindings

Earlier releases took where Cloud Run services land (`project_id`, `region`,
`workload_identity_provider`) from `settings "cloud_gcp"`. They are a gcp
binding now.

Keep the values in settings for the first start of the new release. The server
migrates existing gcp deployments onto a binding named `gcp` made from them
(revision 1, with no Terraform changes) and offers the gcp deployment with it.
It then logs a warning naming the file and line, asking you to remove the
attributes, which it ignores from then on. With no existing gcp deployments it
makes no binding, and the warning gives the `anvil binding create` command that
holds the same values instead.

### Services created with a team

Teams were removed. A service provisioned with a team loses its team
repository access, CODEOWNERS file, `anvil-team-*` topic, and cloud team IAM
bindings and labels on its next apply, because the catalog no longer declares
them. Regrant access by hand if needed. Its stored record keeps a `team` key,
which Anvil ignores.

### Cloud Run services became public by default

Services created while the default was private turn public on their next
apply, unless they set `-option public=false` or the operator sets
`cloud_gcp.public` to `false`
([Public or private services](gcp-setup.md#public-or-private-services)).

### Secrets for Cloud Run services

Services created before secrets were supported get their runtime account's
secret grant on their next apply, which fails until Anvil's GCP identity has
`roles/resourcemanager.projectIamAdmin` on the shared project
([Anvil's GCP identity](gcp-setup.md#3-anvils-gcp-identity)).

### A project for every service

Early catalogs gave every service its own GCP project, with more in it than
today's [self-managed projects](gcp-setup.md#self-managed-projects). A service
created that way fails its next apply (its project is protected from destroy);
remove the old project from its Terraform state by hand, or archive it.

### Deployments created before bindings

Deployments created before they recorded a binding are migrated when the server
starts. For each deployment definition with a `binding { }` block:

- the values it declares are taken from the server's settings for that
  definition (`settings "cloud_gcp"`, as configured);
- they are stored as the binding named after the provider (`gcp`) at revision
  1, and recorded by every such deployment;
- nothing is re-applied, and the deployments render as before.

A second start changes nothing, and a provider with no such deployments gets no
binding. The migration never picks one of the operator's other bindings.

If the settings are missing, aren't a valid binding, or a binding with the
provider's name already says something else, the server still starts. It logs
each deployment it left unbound with the reason, and those deployments' applies
(including archive and force delete) fail until you fix the settings and
restart the server.
