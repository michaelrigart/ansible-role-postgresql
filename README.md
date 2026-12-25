Ansible Postgresql Role
=======================

An ansible role for installing and configuring Postgresql client / server

Requirements
------------

- Ansible 14 (ansible-core 2.21)
- Ubuntu 24.04 or Debian 13 on the target

The role needs no extra collections. `--check` works once the role has run. On a host set up by an older
version of the role, install `python3-debian` first.

Role Variables
--------------

| Variable | Default | Meaning |
|---|---|---|
| `postgresql_pgdg_repo` | `true` | set up the apt repository of the PostgreSQL Global Development Group (PGDG) |
| `postgresql_server_install` | `true` | install and configure the server; when `false`, the role leaves the configuration and the service alone |
| `postgresql_client_install` | `true` | install the client |
| `postgresql_pkg_version` | `'18'` | the PostgreSQL version |
| `postgresql_extensions` | `[]` | extension packages to install |
| `postgresql_ext_postgis_pkg_version` | empty | the PostGIS version, for use in `postgresql_extensions` |
| `postgresql_data_directory` | `/var/lib/postgresql/<version>/<cluster name>` | the data directory; set `data_directory` in `postgresql_conf` to the same path |
| `postgresql_admin_user` | `postgres` | the system user that owns the files |
| `postgresql_cluster_name` | `main` | the cluster to configure; it must exist. Beside another cluster, set your own `port` in `postgresql_conf`: the default is 5432, and two clusters on one port do not both start |
| `postgresql_cluster_reset` | `false` | drop the cluster and create it again (see below) |
| `postgresql_locale` | `en_US.UTF-8` | the locale the role generates, for the `lc_*` settings and for a cluster created by a reset. The first cluster, which the package creates, sorts by the system's locale |
| `postgresql_encoding` | `UTF-8` | the encoding of a cluster that is created by a reset |
| `postgresql_conf_directory` | `/etc/postgresql/<version>/<cluster name>` | the configuration directory |
| `postgresql_service_state` | `started` | the state of the `postgresql` service |
| `postgresql_service_enabled` | `true` | start the service at boot |
| `postgresql_conf` | see [`defaults/main.yml`](defaults/main.yml) | everything in `postgresql.conf`; your value replaces the whole dictionary |
| `postgresql_hba_conf` | see [`defaults/main.yml`](defaults/main.yml) | the lines of `pg_hba.conf` |
| `postgresql_additional_confs` | `[]` | extra configuration files: `foo.conf` renders your template `foo.conf.j2` to `conf.d/foo.conf`. Names must end in `.conf`, because PostgreSQL ignores other files. Your own `postgresql_conf` needs `include_dir: "'conf.d'"` to read them |

**`postgresql_cluster_reset: true` deletes all databases in the cluster, on every run.** Use it for one
run and turn it off again. If a run stops after the drop, create the cluster with `pg_createcluster`
before you run the role again.

Example Playbook
----------------

```yaml
- hosts: servers
  become: true
  roles:
    - role: michaelrigart.postgresql
      vars:
        postgresql_pkg_version: '18'
```

Upgrading from an older version of this role
--------------------------------------------

1. **The default PostgreSQL version is 18, it was 9.4.** On a host that already has a cluster of
   another version, set `postgresql_pkg_version` to that version. Without it, the play installs the
   packages of 18 and then fails, and the old cluster keeps running. To move to 18, create or upgrade
   the cluster yourself. Do not leave two clusters on port 5432: only one of them starts, and it is
   not always the same one.
2. **Files in `postgresql_additional_confs` now take effect.** Older versions wrote them as
   `conf.d/<name>.j2`, which PostgreSQL ignores. Check them before you upgrade: an invalid setting
   stops the server at its next restart. The old `.j2` files stay, and are still ignored.
3. The PGDG repository is now `/etc/apt/sources.list.d/pgdg.sources`, over https and with its own key.
   The role removes the entry it used to write. The old key stays in apt's global keyring. If the
   host has its own source for the same PGDG suite with another key (`signed-by`), such as a `pgdg.list`
   from PostgreSQL's install instructions, remove it, or keep it and set `postgresql_pgdg_repo: false`.
   With both, apt refuses all sources.
4. The role generates `postgresql_locale`, and the default `lc_*` settings follow that variable. The
   play fails when the system does not know the locale.
5. `postgresql_cluster_reset` works again, and the default directories follow
   `postgresql_cluster_name`. Remove an empty `postgresql_cluster_name:` from your variables; that was
   the old default.
6. With `postgresql_server_install: false` the role no longer configures a server.

Tests
-----

Install the tools with `pip install -r tests/requirements.txt`. `tests/lint.sh` checks the playbooks and
the role. With Docker running, `tests/run.sh ubuntu:24.04` and `tests/run.sh debian:13` apply the role in
a clean container and check the result.

License
-------

GPLv3

Author Information
------------------

Michaël Rigart <michael@netronix.be>
