# frozen_string_literal: true

require 'spec_helper'

describe 'redis::sentinel' do
  on_supported_os.each do |os, os_facts|
    context "on #{os}" do
      let(:facts) { os_facts }
      let(:redis) do
        case facts['os']['family']
        when 'RedHat'
          (facts['os']['release']['major'].to_i > 9) ? 'valkey' : 'redis'
        else
          'redis'
        end
      end
      let(:config_file_orig) do
        case facts['os']['family']
        when 'Archlinux', 'Debian', 'Suse'
          "/etc/#{redis}/#{redis}-sentinel.conf.puppet"
        when 'FreeBSD'
          '/usr/local/etc/sentinel.conf.puppet'
        when 'RedHat'
          if facts['os']['release']['major'].to_i > 8
            "/etc/#{redis}/sentinel.conf.puppet"
          else
            "/etc/#{redis}-sentinel.conf.puppet"
          end
        end
      end

      let(:pidfile) do
        case facts['os']['family']
        when 'Debian'
          case facts['os']['name']
          when 'Ubuntu'
            "/var/run/sentinel/#{redis}-sentinel.pid"
          else
            "/run/sentinel/#{redis}-sentinel.pid"
          end
        when 'FreeBSD'
          '/var/run/redis/sentinel.pid'
        else
          "/var/run/#{redis}/#{redis}-sentinel.pid"
        end
      end

      let(:sentinel_service_name) do
        case facts['os']['family']
        when 'FreeBSD'
          'sentinel'
        else
          "#{redis}-sentinel"
        end
      end

      let(:redis_package_name) do
        case facts['os']['family']
        when 'Debian'
          "#{redis}-server"
        else
          redis
        end
      end

      let(:sentinel_package_name) do
        case facts['os']['family']
        when 'Debian'
          "#{redis}-sentinel"
        else
          redis
        end
      end
      let(:sentinel_log_file) do
        case facts['os']['family']
        when 'Debian'
          "/var/log/#{redis}/#{redis}-sentinel.log"
        else
          "/var/log/#{redis}/sentinel.log"
        end
      end

      describe 'without parameters' do
        let(:expected_content) do
          <<~CONFIG
            port 26379
            dir #{(facts['os']['family'] == 'Debian') ? '/var/lib/redis' : '/tmp'}
            daemonize #{(facts['os']['family'] == 'RedHat') ? 'no' : 'yes'}
            supervised auto
            pidfile #{pidfile}
            protected-mode yes

            sentinel monitor mymaster 127.0.0.1 6379 2
            sentinel down-after-milliseconds mymaster 30000
            sentinel parallel-syncs mymaster 1
            sentinel failover-timeout mymaster 180000

            loglevel notice
            logfile #{sentinel_log_file}
          CONFIG
        end

        it { is_expected.to create_class('redis::sentinel') }

        it {
          is_expected.to contain_file(config_file_orig)
            .with_ensure('file')
            .with_mode('0640')
            .with_owner(redis)
            .with_content(expected_content)
        }

        it {
          is_expected.to contain_service(sentinel_service_name)
            .with_ensure('running')
            .with_enable('true')
        }

        it 'copies the config file read by the rc script', if: os_facts['os']['family'] == 'FreeBSD' do
          is_expected.to contain_exec('cp -p /usr/local/etc/sentinel.conf.puppet /usr/local/etc/sentinel.conf')
            .that_notifies('Service[sentinel]')
        end

        it { is_expected.to contain_package(sentinel_package_name).with_ensure('installed') }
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

      describe 'without sentinel_id' do
        it {
          is_expected.to contain_file(config_file_orig)
            .without_content(%r{^sentinel myid })
        }
      end

      describe 'with sentinel_id' do
        let(:params) do
          {
            sentinel_id: 'aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789abcd',
          }
        end

        it { is_expected.to compile.with_all_deps }

        it {
          is_expected.to contain_file(config_file_orig)
            .with_content(%r{^sentinel myid aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789abcd$})
        }
      end

      describe 'with sentinel_id that has the wrong length' do
        let(:params) do
          {
            sentinel_id: 'tooshort',
          }
        end

        it { is_expected.to compile.and_raise_error(%r{sentinel_id}) }
      end

      describe 'with custom parameters' do
        let(:pre_condition) do
          <<-PUPPET
          class { 'redis':
            package_ensure => 'latest',
          }
          PUPPET
        end

        let(:params) do
          {
            sentinel_tls_port: 26_380,
            auth_pass: 'password',
            auth_user: 'username',
            sentinel_bind: '192.0.2.10',
            protected_mode: false,
            master_name: 'cow',
            down_after: 6000,
            working_dir: '/tmp/redis',
            log_file: '/tmp/barn-sentinel.log',
            failover_timeout: 28_000,
            notification_script: '/path/to/bar.sh',
            client_reconfig_script: '/path/to/foo.sh',
            package_ensure: 'latest',
            sentinel_announce_hostnames: 'yes',
            sentinel_resolve_hostnames: 'yes',
            sentinel_announce_ip: 'myhostnameOrIP',
            sentinel_announce_port: 1234,
            tls_cert_file: '/etc/pki/cert.pem',
            tls_key_file: '/etc/pki/privkey.pem',
            tls_key_file_pass: '_VALUE_',
            tls_ca_cert_file: '/etc/pki/cacert.pem',
            tls_ca_cert_dir: '/etc/pki/cacerts',
            tls_auth_clients: 'yes',
            tls_replication: true,
            sentinel_auth_user: 'default',
            sentinel_auth_pass: '4321',
          }
        end

        let(:expected_content) do
          <<~CONFIG
            bind 192.0.2.10
            port 26379
            tls-port 26380
            dir /tmp/redis
            daemonize #{(facts['os']['family'] == 'RedHat') ? 'no' : 'yes'}
            supervised auto
            pidfile #{pidfile}
            protected-mode no

            sentinel sentinel-user default
            sentinel sentinel-pass 4321

            sentinel announce-hostnames yes
            sentinel announce-ip myhostnameOrIP
            sentinel announce-port 1234
            sentinel resolve-hostnames yes
            sentinel monitor cow 127.0.0.1 6379 2
            sentinel down-after-milliseconds cow 6000
            sentinel parallel-syncs cow 1
            sentinel failover-timeout cow 28000
            sentinel auth-user cow username
            sentinel auth-pass cow password
            sentinel notification-script cow /path/to/bar.sh
            sentinel client-reconfig-script cow /path/to/foo.sh

            tls-cert-file /etc/pki/cert.pem
            tls-key-file /etc/pki/privkey.pem
            tls-key-file-pass _VALUE_
            tls-ca-cert-file /etc/pki/cacert.pem
            tls-ca-cert-dir /etc/pki/cacerts
            tls-auth-clients yes
            tls-replication yes

            loglevel notice
            logfile /tmp/barn-sentinel.log
          CONFIG
        end

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_class('redis::sentinel') }
        it { is_expected.to contain_file(config_file_orig).with_content(expected_content) }

        it { is_expected.to contain_package(sentinel_package_name).with_ensure('latest') }
      end

      describe 'with Sensitive passwords' do
        let(:params) do
          {
            auth_pass: sensitive('password'),
            requirepass: sensitive('secret'),
            sentinel_auth_pass: sensitive('4321'),
          }
        end

        it { is_expected.to compile.with_all_deps }

        it do
          is_expected.to contain_file(config_file_orig)
            .with_content(sensitive(%r{^sentinel auth-pass mymaster password$}))
            .with_content(sensitive(%r{^requirepass secret$}))
            .with_content(sensitive(%r{^sentinel sentinel-pass 4321$}))
        end
      end

      describe 'with multiple masters' do
        let(:params) do
          {
            auth_pass: 'password',
            quorum: 3,
            masters: {
              'cache' => { 'redis_host' => '10.0.0.1' },
              'session' => {
                'redis_host' => '10.0.0.2',
                'redis_port' => 6380,
                'quorum' => 2,
                'down_after' => 5000,
                'parallel_sync' => 2,
                'failover_timeout' => 60_000,
                'auth_user' => 'replica',
                'auth_pass' => sensitive('secret'),
                'notification_script' => '/path/to/notify.sh',
                'client_reconfig_script' => '/path/to/reconfig.sh',
              },
            },
          }
        end

        let(:expected_content) do
          <<~CONFIG
            sentinel monitor cache 10.0.0.1 6379 3
            sentinel down-after-milliseconds cache 30000
            sentinel parallel-syncs cache 1
            sentinel failover-timeout cache 180000
            sentinel auth-pass cache password
            sentinel monitor session 10.0.0.2 6380 2
            sentinel down-after-milliseconds session 5000
            sentinel parallel-syncs session 2
            sentinel failover-timeout session 60000
            sentinel auth-user session replica
            sentinel auth-pass session secret
            sentinel notification-script session /path/to/notify.sh
            sentinel client-reconfig-script session /path/to/reconfig.sh
          CONFIG
        end

        it { is_expected.to compile.with_all_deps }

        it do
          is_expected.to contain_file(config_file_orig)
            .with_content(sensitive(%r{^#{Regexp.escape(expected_content)}}))
        end
      end

      describe 'with array sentinel bind' do
        let(:params) do
          {
            auth_pass: 'password',
            sentinel_bind: ['192.0.2.10', '192.168.1.1'],
            master_name: 'cow',
            down_after: 6000,
            working_dir: '/tmp/redis',
            log_file: '/tmp/barn-sentinel.log',
            failover_timeout: 28_000,
            notification_script: '/path/to/bar.sh',
            client_reconfig_script: '/path/to/foo.sh',
          }
        end

        let(:expected_content) do
          <<~CONFIG
            bind 192.0.2.10 192.168.1.1
            port 26379
            dir /tmp/redis
            daemonize #{(facts['os']['family'] == 'RedHat') ? 'no' : 'yes'}
            supervised auto
            pidfile #{pidfile}
            protected-mode yes

            sentinel monitor cow 127.0.0.1 6379 2
            sentinel down-after-milliseconds cow 6000
            sentinel parallel-syncs cow 1
            sentinel failover-timeout cow 28000
            sentinel auth-pass cow password
            sentinel notification-script cow /path/to/bar.sh
            sentinel client-reconfig-script cow /path/to/foo.sh

            loglevel notice
            logfile /tmp/barn-sentinel.log
          CONFIG
        end

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_class('redis::sentinel') }
        it { is_expected.to contain_file(config_file_orig).with_content(expected_content) }
      end

      describe 'with package_ensure different from redis::package_ensure' do
        let(:pre_condition) do
          <<-PUPPET
          class { 'redis':
            package_ensure => 'installed',
          }
          PUPPET
        end

        let(:params) do
          {
            package_ensure: 'latest',
          }
        end

        let(:package_ensure) do
          if facts['os']['family'] == 'Debian'
            'latest'
          else
            'installed'
          end
        end

        it { is_expected.to contain_package(sentinel_package_name).with_ensure(package_ensure) }
      end
    end
  end
end
