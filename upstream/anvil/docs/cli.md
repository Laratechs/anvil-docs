# Using the CLI

The `anvil` command sends requests to an Anvil server, which creates and
changes your services. This page covers setup and every common task; run
`anvil` with no arguments for the full command list, and add `-help` to any
command for its options and examples.

## Set up

Install the binary from the latest release, point it at your server, and sign
in. The download uses the GitHub CLI, signed in (`gh auth login`) as someone
who can read Laratechs/anvil:

```
cd "$(mktemp -d)"
gh release download -R Laratechs/anvil -p 'anvil_*_darwin_arm64.tar.gz' -p SHA256SUMS
shasum -a 256 --ignore-missing -c SHA256SUMS
tar -xzf anvil_*_darwin_arm64.tar.gz anvil
mkdir -p ~/.local/bin && mv anvil ~/.local/bin/

export ANVIL_URL=https://anvil.example.com   # default http://localhost:8080
anvil login
anvil version
```

Pick the file for your machine: `darwin_arm64` (Apple silicon),
`darwin_amd64` (an Intel Mac), `linux_amd64` or `linux_arm64`. On Linux, check
it with `sha256sum --ignore-missing -c SHA256SUMS`. `~/.local/bin` must be on
your `PATH`. A file downloaded with a browser instead is quarantined by macOS;
`xattr -d com.apple.quarantine anvil` lets it run.

`anvil version` prints the release you installed and the one your server
runs. To upgrade, repeat the download; to install a particular release, name
its tag after `download` (`gh release download v0.4.1 ...`). Until 1.0 a minor
release may change what the CLI and server say to each other, so keep yours
at the server's release.

`anvil login` signs you in with the organization's identity provider
([Signing in](#signing-in)). The GitHub CLI also lets commands wait for your
service's CI on GitHub; its token stays on your machine.

### From source

With Go, `go install github.com/Laratechs/anvil/cmd/anvil@latest` builds the
latest release (or name a tag instead of `latest`). The repository is
private, so tell Go to fetch it from GitHub rather than the public module
proxy, and let git sign in to GitHub as you:

```
go env -w GOPRIVATE=github.com/Laratechs/*
gh auth setup-git
```

From a checkout, `make install` builds the binary from your working tree into
`~/.local/bin/anvil` (set `BINDIR` to put it elsewhere), stamped with
`git describe` as its version. `make uninstall` removes it.

### Servers with a self-signed certificate

A server whose certificate isn't signed by an authority your machine trusts,
such as a self-signed one, is refused with a certificate error. If you trust
the server, tell the CLI not to check its certificate:

```
export ANVIL_TLS_SKIP_VERIFY=true   # or -tls-skip-verify on each command
anvil login
```

Only the Anvil server goes unchecked: the identity provider and GitHub are
still verified. Anyone between you and the server could read your
credentials, so use it only on a network you trust, and prefer a certificate
from a trusted authority for a server people rely on.

## Signing in

```
anvil login     # prints a link and a code, and waits for you to approve in a browser
anvil whoami    # who the server takes you to be, your groups and your role
anvil logout    # remove the stored credentials and end the sign-in at the identity provider
```

`anvil login` prints a link and a code. Open the link in any browser, on this
machine or another, check the code and approve; the command finishes by
itself. Anvil never sees your password, and the token the CLI receives works
only for Anvil. You don't sign in to Anvil with a GitHub token, and
`ANVIL_TOKEN` is no longer read.

What you may do is your role, from your groups at the identity provider.
Everyone signed in may look. Creating and changing services takes the
developer role. Managing bindings, migrating services, cancelling a retrying
operation, saving or restoring the cluster's records and deleting services
take the admin role. So does [deleting data for
good](#deleting-data-takes-an-admin), where a developer can instead ask for an
admin's approval. A command you may not run says which group's
members may; once you have been added, run `anvil login` again.

The access token lasts about an hour, and the CLI replaces it without a
prompt for as long as your identity provider allows. When that ends, a
command says to run `anvil login` again.

Credentials are kept per Anvil server in `credentials.json`, in
`$ANVIL_CONFIG_DIR` if set and otherwise the `anvil` directory of your
configuration directory (`~/.config/anvil` on Linux,
`~/Library/Application Support/anvil` on macOS). How the CLI looks after
them:

- The file is readable only by you (mode `600`). If it is ever readable by
  others, commands refuse to use it and say how to fix it.
- Credentials are sent only to a server address that is `https`, or `http`
  on this machine.
- Commands running at once take turns replacing an expired token, through a
  lock file beside it (`credentials.json.lock`), so they never sign each
  other out.
- `anvil logout` removes the entry and tells the identity provider to revoke
  the sign-in, so a copy of the file stops working too. If the provider
  can't be reached, the entry is still removed and the command says so.
- When the identity provider ends a sign-in (it expired or was revoked), the
  entry is removed and the next command says to run `anvil login`.

The file isn't in your operating system's keychain: anything running as you
can read it.

## Create a service

```
anvil service create orders            # a repository and CI
anvil service create -deploy orders    # also somewhere to run, on the platform
```

The repository starts with a Go app, a Dockerfile and CI that builds a
versioned image on every merge to main. CI publishes the image only once the
service has a deployment, to that deployment's own image repository; until
then it skips delivery.

With `-deploy`, Anvil pushes a commit that starts the service's CI, which
builds the image and deploys it. The command waits for that run, then prints
the URL. It follows CI on GitHub with your own GitHub token (`GH_TOKEN`, else
`gh auth token`), which never goes to Anvil, and `-wait-deploy=false` skips
it. A deployment reached at an address instead of a URL, such as a game
server's `34.1.2.3:25565`, doesn't wait for CI: the command prints the
address. Repeat a command whenever you like: it changes only what differs
from what you asked for, and retries from where it stopped if the last
attempt failed.

Every change waits until it is done and shows its progress. When Anvil can
tell a failure is temporary, such as a rate limit, it retries by itself, after
1, 4 and 16 minutes at most, and keeps waiting: the progress line says
`Retrying`, and `anvil service get` shows a `Retrying:` line with the attempt
that failed, when the next one starts, and the command that stops it. Interrupting with
Ctrl-C stops the waiting, not the change, and so does reaching `-timeout`
(35 minutes by default). Pick it back up with `anvil operation wait <id>`, or
skip the wait with `-wait=false`, which prints the operation once Anvil
accepts the request.

## Bring an existing repository under Anvil

```
anvil service import orders
```

A repository that predates Anvil can become a service with the same name. You
need Anvil's developer role, and you must be an admin of the repository on
GitHub. The command first asks you to prove that by signing in to GitHub:

```
Importing needs proof from GitHub that you are an admin of the repository. To sign in to GitHub, open this link in a browser:

    https://github.com/login/device

and enter the code WDJB-MJHT.

Waiting for you to approve (the code works for 15m0s)...
```

Open the link in any browser, on this machine or another, enter the code and
approve. The command then carries on by itself. Anvil uses the sign-in only to
ask GitHub who you are and whether you are an admin of the repository. It
isn't stored, so each import asks again. If you aren't an admin, the command
says so and changes nothing. Ask an admin of the repository to make you one, or
to import it.

Some repositories can never be imported, such as Anvil's own. The server
refuses their names whoever asks, and the message names the matching entry in
[`github.reserved_repositories`](server.md#configuration-reference).

Anvil never adds application code. It adds only files that the repository
lacks, and leaves the ones it already has as they are. Before it changes
anything, it shows you:

- The files it adds: the template's lint configuration, and the template's CI
  workflow if the repository has no GitHub Actions workflow. Anvil adds them
  once, and then they are yours.
- `.github/anvil-ci.env`, which holds the variables Anvil sets for CI. This is
  the one file Anvil keeps up to date, so don't edit it.
- The repository settings it changes, such as visibility and merge options,
  with their current and new values. The description is one of them: without
  `-description`, Anvil replaces it with a generated one.

Type the service name to confirm. `-confirm=orders` skips that prompt, but not
the GitHub sign-in, so a script can't import a repository by itself.

If the repository has its own workflow, it keeps its own CI, and the preview
says so. Your workflow can read Anvil's variables from `.github/anvil-ci.env`,
or as GitHub Actions variables. The import sets `ANVIL_IMAGE`, and a deployment
adds more, such as `ANVIL_GCP_PROJECT` for [Cloud Run](gcp.md). Your workflow
has to build and deploy the service with them.

This is how the Laratechs catalog imports a repository. Another catalog may
replace files that the repository already has. The preview lists those too.

Choose the template the added files come from with
`-option template=python` when it isn't the default. Afterwards it is an
ordinary service: give it somewhere to run with `anvil service deploy`.
Deleting it deletes the repository, as for any service. A
catalog must say how to import ([the contract](catalog-contract.md#importing-an-existing-repository));
without it the command says so.

## Give a service somewhere to run

A **deployment** is where a service runs. The catalog names each one, and
`anvil catalog show` lists them with their type: **platform-managed** (on the
platform, the shared infrastructure the platform team runs) or
**self-managed** (a cloud of the service's own, which you deploy into
yourself). A service has at most one, and keeps it until
`anvil service undeploy` removes it ([below](#remove-a-deployment)), so choose
before you deploy.

```
anvil service deploy orders                          # the one Anvil picks
anvil service deploy -deployment=gcpproject orders   # a cloud of its own instead
anvil service deploy -binding=gcp-eu orders          # pick where it lands, when there are several
anvil service deploy -option public=false orders     # require authentication on its Cloud Run service
```

Without `-deployment`, a service that has no deployment gets the one its
options imply, such as a game template that runs only on a VM. If they imply
none, it gets the catalog's default, or else the only deployment the server
offers. If none of these applies, the command is refused and lists the
deployments to choose from
([Requesting a deployment](catalog-contract.md#requesting-a-deployment)).
`anvil service create -deploy` picks the same way.

A deployment can be public by default, as a Cloud Run service is in the
Laratechs catalog. Check its options in `anvil catalog show` before you deploy
anything that must stay private.

A new deployment takes its only valid binding, and `-binding`
chooses when there are several. It keeps the revision of the binding it was
created with, and an existing deployment keeps its binding.

`-option` sets a choice the catalog offers for the deployment.
`anvil catalog show` lists each option with its type, its default, the values
it accepts, and what it is for when the catalog says.

- **Defaults.** An option you don't set takes the catalog's default, and
  `name=null` returns one to it. When the service's options imply options of
  its deployment, such as the ports a game template opens, those are the
  defaults instead. `default set by the platform team` means the default
  comes from the server's settings.
- **Allowed values.** An option may accept only the values listed after
  `one of`. Any other is refused, with the list.
- **Fixed options.** An option shown as `fixed once set` keeps the value the
  service was created with, or the default if it chose none. Asking for
  another is refused.
- **Retired options.** When the catalog stops offering an option a service
  has set, the service's warnings say so until `-option name=null` clears it.

A catalog can also offer options for the service itself. You set those with
the same flag on `anvil service create`, with or without a deployment
(`anvil service create -option template=python orders`), and Anvil gives each
option to whichever declares it. For Cloud Run, see
[Running services on Cloud Run](gcp.md).

## Remove a deployment

```
anvil service undeploy orders    # keeps the service and its repository
```

This deletes the deployment's resources as `anvil service delete`
does: a Cloud Run service with its images, and for a self-managed deployment
the whole cloud, such as a project, with everything your team built in it.
Anvil lists what will be deleted, naming the resources that hold data, and asks
you to type the service name. If any resource holds data, a developer needs
[an admin's approval](#deleting-data-takes-an-admin).

What happens to the data depends on where it is:

- **Kept for 30 days:** data in the add-ons attached to the deployment, such as
  a PostgreSQL database. To get it back, deploy the service again on the same
  binding and attach the add-on again ([Remove an add-on](#remove-an-add-on)).
- **Destroyed at once:** the deployment's own data, such as its images, a VM's
  disk, or anything in a project of the service's own.

Afterwards the service has no deployment and can be deployed again, of either
type. A service with no deployment is left as it is, and repeating the command
after a failure retries it.

## Stop and start a deployment

```
anvil service stop survival     # turns compute off, keeps its disk, address and identities
anvil service start survival    # turns it back on, with the same data and address
```

Stopping turns a deployment's compute off to save cost, and keeps
everything else. Only a deployment whose catalog definition supports it can
stop, and `anvil catalog show` says `can stop yes` for those. Anvil refuses,
saying why, for a service with no deployment, a deployment that can't stop,
and an archived service. `anvil service get` and `anvil service list` show
the deployment as stopped once the stop has been applied.

A stopped deployment stays stopped through `anvil service deploy` with new
options, `anvil service plan` and `anvil service migrate`. Undeploying is
the destructive action: it removes a stopped deployment as it removes a
running one, and a later deploy starts running. Stopping a stopped
deployment, or starting a running one, changes nothing, and repeating the
command after a failure retries it. Restoring an archived service brings its
deployment back stopped if it was stopped.

## Add a database

An **add-on** is extra infrastructure on a platform-managed deployment, such
as a PostgreSQL database. Every service that attaches the add-on shares one
instance (per binding) and gets a tenant of its own on it.

```
anvil addon list                           # add-ons, their shared instances and tenants
anvil service addon add postgres orders
anvil service addon remove postgres orders # keeps its data for 30 days
```

The first service to attach an add-on waits for the instance, which can take
several minutes. A service with an add-on can't be archived. Remove the add-on
first, or delete the service, which names the data that is lost.

### Remove an add-on

`anvil service addon remove` takes away the service's access to the add-on, but
doesn't delete its data right away. Anvil keeps the data for 30 days, unless
[the server is configured](server.md#configuration-reference) otherwise. This
is called **kept data**, and `anvil service get` shows it with the date it will
be deleted.

**To get the data back,** attach the add-on again before that date. Any
developer can do it:

```
anvil service addon add postgres orders
```

The add-on comes back with its data and the options it had. The service must be
deployed on the same binding as before. On another binding the add-on starts
empty, with a warning, and the kept data is still deleted on its date.

**After that date** Anvil deletes the data, which can't be undone. The deletion
shows in `anvil operation list` as `purge-kept-data`, requested by `anvil`. If
it fails, `anvil service get` shows the error and Anvil tries again a day later.

**To delete it sooner,** run `anvil service addon purge postgres orders`. If you
are a developer, this needs [an admin's
approval](#deleting-data-takes-an-admin).

**If removing the add-on fails,** `anvil service get` shows the removal as
unfinished, with the command to repeat. Anvil never deletes the data of an
unfinished removal.

The shared instance is deleted once no service has a tenant or kept data on it.
If the catalog doesn't say which of an add-on's resources hold data, nothing is
kept and the whole tenant is deleted at once.

## Look at what you have

```
anvil service list
anvil service get orders       # the service, its deployment, its URL or address, options and binding
anvil operation get <id>       # one change: who asked, its state, and its error
anvil version                  # client and server versions
anvil catalog show             # the deployments and add-ons you can choose, and their options
```

The ADDRESS column of `anvil service list` shows where each service is
reached: its URL, or an address that isn't one. A stopped deployment shows
`(stopped)` after its name in the DEPLOYMENT column.

The OUTDATED column of `anvil service list` says what a service's next apply
would pick up that it hasn't had yet: `catalog` means it was last applied with
a different catalog revision than the server runs, as after the platform team
moves to a new catalog tag, `settings` means it was last applied with other
settings than the server has, as after the operator changes them, `binding`
means a deployment is behind its binding's latest revision, and `-` means
nothing. A service can be marked with more than one, comma-separated. Any
request for the service applies it, including a repeated `anvil service create`
that changes nothing, so a service marked `catalog` or `settings` can change
when you run one. `anvil service get` says what it is behind on. Archived
services and services never applied aren't marked.

`anvil service migrate -all` brings every marked service up to date. It lists
each one with what it is behind on and its plan, refuses to go on if a plan
replaces or destroys a stateful resource (pass `-allow-replace` to accept
losing its data), and asks you to type the number of services. The server
applies them as workers are free, and the command reports each one and exits
non-zero if any failed. `anvil service migrate NAME` does the same for one.
It is for the platform team.

The server applies only the plan you confirmed. If something it was planned
with changed first, it refuses and you run the command again
([Migrating](api.md#migrating)).

`service get` also shows the service's latest failed operation, if it has
one.

## Preview a change

```
anvil service plan orders                  # what the next apply would change
anvil service plan -migrate orders         # what migrating to the binding's latest revision would change
anvil service plan -json orders            # every resource change, for scripts
```

`service plan` runs Terraform's plan for the service as the server would
apply it now, with the server's current catalog and settings and the binding
revisions the service records, and changes nothing. Use it before the next
apply of a service marked `catalog` in `service list`, to see what a new
catalog revision does to it, or to see what an option change replaces.

It prints how many resources would be added, changed, replaced and destroyed,
the resources behind those counts, and the stateful resources, those that
hold data such as a database, that would be replaced or destroyed. The data in
those is lost:

```
Plan for orders (catalog v0.4.0, gcp binding r2):
  2 to add, 1 to change, 1 to replace, 0 to destroy
  ~   module.cloud_gcp.google_cloud_run_v2_service.this
  -/+ module.cloud_gcp.google_artifact_registry_repository.images
Stateful resources replaced or destroyed: none
```

The mark before each resource says what would happen to it:

| Mark | What the apply does |
| --- | --- |
| `+` | Creates the resource |
| `~` | Changes it in place |
| `-/+` | Replaces it: deletes it and creates a new one |
| `-` | Deletes it |
| `.` | Forgets it: Anvil stops managing the resource and leaves it as it is |
| `./+` | Creates a new one and forgets the old one |

Forgetting a resource never deletes it or its data. For example, a catalog
can add a file to an imported repository once and then forget it, so the file
is yours to change. The summary counts forgotten resources only when there
are some:

```
  0 to add, 0 to change, 0 to replace, 0 to destroy, 1 to forget (no longer managed, left as is)
  .   module.service_repository.github_repository_file.added[".golangci.yml"]
```

A resource marked `./+` counts as one to add and one to forget.

With nothing to change it says so. The plan waits behind the service's other
work, shows in `anvil operation list` as kind `plan`, and records nothing on
the service. A failed plan isn't retried: run it again. A service that is
archived, or hasn't been applied yet, can't be planned. Developers and admins
can run it; viewers can't, because it runs Terraform with the server's
credentials.

## See what changed

```
anvil operation list -service=orders     # a service's change log, newest first
anvil operation list                     # every service's
anvil operation list -state=failed -limit=5
anvil operation list -kind=archive -json
```

Every change to a service is an operation, kept as its change log. The list
shows each one's ID, kind (`create`, `import`, `update`, `restore`, `deploy`,
`undeploy`, `stop`, `start`, `migrate`, `archive`, `delete`, `attach-addon`,
`detach-addon`, `plan` or `purge-kept-data`), service, state, who asked, when,
and the first line of its error. It shows the 20 newest; `-limit` shows more. A
finished operation is kept for 90 days by default (`operations.retention` in
[the server's configuration](server.md#configuration-reference)), and a
service's most recent operation is kept however old. The operations of a
service deleted for good are not listed, and operations from before Anvil
recorded kinds show `-` as their kind. `anvil operation get ID` shows one in
full.

## Archive, restore and delete

```
anvil service archive orders    # keeps the repository and the record
anvil service restore orders    # brings it back
anvil service delete orders     # deletes the repository and what Anvil made
```

Archive and delete ask you to type the service name first, after listing what
will happen and which resources hold data that is lost. Deleting takes the
admin role. So does archiving a service whose deployment holds data, though a
developer can [ask for approval](#deleting-data-takes-an-admin). An archive
doesn't change when [kept data](#remove-an-add-on) is deleted, and a delete
deletes it at once. Restoring takes no options and recreates the deployment
the service had. `anvil service create` refuses an archived service and points
to `anvil service restore`. Archiving an archived service, or restoring one
that isn't archived, changes nothing. What each one removes is in
[Archiving and deleting](how-it-works.md#archiving-and-deleting).

## Deleting data takes an admin

Some commands delete data for good but keep the service. They take the admin
role:

- `anvil service undeploy`, when the deployment holds data
- `anvil service archive`, when the deployment holds data
- `anvil service addon purge`, which deletes an add-on's kept data before its
  date

If you are a developer, you can still run them. The command shows what would be
deleted and asks for the service name, as for an admin. It changes nothing, and
gives you the ID of an **approval request**:

```
$ anvil service undeploy orders
...
Error: undeploying orders deletes data for good, which takes the admin role (members of the anvil-admins group). Nothing was changed. An admin can approve it as request apr_0193... with "anvil approval approve apr_0193...". Follow it with "anvil approval get apr_0193..."
```

Anvil doesn't notify anyone, so send the ID to an admin. Then follow the
request, or withdraw it if you no longer need it:

```
anvil approval list                    # your requests
anvil approval get apr_0193...         # its state, and the reason if it was denied
anvil approval withdraw apr_0193...
```

An admin lists everyone's pending requests and answers them. `approve` shows
what will be deleted, asks for the service name, and runs what was asked for:

```
anvil approval list
anvil approval approve apr_0193...
anvil approval deny -reason="still in use" apr_0193...
```

- **Asking again** gives you the same request while it is pending.
- **If what it would delete changes** before an admin approves, for example
  because someone updated the service, the request becomes `outdated` and
  deletes nothing. Run the command again if you still need it.
- **If nobody answers** within 30 days, the request expires. A request to purge
  kept data expires on the data's date if that comes first, because Anvil
  deletes the data then anyway.
- **If an approved command fails,** any developer can repeat it without a new
  approval.
- **In scripts,** a refused command exits 1. With `-json` it prints the refusal,
  with the request under `approval`.

The full rules are in
[How Anvil works](how-it-works.md#deleting-data-takes-an-admin).

## For platform engineers

Operators manage **cloud bindings**, which say where a deployment lands
for every service, such as the shared GCP project. `anvil catalog show
-details` lists the attributes each deployment's binding carries, the
components each definition is built from, and the deployments the server
doesn't offer, with the reason. Changing bindings, and migrating
services, takes the admin role:

```
anvil binding create -deployment=gcp -set project_id=example-services -set workload_identity_provider=projects/.../providers/laratechs gcp-shared
anvil binding update -set region=europe-west1 gcp-shared   # a new revision; existing deployments keep theirs
anvil binding list
anvil binding get -revision=1 gcp-shared
anvil binding delete gcp-shared                            # refused while a deployment or kept data uses any revision
anvil service list                                         # the BINDING column marks services behind their binding
anvil service plan -migrate orders                         # preview that move first
anvil service migrate orders                               # move one service to the binding's latest revision
anvil service migrate -all                                 # every outdated service: plans first, then asks
```

To stop a change that is retrying a temporary failure, such as a rate limit
that isn't going away, cancel its operation. It fails with its last error, and
repeating the request tries again:

```
anvil operation list -state=retrying     # the operations waiting to retry
anvil operation cancel op_0193a8f2c1d04e7f9a1b2c3d4e5f6a7b
```

To back up everything the server stores, save a snapshot; to go back to one,
restore it. A snapshot file holds binding values and add-on outputs, so it is a
secret: `save` writes it with mode 0600 and won't overwrite a file.

```
anvil cluster snapshot save anvil-2026-12-06.snapshot
anvil cluster snapshot restore anvil-2026-12-06.snapshot          # asks you to type the server's address
anvil cluster snapshot restore -yes -force anvil-2026-12-06.snapshot
```

`restore` replaces every record, so records made since the save are lost. It
refuses while an operation is unfinished unless you pass `-force`, and a file
that isn't a snapshot, or comes from a newer Anvil, is refused without changing
anything. A restore doesn't touch Terraform state; see
[Backup and restore](server.md#backup-and-restore).

To see what a catalog would build without a server, render it:

```
anvil catalog render -catalog ../anvil-catalog -cloud=gcp -bindings b.json orders ./out
anvil catalog render -catalog ../anvil-catalog -cloud=gcp -bindings b.json -option template=python orders ./out   # as a requester's choice renders
```

`-option` takes the options a requester could choose, for the service or
the deployments in `-cloud`, and checks them as the server does.

Setting these up is covered in [Running the server](server.md).

## Conventions

- Flags take one dash or two (`-deploy` or `--deploy`) and go before or after
  the arguments, in any order. `--` ends the flags, so whatever follows it
  is an argument.
- `-help` works anywhere in a command, and `anvil help service create`
  prints the same as `anvil service create -help`.
- A mistyped command or flag gets the closest match, if one is close, and
  the command that lists the rest. The suggestion is never run for you.
- A command's help starts with what it does and up to three examples, then
  what you can choose and what to watch out for. This page and
  [How Anvil works](how-it-works.md) explain the rest.
- Commands that talk to the server need you signed in (`anvil login`), so
  their help doesn't repeat it. If you aren't, the command says so.
- The options many commands share, such as `-server`, `-json`, `-wait` and
  `-timeout`, take one line in each command's help. `anvil login -help`
  explains `-server` and `-tls-skip-verify` in full.
- `-json` prints the response as JSON for scripts. It also silences the
  progress output.
- Following HashiCorp CLI conventions, help you ask for exits `0`, help
  printed because a command was incomplete exits `127`, and errors exit `1`.

## Terminal status

While a change runs on an interactive terminal, the CLI also reports its
state with the [Program Status Protocol (OSC 7501)](https://www.superlogical.com/rex/docs/build/program-status),
so a terminal that supports it can show, in another tab, that the change is
working, waiting for you to confirm a delete, done, or failed. Terminals that
don't support it ignore the sequence. Nothing is reported with `-json`, when
stderr isn't a terminal, or for commands that only read.
