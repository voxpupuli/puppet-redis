# @summary Provides anything required by the install class, such as package
#   repositories.
# @api private
class redis::preinstall {
  if $redis::redis_apt_repo {
    warning('redis::redis_apt_repo is deprecated and ignored. redis::manage_repo manages the Redis APT repository.')
  }

  if $redis::manage_repo {
    if $facts['os']['name'] == 'Ubuntu' and $redis::ppa_repo {
      contain 'apt'
      apt::ppa { $redis::ppa_repo: }
    } elsif $facts['os']['family'] == 'Debian' {
      include 'apt'

      $_apt_release = $redis::apt_release ? {
        undef   => undef,
        default => [$redis::apt_release],
      }

      apt::setting { 'list-redis':
        ensure        => 'absent',
        notify_update => false,
      }

      file { "${redis::apt_keyring_dir}/${redis::apt_keyring_name}":
        ensure  => file,
        owner   => 'root',
        group   => 'root',
        mode    => '0644',
        source  => $redis::apt_key_source,
        require => File['keyrings'],
        before  => Apt::Source['redis'],
      }

      apt::source { 'redis':
        source_format => 'sources',
        location      => [$redis::apt_location],
        release       => $_apt_release,
        repos         => [$redis::apt_repos],
        keyring       => "${redis::apt_keyring_dir}/${redis::apt_keyring_name}",
      }
    }
  }
}
