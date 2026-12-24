# @summary Settings of a master monitored by Redis Sentinel
#
# Settings that are not given default to the matching `redis::sentinel`
# parameters.
type Redis::SentinelMaster = Struct[{
  redis_host                       => Stdlib::Host,
  Optional[redis_port]             => Stdlib::Port,
  Optional[quorum]                 => Integer[1],
  Optional[down_after]             => Integer[1],
  Optional[parallel_sync]          => Integer[0],
  Optional[failover_timeout]       => Integer[1],
  Optional[auth_pass]              => Variant[String[1], Sensitive[String[1]]],
  Optional[auth_user]              => String[1],
  Optional[notification_script]    => Stdlib::Absolutepath,
  Optional[client_reconfig_script] => Stdlib::Absolutepath,
}]
