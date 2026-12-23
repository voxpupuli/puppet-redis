# Puppet Redis

[![License](https://img.shields.io/github/license/voxpupuli/puppet-redis.svg)](https://github.com/voxpupuli/puppet-redis/blob/master/LICENSE)
[![CI](https://github.com/voxpupuli/puppet-redis/actions/workflows/ci.yml/badge.svg)](https://github.com/voxpupuli/puppet-redis/actions/workflows/ci.yml)
[![Code Coverage](https://coveralls.io/repos/github/voxpupuli/puppet-redis/badge.svg?branch=master)](https://coveralls.io/github/voxpupuli/puppet-redis)
[![Puppet Forge](https://img.shields.io/puppetforge/v/puppet/redis.svg)](https://forge.puppetlabs.com/puppet/redis)
[![Puppet Forge - downloads](https://img.shields.io/puppetforge/dt/puppet/redis.svg)](https://forge.puppetlabs.com/puppet/redis)
[![Puppet Forge - endorsement](https://img.shields.io/puppetforge/e/puppet/redis.svg)](https://forge.puppetlabs.com/puppet/redis)
[![Puppet Forge - scores](https://img.shields.io/puppetforge/f/puppet/redis.svg)](https://forge.puppetlabs.com/puppet/redis)

## Example usage

### Standalone

```puppet
include redis
```

### Master node

```puppet
class { 'redis':
  bind => '10.0.1.1',
}
```

With authentication

```puppet
class { 'redis':
  bind       => '10.0.1.1',
  masterauth => 'secret',
}
```

### Slave node

```puppet
class { 'redis':
  bind    => '10.0.1.2',
  slaveof => '10.0.1.1 6379',
}
```

With authentication

```puppet
class { 'redis':
  bind       => '10.0.1.2',
  slaveof    => '10.0.1.1 6379',
  masterauth => 'secret',
}
```

### Redis 3.0 Clustering

```puppet
class { 'redis':
  bind                 => '10.0.1.2',
  appendonly           => true,
  cluster_enabled      => true,
  cluster_config_file  => 'nodes.conf',
  cluster_node_timeout => 5000,
}
```

### Enforcing the configuration file

By default, the configuration file is copied from a `.puppet` file only when
the template changes, so Sentinel and `CONFIG REWRITE` can update it at
runtime. With `enforce_config`, Puppet manages the configuration file directly
and reverts any local change.

Do not use `enforce_config` on servers monitored by Sentinel. On failover,
Sentinel rewrites the configuration of the servers, and Puppet would revert
the new topology and restart the service. The module cannot detect this,
because Sentinel often runs on other hosts.

To keep runtime changes out of the configuration file, block `CONFIG REWRITE`
with an ACL, or disable `CONFIG` entirely:

```puppet
class { 'redis':
  enforce_config => true,
  acls           => ['user default on nopass ~* &* +@all -config|rewrite'],
}
```

```puppet
class { 'redis':
  enforce_config => true,
  custom_options => { 'rename-command' => 'CONFIG ""' },
}
```

### Multiple instances


```puppet
$listening_ports = [6379,6380,6381,6382]

class { 'redis':
  default_install => false,
  service_enable  => false,
  service_ensure  => 'stopped',
}

$listening_ports.each |$port| {
  $port_string = sprintf('%d',$port)
  redis::instance { $port_string:
    service_enable => true,
    service_ensure => 'running',
    port           => $port,
    bind           => $facts['networking']['ip'],
    dbfilename     => "${port}-dump.rdb",
    appendfilename => "${port}-appendonly.aof",
    appendfsync    => 'always',
    require        => Class['Redis'],
  }
}
```

### Valkey

The module manages either Redis or [Valkey](https://valkey.io/), selected with `redis::provider`.
Valkey is the default on the RHEL 10 family (RHEL, AlmaLinux, Rocky and CentOS Stream 10),
which ship only Valkey. All other platforms default to Redis.

With `valkey`, the package, service, configuration, log, and data paths use
`valkey` in place of `redis` (e.g. `/etc/valkey/valkey.conf`).
Class, define and parameter names are unchanged.

```yaml
redis::provider: 'valkey'
```

### FreeBSD

On FreeBSD, the module uses the rc(8) script of the `databases/redis` or
`databases/valkey` port (`redis::service_provider` is set to `freebsd`).

Without additional instances, the default instance runs from
`/usr/local/etc/redis.conf`. Additional instances run as profiles of the rc
script. Each `redis::instance` is registered as a profile in
`/etc/rc.conf.d/redis/` and its service is controlled with
`service redis <command> <profile>`:

* The profile name is the `service_name` of the instance without the `redis-`
  prefix, i.e. `server-6380` for `redis::instance { '6380': }`. The rc script
  reads the configuration of this profile from
  `/usr/local/etc/redis-server-6380.conf` and its pid from
  `/var/run/redis/server-6380.pid`.
* The rc script does not start the default instance once profiles are
  configured, therefore `default_install` must be `false` when using
  `redis::instance`.
* `redis_enable` and `redis_limits` apply to all profiles. They are set from
  `redis::service_enable` and `redis::ulimit` (if `redis::ulimit_managed` is
  `true`); the per-instance parameters `service_enable`, `ulimit` and
  `ulimit_managed` are not used.
* The directory `/etc/rc.conf.d/redis/` is managed exclusively by this module,
  files not managed by Puppet are removed.

```puppet
class { 'redis':
  default_install => false,
  service_enable  => true,
}

redis::instance { '6380':
  port => 6380,
}
```

When using Valkey (`redis::provider: 'valkey'` in Hiera), all paths and names
above use `valkey` instead of `redis`. The sentinel of the Valkey port differs in name
and paths:

```puppet
class { 'redis::sentinel':
  config_file  => '/usr/local/etc/valkey-sentinel.conf',
  pid_file     => '/var/run/valkey/valkey-sentinel.pid',
  service_name => 'valkeysentinel',
}
```

### Manage repositories

Disabled by default but if you really want the module to manage the required
repositories you can use this snippet:

```puppet
class { 'redis':
  manage_repo => true,
}
```

On Ubuntu, you can use a PPA by using the `ppa_repo` parameter:

```puppet
class { 'redis':
  manage_repo => true,
  ppa_repo    => 'ppa:rwky/redis',
}
```

**Warning** note that PPA usage requires [puppetlabs/apt](https://forge.puppet.com/puppetlabs/apt) on Ubuntu distros

On Debian, and on Ubuntu when `ppa_repo` is not set, `manage_repo` configures
the Redis APT repository. It is written in the deb822 format. This requires
[puppetlabs/apt](https://forge.puppet.com/puppetlabs/apt) 9.4.0 or later.

### Redis Sentinel

Optionally install and configuration a redis-sentinel server.

With default settings:

```puppet
include redis::sentinel
```

With adjustments:

```puppet
class { 'redis::sentinel':
  master_name      => 'cow',
  redis_host       => '192.168.1.5',
  failover_timeout => 30000,
}
```

If installation without redis-server is desired, set `manage_redis` parameter to false, i.e
```puppet
class { 'redis::sentinel':
  ...
  manage_redis => false,
  ...
}
```

### Soft dependency

When managing the repo, it needs [puppetlabs/apt](https://forge.puppet.com/puppetlabs/apt).

For administration of sysctl it depends on [herculesteam/augeasproviders_sysctl](https://forge.puppet.com/herculesteam/augeasproviders_sysctl).

With `manage_selinux_port`, it needs [puppet/selinux](https://forge.puppet.com/puppet/selinux).

## `redis::get()` function

This function is used to get data from redis.
You must have the 'redis' gem installed on your puppet master.

Functions are documented in [REFERENCE.md](REFERENCE.md)
