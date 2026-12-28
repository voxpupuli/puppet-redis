# frozen_string_literal: true

require 'spec_helper'

describe 'redis' do
  def redis
    case facts['os']['family']
    when 'RedHat'
      (facts['os']['release']['major'].to_i > 9) ? 'valkey' : 'redis'
    else
      'redis'
    end
  end

  def package_name
    case facts['os']['family']
    when 'Debian'
      "#{redis}-server"
    else
      redis
    end
  end

  def service_name
    package_name
  end

  def config_dir
    case facts['os']['family']
    when 'FreeBSD'
      "/usr/local/etc/#{redis}"
    else
      "/etc/#{redis}"
    end
  end

  def config_file
    case facts['os']['family']
    when 'Archlinux', 'Debian'
      "/etc/#{redis}/#{redis}.conf"
    when 'FreeBSD'
      '/usr/local/etc/redis.conf'
    when 'RedHat'
      if facts['os']['release']['major'].to_i > 8
        "/etc/#{redis}/#{redis}.conf"
      else
        "/etc/#{redis}.conf"
      end
    end
  end

  def config_file_orig
    "#{config_file}.puppet"
  end

  on_supported_os.each do |os, facts|
    context "on #{os}" do
      let(:facts) { facts }

      describe 'without parameters' do
        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_class('redis') }
        it { is_expected.to contain_class('redis::preinstall') }
        it { is_expected.to contain_class('redis::install') }
        it { is_expected.to contain_class('redis::config') }
        it { is_expected.to contain_class('redis::service') }

        it { is_expected.to contain_package(package_name).with_ensure('installed') }

        it do
          is_expected.to contain_file(config_file_orig)
            .with_ensure('file')
            .with_content(%r{logfile /var/log/#{redis}/#{redis}.log})
            .without_content(%r{undef})

          if facts['os']['family'] == 'FreeBSD'
            is_expected.to contain_file(config_file_orig)
              .with_content(%r{dir /var/db/redis})
              .with_content(%r{pidfile /var/run/redis/redis\.pid})
          end
        end

        if facts['os']['family'] == 'FreeBSD'
          it { is_expected.to contain_service(service_name).with_ensure('running').without_enable.that_requires("File[/etc/rc.conf.d/#{redis}/enable]") }

          it do
            is_expected.to contain_file("/etc/rc.conf.d/#{redis}")
              .with_ensure('directory')
              .with_owner('root')
              .with_group('wheel')
              .with_mode('0755')
              .with_recurse(true)
              .with_purge(true)
          end

          it do
            is_expected.to contain_file("/etc/rc.conf.d/#{redis}/enable")
              .with_ensure('file')
              .with_owner('root')
              .with_group('wheel')
              .with_mode('0644')
              .with_content("#{redis}_enable=\"YES\"\n")
          end

          it do
            is_expected.to contain_file("/etc/rc.conf.d/#{redis}/limits")
              .with_ensure('file')
              .with_content("#{redis}_limits=\"-n 65536\"\n")
          end

          it { is_expected.not_to contain_file("/etc/systemd/system/#{service_name}.service.d/limit.conf") }
          it { is_expected.not_to contain_systemd__manage_dropin("#{service_name}-90-limits.conf") }
          it { is_expected.not_to contain_systemd__unit_file("#{service_name}.service") }
        else
          it { is_expected.to contain_service(service_name).with_ensure('running').with_enable('true') }
          it { is_expected.not_to contain_file("/etc/rc.conf.d/#{redis}") }
        end

        describe 'with manage_dnf_module true', if: facts['os']['family'] == 'RedHat' && facts['os']['release']['major'].to_i == 8 do
          let(:pre_condition) do
            <<-PUPPET
            class { 'redis':
              manage_package    => true,
              dnf_module_stream => '6',
            }
            PUPPET
          end

          it { is_expected.to compile.with_all_deps }
          it { is_expected.to contain_package('redis dnf module').with_ensure('6').that_comes_before('Package[redis]') }
          it { is_expected.to contain_package('redis').with_name('redis') }
        end
      end

      context 'with managed_by_cluster_manager true', if: facts['os']['family'] == 'FreeBSD' do
        let(:params) { { managed_by_cluster_manager: true } }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.not_to contain_file("/etc/security/limits.d/#{redis}.conf") }
      end

      context 'with managed_by_cluster_manager true', unless: facts['os']['family'] == 'FreeBSD' do
        let(:params) { { managed_by_cluster_manager: true } }

        it { is_expected.to compile.with_all_deps }

        it do
          is_expected.to contain_file("/etc/security/limits.d/#{redis}.conf").with(
            'ensure' => 'file',
            'owner' => 'root',
            'group' => 'root',
            'mode' => '0644',
            'content' => "#{redis} soft nofile 65536\n#{redis} hard nofile 65536\n",
          )
        end

        context 'when not managing service' do
          let(:params) { super().merge(service_manage: false, notify_service: false) }

          it { is_expected.to compile.with_all_deps }

          it do
            is_expected.to contain_file("/etc/security/limits.d/#{redis}.conf").with(
              'ensure' => 'file',
              'owner' => 'root',
              'group' => 'root',
              'mode' => '0644',
              'content' => "#{redis} soft nofile 65536\n#{redis} hard nofile 65536\n",
            )
          end
        end
      end

      describe 'with parameter ulimit_managed' do
        context 'true' do
          let(:params) { { ulimit: 7777, ulimit_managed: true } }

          it { is_expected.to compile.with_all_deps }

          if facts['os']['family'] == 'FreeBSD'
            it do
              is_expected.to contain_file("/etc/rc.conf.d/#{redis}/limits")
                .with_ensure('file')
                .with_owner('root')
                .with_group('wheel')
                .with_mode('0644')
                .with_content("#{redis}_limits=\"-n 7777\"\n")
            end

            it { is_expected.not_to contain_systemd__manage_dropin("#{service_name}-90-limits.conf") }
          else
            it do
              is_expected.to contain_file("/etc/systemd/system/#{service_name}.service.d/limit.conf")
                .with_ensure('absent')

              is_expected.to contain_systemd__manage_dropin("#{service_name}-90-limits.conf")
                .with_service_entry({ 'LimitNOFILE' => 7777 })
                .with_ensure('present')
                .with_unit("#{service_name}.service")
            end
          end
        end

        context 'false' do
          let(:params) { { ulimit_managed: false } }

          it { is_expected.to compile.with_all_deps }

          it do
            is_expected.not_to contain_systemd__service_limits("#{service_name}.service")
          end

          it { is_expected.not_to contain_file("/etc/rc.conf.d/#{redis}/limits") }
        end
      end

      describe 'with parameter activerehashing' do
        let(:params) do
          {
            activerehashing: true,
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{activerehashing.*yes}) }
      end

      describe 'with parameter aof_load_truncated' do
        let(:params) do
          {
            aof_load_truncated: true,
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{aof-load-truncated.*yes}) }
      end

      describe 'with parameter aof_rewrite_incremental_fsync' do
        let(:params) do
          {
            aof_rewrite_incremental_fsync: true,
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{aof-rewrite-incremental-fsync.*yes}) }
      end

      describe 'with parameter appendfilename' do
        let(:params) do
          {
            appendfilename: '_VALUE_',
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{appendfilename.*_VALUE_}) }
      end

      describe 'with parameter appendfsync' do
        let(:params) do
          {
            appendfsync: 'no',
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{^appendfsync no$}) }
      end

      describe 'with parameter appendonly' do
        let(:params) do
          {
            appendonly: true,
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{appendonly.*yes}) }
      end

      describe 'with parameter auto_aof_rewrite_min_size' do
        let(:params) do
          {
            auto_aof_rewrite_min_size: '_VALUE_',
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{auto-aof-rewrite-min-size.*_VALUE_}) }
      end

      describe 'with parameter auto_aof_rewrite_percentage' do
        let(:params) do
          {
            auto_aof_rewrite_percentage: 75,
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{auto-aof-rewrite-percentage 75}) }
      end

      describe 'parameter bind' do
        context 'by default' do
          it 'binds to localhost' do
            is_expected.to contain_file(config_file_orig).with_content(%r{bind 127\.0\.0\.1$})
          end
        end

        context 'with a single IP address' do
          let(:params) { { bind: '10.0.0.1' } }

          it { is_expected.to contain_file(config_file_orig).with_content(%r{bind 10\.0\.0\.1$}) }
        end

        context 'with array of IP addresses' do
          let(:params) do
            {
              bind: ['127.0.0.1', '::1'],
            }
          end

          it { is_expected.to contain_file(config_file_orig).with_content(%r{bind 127\.0\.0\.1 ::1}) }
        end

        context 'with empty array' do
          let(:params) { { bind: [] } }

          it { is_expected.not_to contain_file(config_file_orig).with_content(%r{^bind}) }
        end
      end

      describe 'with parameter output_buffer_limit_slave' do
        let(:params) do
          {
            output_buffer_limit_slave: '_VALUE_',
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{client-output-buffer-limit slave.*_VALUE_}) }
      end

      describe 'with parameter output_buffer_limit_pubsub' do
        let(:params) do
          {
            output_buffer_limit_pubsub: '_VALUE_',
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{client-output-buffer-limit pubsub.*_VALUE_}) }
      end

      describe 'with parameter: config_dir' do
        let(:params) { { config_dir: '/etc/config_dir' } }

        it { is_expected.to contain_file('/etc/config_dir').with_ensure('directory') }
      end

      describe 'with parameter: config_dir_mode' do
        let(:params) { { config_dir_mode: '0700' } }

        it { is_expected.to contain_file(config_dir).with_mode('0700') }
      end

      describe 'with parameter: log_dir_mode' do
        let(:params) { { log_dir_mode: '0660' } }

        it { is_expected.to contain_file("/var/log/#{redis}").with_mode('0660') }
      end

      describe 'with parameter: config_file_orig' do
        let(:params) { { config_file_orig: '/path/to/orig' } }

        it { is_expected.to contain_file('/path/to/orig') }
      end

      describe 'with parameter: config_file_mode' do
        let(:params) { { config_file_mode: '0600' } }

        it { is_expected.to contain_file(config_file_orig).with_mode('0600') }
      end

      describe 'with parameter: config_group' do
        let(:params) { { config_group: '_VALUE_' } }

        it { is_expected.to contain_file(config_dir).with_group('_VALUE_') }
      end

      describe 'with parameter: config_owner' do
        let(:params) { { config_owner: '_VALUE_' } }

        it { is_expected.to contain_file(config_dir).with_owner('_VALUE_') }
      end

      describe 'with parameter daemonize' do
        let(:params) do
          {
            daemonize: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{daemonize.*yes},
          )
        }
      end

      describe 'with parameter databases' do
        let(:params) do
          {
            databases: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{databases 42},
          )
        }
      end

      describe 'with parameter dbfilename' do
        let(:params) do
          {
            dbfilename: '_VALUE_',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{dbfilename.*_VALUE_},
          )
        }
      end

      describe 'without parameter dbfilename' do
        let(:params) do
          {
            dbfilename: false,
          }
        end

        it { is_expected.to contain_file(config_file_orig).without_content(%r{^dbfilename}) }
      end

      describe 'with parameter hash_max_ziplist_entries' do
        let(:params) do
          {
            hash_max_ziplist_entries: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{hash-max-ziplist-entries 42},
          )
        }
      end

      describe 'with parameter hash_max_ziplist_value' do
        let(:params) do
          {
            hash_max_ziplist_value: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{hash-max-ziplist-value 42},
          )
        }
      end

      # TODO: Only present in 3.0
      describe 'with parameter list_max_ziplist_entries' do
        let(:params) do
          {
            list_max_ziplist_entries: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{list-max-ziplist-entries 42},
          )
        }
      end

      describe 'with parameter list_max_ziplist_value' do
        let(:params) do
          {
            list_max_ziplist_value: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{list-max-ziplist-value 42},
          )
        }
      end

      describe 'with parameter log_dir' do
        let(:params) do
          {
            log_dir: '/var/log/redis',
          }
        end

        it {
          is_expected.to contain_file('/var/log/redis').with(
            'ensure' => 'directory',
          )
        }
      end

      describe 'with parameter log_file' do
        describe 'as absolute path' do
          let(:params) do
            {
              log_file: '/var/log/my-redis/my-redis.log',
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^logfile /var/log/my-redis/my-redis\.log$},
            )
          }
        end

        describe 'as relative path' do
          let(:params) do
            {
              log_dir: '/var/log/my-redis',
              log_file: 'my-redis.log',
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^logfile /var/log/my-redis/my-redis\.log$},
            )
          }
        end

        describe 'as false' do
          let(:params) do
            {
              log_file: false,
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^logfile ""$},
            )
          }
        end
      end

      describe 'with parameter log_level' do
        let(:params) do
          {
            log_level: 'debug',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^loglevel debug$},
          )
        }
      end

      describe 'with parameter: manage_repo' do
        let(:params) { { manage_repo: true } }

        describe 'with ppa' do
          let(:params) { super().merge(ppa_repo: 'ppa:rwky/redis') }

          if facts['os']['name'] == 'Ubuntu'
            it { is_expected.to contain_apt__ppa('ppa:rwky/redis') }
          else
            it { is_expected.not_to contain_apt__ppa('ppa:rwky/redis') }
          end
        end

        describe 'with redis apt repo' do
          if facts['os']['family'] == 'Debian'
            it { is_expected.to contain_apt__setting('list-redis').with_ensure('absent') }

            it do
              is_expected.to contain_file('/etc/apt/keyrings/redis-archive-keyring.asc')
                .with_source('https://packages.redis.io/keys/deb')
                .that_comes_before('Apt::Source[redis]')
            end

            it do
              is_expected.to contain_apt__source('redis')
                .with_source_format('sources')
                .with_keyring('/etc/apt/keyrings/redis-archive-keyring.asc')
            end

            it do
              is_expected.to contain_apt__setting('sources-redis').with_content(
                %r{\A# This file is managed by Puppet\. DO NOT EDIT\.\n# redis\nEnabled: yes\nTypes: deb\nURIs: https://packages\.redis\.io/deb/\nSuites: .+\nComponents: main\nSigned-By: /etc/apt/keyrings/redis-archive-keyring\.asc\n},
              )
            end

            describe 'with a custom keyring name' do
              let(:params) { super().merge(apt_keyring_name: 'custom.asc') }

              it { is_expected.to contain_file('/etc/apt/keyrings/custom.asc').with_source('https://packages.redis.io/keys/deb') }
              it { is_expected.to contain_apt__source('redis').with_keyring('/etc/apt/keyrings/custom.asc') }
            end

            describe 'with a custom keyring directory' do
              let(:params) { super().merge(apt_keyring_dir: '/usr/share/keyrings') }

              it { is_expected.to contain_file('/usr/share/keyrings/redis-archive-keyring.asc').with_source('https://packages.redis.io/keys/deb') }
              it { is_expected.to contain_apt__source('redis').with_keyring('/usr/share/keyrings/redis-archive-keyring.asc') }
            end
          else
            it { is_expected.not_to contain_apt__source('redis') }
          end
        end
      end

      describe 'with parameter unixsocket' do
        describe '/tmp/redis.sock' do
          let(:params) { { unixsocket: '/tmp/redis.sock' } }

          it { is_expected.to contain_file(config_file_orig).with_content(%r{^unixsocket /tmp/redis\.sock$}) }
        end

        describe 'empty string' do
          let(:params) { { unixsocket: '' } }

          it { is_expected.to contain_file(config_file_orig).without_content(%r{^unixsocket }) }
        end
      end

      describe 'with parameter unixsocketperm' do
        describe '777' do
          let(:params) { { unixsocketperm: '777' } }

          it { is_expected.to contain_file(config_file_orig).with_content(%r{^unixsocketperm 777$}) }
        end

        describe 'empty string' do
          let(:params) { { unixsocketperm: '' } }

          it { is_expected.to contain_file(config_file_orig).without_content(%r{^unixsocketperm }) }
        end
      end

      describe 'with parameter masterauth' do
        let(:params) do
          {
            masterauth: '_VALUE_',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{masterauth.*_VALUE_},
          )
        }
      end

      describe 'with parameter masteruser' do
        let(:params) do
          {
            masteruser: '_VALUE_',
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{^masteruser _VALUE_$}) }
      end

      describe 'with parameter maxclients' do
        let(:params) do
          {
            maxclients: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^maxclients 42$},
          )
        }
      end

      describe 'with parameter maxmemory' do
        let(:params) do
          {
            maxmemory: '_VALUE_',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{maxmemory.*_VALUE_},
          )
        }
      end

      describe 'with parameter maxmemory_policy' do
        let(:params) do
          {
            maxmemory_policy: 'noeviction',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{maxmemory-policy.*noeviction},
          )
        }
      end

      describe 'with parameter maxmemory_samples' do
        let(:params) do
          {
            maxmemory_samples: 9,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{maxmemory-samples.*9},
          )
        }
      end

      describe 'with parameter min_slaves_max_lag' do
        let(:params) do
          {
            min_slaves_max_lag: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^min-slaves-max-lag 42$},
          )
        }
      end

      describe 'with parameter min_slaves_to_write' do
        let(:params) do
          {
            min_slaves_to_write: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^min-slaves-to-write 42$},
          )
        }
      end

      describe 'with parameter notify_keyspace_events' do
        let(:params) do
          {
            notify_keyspace_events: '_VALUE_',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{notify-keyspace-events.*_VALUE_},
          )
        }
      end

      describe 'with parameter notify_service' do
        let(:params) do
          {
            notify_service: true,
          }
        end

        it { is_expected.to contain_file(config_file_orig).that_notifies("Service[#{service_name}]") }
      end

      describe 'with parameter enforce_config' do
        let(:params) do
          {
            enforce_config: true,
          }
        end

        it { is_expected.to contain_file(config_file).with_content(%r{^port 6379$}).that_notifies("Service[#{service_name}]") }
        it { is_expected.not_to contain_file(config_file_orig) }
        it { is_expected.not_to contain_exec("copy #{config_file_orig} to #{config_file}") }
      end

      describe 'with parameter no_appendfsync_on_rewrite' do
        let(:params) do
          {
            no_appendfsync_on_rewrite: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{no-appendfsync-on-rewrite.*yes},
          )
        }
      end

      describe 'with parameter: package_ensure' do
        let(:params) { { package_ensure: '_VALUE_' } }

        it {
          is_expected.to contain_package(package_name).with(
            'ensure' => '_VALUE_',
          )
        }
      end

      describe 'with parameter: package_name' do
        let(:params) { { package_name: '_VALUE_' } }

        it { is_expected.to contain_package('_VALUE_') }
      end

      describe 'with parameter pid_file' do
        let(:params) do
          {
            pid_file: '/path/to/redis.pid',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^pidfile /path/to/redis.pid$},
          )
        }
      end

      describe 'with parameter port' do
        let(:params) do
          {
            port: 6666,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^port 6666$},
          )
        }
      end

      describe 'with parameter protected-mode' do
        let(:params) do
          {
            protected_mode: false,
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{^protected-mode no$}) }
      end

      describe 'with parameter hll_sparse_max_bytes' do
        let(:params) do
          {
            hll_sparse_max_bytes: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^hll-sparse-max-bytes 42$},
          )
        }
      end

      describe 'with parameter hz' do
        let(:params) do
          {
            hz: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^hz 42$},
          )
        }
      end

      describe 'with parameter latency_monitor_threshold' do
        let(:params) do
          {
            latency_monitor_threshold: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^latency-monitor-threshold 42$},
          )
        }
      end

      describe 'with parameter latency_tracking' do
        let(:params) do
          {
            latency_tracking: true
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^latency-tracking yes$}
          )
        }
      end

      describe 'with parameter rdbcompression' do
        let(:params) do
          {
            rdbcompression: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{rdbcompression.*yes},
          )
        }
      end

      describe 'with parameter rename_commands' do
        context 'with a single rename' do
          let(:params) do
            {
              rename_commands: { CONFIG: '""' },
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^rename-command CONFIG ""$},
            )
          }
        end

        context 'with multiple renames' do
          let(:params) do
            {
              rename_commands: { CONFIG: '""', RENAME: '""' },
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^rename-command CONFIG ""$},
            )
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^rename-command RENAME ""$},
            )
          }
        end

        context 'with empty hash' do
          let(:params) do
            {
              'rename_commands' => {},
            }
          end

          it { is_expected.not_to contain_file(config_file_orig).with_content(%r{^rename-command}) }
        end
      end

      describe 'with parameter repl_backlog_size' do
        let(:params) do
          {
            repl_backlog_size: '_VALUE_',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{repl-backlog-size.*_VALUE_},
          )
        }
      end

      describe 'with parameter repl_backlog_ttl' do
        let(:params) do
          {
            repl_backlog_ttl: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^repl-backlog-ttl 42$},
          )
        }
      end

      describe 'with parameter repl_diskless_sync' do
        let(:params) do
          {
            repl_diskless_sync: true
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^repl-diskless-sync yes$}
          )
        }
      end

      describe 'with parameter repl_disable_tcp_nodelay' do
        let(:params) do
          {
            repl_disable_tcp_nodelay: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{repl-disable-tcp-nodelay.*yes},
          )
        }
      end

      describe 'with parameter repl_ping_slave_period' do
        let(:params) do
          {
            repl_ping_slave_period: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^repl-ping-slave-period 42},
          )
        }
      end

      describe 'with parameter repl_timeout' do
        let(:params) do
          {
            repl_timeout: 1,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{repl-timeout.*1},
          )
        }
      end

      describe 'with parameter repl_announce_ip' do
        let(:params) do
          {
            repl_announce_ip: 'my.hostname.name.or.ip',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{replica-announce-ip.*my\.hostname\.name\.or\.ip},
          )
        }
      end

      describe 'with parameter repl_announce_port' do
        let(:params) do
          {
            repl_announce_port: 1234,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{replica-announce-port.*1234},
          )
        }
      end

      describe 'with parameter requirepass' do
        let(:params) do
          {
            requirepass: '_VALUE_',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{requirepass.*_VALUE_},
          )
        }
      end

      describe 'with parameter requirepass marked as sensitive' do
        let(:params) do
          {
            requirepass: sensitive('_VALUE_'),
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => sensitive(%r{requirepass.*_VALUE_}),
          )
        }
      end

      describe 'with parameter save_db_to_disk' do
        context 'true' do
          let(:params) do
            {
              save_db_to_disk: true,
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^save},
            )
          }
        end

        context 'false' do
          let(:params) do
            {
              save_db_to_disk: false,
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^save ""$},
            )
          }
        end
      end

      describe 'with parameter save_db_to_disk_interval' do
        context 'with save_db_to_disk true' do
          context 'default' do
            let(:params) do
              {
                save_db_to_disk: true,
              }
            end

            it { is_expected.to contain_file(config_file_orig).with('content' => %r{save 900 1}) }
            it { is_expected.to contain_file(config_file_orig).with('content' => %r{save 300 10}) }

            it {
              is_expected.to contain_file(config_file_orig).with('content' => %r{save 60 10000})
            }
          end

          context 'and with save_db_to_disk_interval' do
            let(:params) do
              {
                save_db_to_disk: true,
                save_db_to_disk_interval: { '900' => '2', '300' => '11', '60' => '10011' },
              }
            end

            it { is_expected.to contain_file(config_file_orig).with('content' => %r{save 900 2}) }
            it { is_expected.to contain_file(config_file_orig).with('content' => %r{save 300 11}) }

            it {
              is_expected.to contain_file(config_file_orig).with('content' => %r{save 60 10011})
            }
          end
        end

        context 'with save_db_to_disk false' do
          let(:params) do
            {
              save_db_to_disk: false,
            }
          end

          it { is_expected.to contain_file(config_file_orig).without('content' => %r{save 900 1}) }
          it { is_expected.to contain_file(config_file_orig).without('content' => %r{save 300 10}) }
          it { is_expected.to contain_file(config_file_orig).without('content' => %r{save 60 10000}) }
        end
      end

      describe 'with parameter: service_manage (set to false)' do
        let(:params) { { service_manage: false } }

        it { is_expected.not_to contain_service(package_name) }
        it { is_expected.not_to contain_file("/etc/rc.conf.d/#{redis}/enable") }
      end

      describe 'with parameter: service_enable' do
        let(:params) { { service_enable: true } }

        if facts['os']['family'] == 'FreeBSD'
          it { is_expected.to contain_service(package_name).without_enable }
          it { is_expected.to contain_file("/etc/rc.conf.d/#{redis}/enable").with_content("#{redis}_enable=\"YES\"\n") }
        else
          it { is_expected.to contain_service(package_name).with_enable(true) }
        end
      end

      describe 'with parameter: service_enable (set to false)', if: facts['os']['family'] == 'FreeBSD' do
        let(:params) { { service_enable: false } }

        it { is_expected.to contain_service(package_name).without_enable }
        it { is_expected.to contain_file("/etc/rc.conf.d/#{redis}/enable").with_content("#{redis}_enable=\"NO\"\n") }
      end

      describe 'with parameter: default_install (set to false)', if: facts['os']['family'] == 'FreeBSD' do
        let(:params) { { default_install: false } }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.not_to contain_service(package_name) }
        it { is_expected.not_to contain_redis__instance('default') }
        it { is_expected.to contain_file("/etc/rc.conf.d/#{redis}/enable").with_content("#{redis}_enable=\"YES\"\n") }
        it { is_expected.to contain_file("/etc/rc.conf.d/#{redis}").with_ensure('directory').with_purge(true) }
      end

      describe 'with parameter: instances', if: facts['os']['family'] == 'FreeBSD' do
        let(:params) do
          {
            default_install: false,
            instances: {
              'app1' => { 'port' => 6380 },
              'app2' => { 'port' => 6381 },
            },
          }
        end

        it { is_expected.to compile.with_all_deps }
        it { is_expected.not_to contain_service(package_name) }

        %w[app1 app2].each do |instance|
          it { is_expected.to contain_file("/etc/rc.conf.d/#{redis}/profile_server-#{instance}").with_content("#{redis}_profiles=\"${#{redis}_profiles} server-#{instance}\"\n") }
          it { is_expected.to contain_service("#{redis}-server-#{instance}").with_start("/usr/sbin/service #{redis} onestart server-#{instance}") }
          it { is_expected.to contain_file("/usr/local/etc/#{redis}-server-#{instance}.conf.puppet").with_content(%r{^pidfile /var/run/#{redis}/server-#{instance}\.pid$}) }
        end
      end

      describe 'with parameter: instances and default_install', if: facts['os']['family'] == 'FreeBSD' do
        let(:params) { { instances: { 'app1' => {} } } }

        it { is_expected.to compile.and_raise_error(%r{additional instances require redis::default_install to be false}) }
      end

      describe 'with parameter: service_ensure' do
        let(:params) { { service_ensure: 'stopped' } }

        it { is_expected.to contain_service(package_name).with_ensure('stopped') }
      end

      describe 'with parameter: service_group' do
        describe 'with defaults' do
          let(:params) { { service_group: '_VALUE_' } }

          it { is_expected.to contain_file("/var/log/#{redis}").with_group('_VALUE_') }
        end

        describe 'with parameter: log_dir_group' do
          let(:params) do
            {
              log_dir_group: 'logdirgroup',
              service_group: '_VALUE_',
            }
          end

          it { is_expected.to contain_file("/var/log/#{redis}").with_group('logdirgroup') }
        end
      end

      describe 'with parameter: service_name' do
        let(:params) { { service_name: '_VALUE_' } }

        it { is_expected.to contain_service('_VALUE_').with_name('_VALUE_') }
      end

      describe 'with parameter: service_user' do
        let(:params) { { service_user: '_VALUE_' } }

        it { is_expected.to contain_file("/var/log/#{redis}").with_owner('_VALUE_') }
      end

      describe 'with parameter set_max_intset_entries' do
        let(:params) do
          {
            set_max_intset_entries: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^set-max-intset-entries 42$},
          )
        }
      end

      describe 'with parameter slave_priority' do
        let(:params) do
          {
            slave_priority: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^slave-priority 42$},
          )
        }
      end

      describe 'with parameter slave_read_only' do
        let(:params) do
          {
            slave_read_only: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{slave-read-only.*yes},
          )
        }
      end

      describe 'with parameter slave_serve_stale_data' do
        let(:params) do
          {
            slave_serve_stale_data: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{slave-serve-stale-data.*yes},
          )
        }
      end

      describe 'with parameter: slaveof' do
        context 'binding to localhost' do
          let(:params) do
            {
              bind: '127.0.0.1',
              slaveof: '_VALUE_',
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^slaveof _VALUE_},
            )
          }
        end

        context 'binding to external ip' do
          let(:params) do
            {
              bind: '10.0.0.1',
              slaveof: '_VALUE_',
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^slaveof _VALUE_},
            )
          }
        end
      end

      describe 'with parameter: replicaof' do
        context 'binding to localhost' do
          let(:params) do
            {
              bind: '127.0.0.1',
              replicaof: '_VALUE_',
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^replicaof _VALUE_},
            )
          }
        end

        context 'binding to external ip' do
          let(:params) do
            {
              bind: '10.0.0.1',
              replicaof: '_VALUE_',
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^replicaof _VALUE_},
            )
          }
        end
      end

      describe 'with parameter slowlog_log_slower_than' do
        context 'set to a value great or equal to zero' do
          let(:params) do
            {
              slowlog_log_slower_than: 42,
            }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^slowlog-log-slower-than 42$},
            )
          }
        end

        context 'set to -1 (disabled)' do
          let(:params) do
            { slowlog_log_slower_than: -1 }
          end

          it {
            is_expected.to contain_file(config_file_orig).with(
              'content' => %r{^slowlog-log-slower-than -1$},
            )
          }
        end
      end

      describe 'with parameter slowlog_max_len' do
        let(:params) do
          {
            slowlog_max_len: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^slowlog-max-len 42$},
          )
        }
      end

      describe 'with parameter stop_writes_on_bgsave_error' do
        let(:params) do
          {
            stop_writes_on_bgsave_error: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{stop-writes-on-bgsave-error.*yes},
          )
        }
      end

      describe 'with parameter syslog_enabled' do
        let(:params) do
          {
            syslog_enabled: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{syslog-enabled yes},
          )
        }
      end

      describe 'with parameter syslog_facility' do
        let(:params) do
          {
            syslog_enabled: true,
            syslog_facility: '_VALUE_',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{syslog-facility.*_VALUE_},
          )
        }
      end

      describe 'with parameter tcp_backlog' do
        let(:params) do
          {
            tcp_backlog: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^tcp-backlog 42$},
          )
        }
      end

      describe 'with parameter tcp_keepalive' do
        let(:params) do
          {
            tcp_keepalive: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^tcp-keepalive 42$},
          )
        }
      end

      describe 'with parameter timeout' do
        let(:params) do
          {
            timeout: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^timeout 42$},
          )
        }
      end

      describe 'with parameter workdir' do
        let(:params) do
          {
            workdir: '/var/workdir',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^dir /var/workdir$},
          )
        }
      end

      describe 'with parameter zset_max_ziplist_entries' do
        let(:params) do
          {
            zset_max_ziplist_entries: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{zset-max-ziplist-entries 42},
          )
        }
      end

      describe 'with parameter zset_max_ziplist_value' do
        let(:params) do
          {
            zset_max_ziplist_value: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{zset-max-ziplist-value 42},
          )
        }
      end

      describe 'with parameter cluster_enabled-false' do
        let(:params) do
          {
            cluster_enabled: false,
          }
        end

        it {
          is_expected.not_to contain_file(config_file_orig).with(
            'content' => %r{cluster-enabled},
          )
        }
      end

      describe 'with parameter cluster_enabled-true' do
        let(:params) do
          {
            cluster_enabled: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{cluster-enabled.*yes},
          )
        }
      end

      describe 'with parameter cluster_config_file' do
        let(:params) do
          {
            cluster_enabled: true,
            cluster_config_file: '_VALUE_',
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{cluster-config-file.*_VALUE_},
          )
        }
      end

      describe 'with parameter cluster_node_timeout' do
        let(:params) do
          {
            cluster_enabled: true,
            cluster_node_timeout: 42,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{cluster-node-timeout 42},
          )
        }
      end

      describe 'with parameter cluster_slave_validity_factor' do
        let(:params) do
          {
            cluster_enabled: true,
            cluster_slave_validity_factor: 1,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{cluster-slave-validity-factor.*1},
          )
        }
      end

      describe 'with parameter cluster_require_full_coverage true' do
        let(:params) do
          {
            cluster_enabled: true,
            cluster_require_full_coverage: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{cluster-require-full-coverage.*yes},
          )
        }
      end

      describe 'with parameter cluster_require_full_coverage false' do
        let(:params) do
          {
            cluster_enabled: true,
            cluster_require_full_coverage: false,
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{cluster-require-full-coverage.*no}) }
      end

      describe 'with parameter cluster_migration_barrier' do
        let(:params) do
          {
            cluster_enabled: true,
            cluster_migration_barrier: 1,
          }
        end

        it { is_expected.to contain_file(config_file_orig).with_content(%r{cluster-migration-barrier.*1}) }
      end

      describe 'with TLS related parameters' do
        let(:params) do
          {
            tls_port: 7777,
            tls_cert_file: '/etc/ssl/certs/dummy.crt',
            tls_key_file: '/etc/ssl/private/dummy.key',
            tls_key_file_pass: '_VALUE_',
            tls_ca_cert_file: '/etc/ssl/certs/ca_bundle.pem',
            tls_ca_cert_dir: '/etc/ssl/some/dir',
            tls_auth_clients: 'no',
            tls_replication: true,
            tls_cluster: true,
            tls_ciphers: 'DEFAULT:!MEDIUM',
            tls_ciphersuites: 'TLS_CHACHA20_POLY1305_SHA256',
            tls_protocols: 'TLSv1.2 TLSv1.3',
            tls_prefer_server_ciphers: true,
          }
        end

        it do
          is_expected.to contain_file(config_file_orig)
            .with_content(%r{^tls-port 7777$})
            .with_content(%r{^tls-cert-file\s*/etc/ssl/certs/dummy\.crt$})
            .with_content(%r{^tls-key-file\s*/etc/ssl/private/dummy\.key$})
            .with_content(%r{^tls-key-file-pass\s*_VALUE_$})
            .with_content(%r{^tls-ca-cert-file\s*/etc/ssl/certs/ca_bundle\.pem$})
            .with_content(%r{^tls-ca-cert-dir\s*/etc/ssl/some/dir$})
            .with_content(%r{^tls-auth-clients\s*no$})
            .with_content(%r{^tls-replication\s*yes$})
            .with_content(%r{^tls-cluster\s*yes$})
            .with_content(%r{^tls-ciphers\s*DEFAULT:!MEDIUM$})
            .with_content(%r{^tls-ciphersuites\s*TLS_CHACHA20_POLY1305_SHA256$})
            .with_content(%r{^tls-protocols\s*"TLSv1\.2\sTLSv1\.3"$})
            .with_content(%r{^tls-prefer-server-ciphers\s*yes$})
        end
      end

      describe 'with TLS key file pass is set sensitive' do
        let(:params) do
          {
            tls_port: 7777,
            tls_key_file_pass: sensitive('_VALUE_'),
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => sensitive(%r{tls-key-file-pass.*_VALUE_}),
          )
        }
      end

      describe 'with parameter manage_service_file', if: facts['os']['family'] == 'FreeBSD' do
        let(:params) do
          {
            manage_service_file: true,
          }
        end

        it { is_expected.to compile.with_all_deps }
        it { is_expected.not_to contain_systemd__unit_file("#{service_name}.service") }
        it { is_expected.to contain_service(service_name).without_enable }
      end

      describe 'with parameter manage_service_file', unless: facts['os']['family'] == 'FreeBSD' do
        let(:params) do
          {
            manage_service_file: true,
          }
        end

        it { is_expected.to contain_systemd__manage_unit("#{service_name}.service").with_mode('0644') }

        it do
          content = <<-END.gsub(%r{^\s+\|}, '')
            |# Deployed with puppet
            |#
            |
            |[Unit]
            |Description=#{redis.capitalize} Advanced key-value store for instance default
            |After=network.target
            |After=network-online.target
            |Wants=network-online.target
            |
            |[Service]
            |RuntimeDirectory=#{redis}
            |RuntimeDirectoryMode=2755
            |Type=notify
            |ExecStart=/usr/bin/#{redis}-server #{config_file} --supervised systemd --daemonize no
            |ExecStop=/usr/bin/#{redis}-cli -p 6379 shutdown
            |Restart=always
            |User=#{redis}
            |Group=#{redis}
            |LimitNOFILE=65536
            |
            |[Install]
            |WantedBy=multi-user.target
          END

          is_expected.to contain_systemd__unit_file("#{service_name}.service").with_content(content)
        end
      end

      describe 'with parameter manage_service_file set to false' do
        let(:params) do
          {
            manage_service_file: false,
          }
        end

        it { is_expected.not_to contain_systemd__unit_file("#{service_name}.service") }
      end

      describe 'with module loading' do
        let(:params) do
          {
            modules: ['/root/nullmodule.so'],
            service_manage: false,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig)
            .with_content(%r{^loadmodule /root/nullmodule.so$})
        }
      end

      describe 'with acls' do
        let(:params) do
          {
            acls: ['user readolny on nopass ~* resetchannels -@all +get'],
          }
        end

        it {
          is_expected.to contain_file(config_file_orig)
            .with_content(%r{^user readolny on nopass ~\* resetchannels -@all \+get$})
        }
      end

      describe 'test io-threads for redis6' do
        let(:params) do
          {
            io_threads: 4,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^io-threads 4$},
          )
        }
      end

      describe 'test io-threads-do-reads for redis6' do
        let(:params) do
          {
            io_threads_do_reads: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^io-threads-do-reads yes$},
          )
        }
      end

      describe 'test dynamic-hz for redis6' do
        let(:params) do
          {
            dynamic_hz: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^dynamic-hz yes$},
          )
        }
      end

      describe 'test activedefrag for redis6' do
        let(:params) do
          {
            activedefrag: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^activedefrag yes$},
          )
        }
      end

      describe 'test jemalloc-bg-thread for redis6' do
        let(:params) do
          {
            jemalloc_bg_thread: true,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^jemalloc-bg-thread yes$},
          )
        }
      end

      describe 'test activedefrag configuration for redis6' do
        let(:params) do
          {
            activedefrag: true,
            active_defrag_ignore_bytes: '200mb',
            active_defrag_threshold_lower: 11,
            active_defrag_threshold_upper: 99,
            active_defrag_cycle_min: 7,
            active_defrag_cycle_max: 23,
            active_defrag_max_scan_fields: 1341,
          }
        end

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^activedefrag yes$},
          )
        }

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^active-defrag-ignore-bytes 200mb$},
          )
        }

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^active-defrag-threshold-lower 11$},
          )
        }

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^active-defrag-threshold-upper 99$},
          )
        }

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^active-defrag-cycle-min 7$},
          )
        }

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^active-defrag-cycle-max 23$},
          )
        }

        it {
          is_expected.to contain_file(config_file_orig).with(
            'content' => %r{^active-defrag-max-scan-fields 1341$},
          )
        }
      end

      describe 'test rdb-save-incremental-fsync enabled' do
        let(:params) do
          {
            rdb_save_incremental_fsync: true,
          }
        end

        it { is_expected.to contain_file(config_file_orig).with('content' => %r{^rdb-save-incremental-fsync yes$}) }
      end

      describe 'test rdb-save-incremental-fsync disabled' do
        let(:params) do
          {
            rdb_save_incremental_fsync: false,
          }
        end

        it { is_expected.to contain_file(config_file_orig).with('content' => %r{^rdb-save-incremental-fsync no$}) }
      end

      describe 'test rdb-save-incremental-fsync default' do
        it { is_expected.to contain_file(config_file_orig).without_content(%r{rdb-save-incremental-fsync}) }
      end

      {
        io_threads_do_reads: {},
        dynamic_hz: {},
        activedefrag: {},
        jemalloc_bg_thread: {},
        cluster_allow_reads_when_down: { cluster_enabled: true },
        cluster_replica_no_failover: { cluster_enabled: true },
      }.each do |param, extra|
        describe "test #{param.to_s.tr('_', '-')} disabled" do
          let(:directive) { param.to_s.tr('_', '-') }
          let(:params) { extra.merge(param => false) }

          it { is_expected.to contain_file(config_file_orig).with_content(%r{^#{directive} no$}) }
        end

        describe "test #{param.to_s.tr('_', '-')} default" do
          let(:directive) { param.to_s.tr('_', '-') }
          let(:params) { extra }

          it { is_expected.to contain_file(config_file_orig).without_content(%r{^#{directive} }) }
        end
      end

      describe 'test systemd service timeouts', unless: facts['os']['family'] == 'FreeBSD' do
        let(:params) do
          {
            manage_service_file: true,
            service_timeout_start: 600,
            service_timeout_stop: 300,
          }
        end

        it { is_expected.to contain_systemd__unit_file("#{service_name}.service").with('content' => %r{^TimeoutStartSec=600$}) }
        it { is_expected.to contain_systemd__unit_file("#{service_name}.service").with('content' => %r{^TimeoutStopSec=300$}) }
      end

      describe 'with parameter service_oom_score_adjust set', unless: facts['os']['family'] == 'FreeBSD' do
        let(:params) do
          {
            manage_service_file: true,
            service_oom_score_adjust: -1000,
          }
        end

        it { is_expected.to contain_systemd__unit_file("#{service_name}.service").with('content' => %r{^OOMScoreAdjust=-1000$}) }
      end

      describe 'with manage_service_file and ulimit_managed false', unless: facts['os']['family'] == 'FreeBSD' do
        let(:params) do
          {
            manage_service_file: true,
            ulimit_managed: false,
          }
        end

        it { is_expected.to contain_systemd__unit_file("#{service_name}.service").without_content(%r{LimitNOFILE}) }
      end

      describe 'with non default ownership' do
        let :params do
          {
            workdir: '/tmp/rediswork',
            workdir_group: 'wdirgroup',
            workdir_owner: 'wdirowner',
            config_group: 'cfggroup',
          }
        end

        it {
          is_expected.to contain_file('/tmp/rediswork').with(
            'ensure' => 'directory',
            'owner' => 'wdirowner',
            'group' => 'wdirgroup',
            'mode' => '0750',
          )
        }

        if facts['os']['family'] == 'Debian'
          it {
            is_expected.to contain_file('/etc/default/redis-server')
              .with(
                'ensure' => 'file',
                'owner' => redis,
                'group' => 'cfggroup',
                'mode' => '0640',
              )
          }
        end
      end

      describe 'overwrite debian directory config' do
        let :params do
          {
            config_owner: 'redis',
            config_group: 'cfggroup',
            config_file_mode: '0333',
            debdefault_group: 'dd_group',
            debdefault_owner: 'dd_owner',
            debdefault_file_mode: '0242',
          }
        end

        if facts['os']['family'] == 'Debian'
          it {
            is_expected.to contain_file('/etc/default/redis-server')
              .with(
                'ensure' => 'file',
                'owner' => 'dd_owner',
                'group' => 'dd_group',
                'mode' => '0242',
              )
          }
        end
      end
    end
  end
end
