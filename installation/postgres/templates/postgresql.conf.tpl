# Wintersys Agile Deployment Toolkit - PostgreSQL Server Configuration
# Auto-tuned for __TOTAL_MB__ MB RAM / __CPU_CORES__ vCPU

# Connection & Network Settings
listen_addresses                = '__PG_BIND_ADDRESS__'
port                            = __PG_PORT__
max_connections                 = __MAX_CONNECTIONS__
superuser_reserved_connections  = 3
unix_socket_directories         = '/var/run/postgresql'
tcp_keepalives_idle             = 60
tcp_keepalives_interval         = 10
tcp_keepalives_count            = 6

# Memory & Buffer Sizing (RAM auto-scaled)
shared_buffers                  = __SHARED_BUFFERS_MB__MB
effective_cache_size            = __EFFECTIVE_CACHE_MB__MB
work_mem                        = __WORK_MEM_MB__MB
maintenance_work_mem            = __MAINTENANCE_WORK_MEM_MB__MB
huge_pages                      = try
temp_buffers                    = 16MB

# Write-Ahead Log (WAL) & Checkpoints
wal_level                       = replica
wal_buffers                     = __WAL_BUFFERS_MB__MB
min_wal_size                    = __MIN_WAL_MB__MB
max_wal_size                    = __MAX_WAL_MB__MB
checkpoint_completion_target    = 0.9
synchronous_commit              = on

# Query Planner & Parallelism (vCPU auto-scaled)
random_page_cost                = 1.1
effective_io_concurrency        = 200
default_statistics_target       = 100
max_worker_processes            = __MAX_WORKERS__
max_parallel_workers_per_gather = __MAX_PARALLEL_GATHER__
max_parallel_workers            = __MAX_WORKERS__

# Autovacuum
autovacuum                      = on
autovacuum_max_workers          = 3
autovacuum_naptime              = 30s
autovacuum_vacuum_scale_factor  = 0.1
autovacuum_analyze_scale_factor = 0.05

# Logging & Security
logging_collector               = on
log_directory                   = '/var/log/postgresql'
log_filename                    = 'postgresql-%Y-%m-%d.log'
log_rotation_age                = 1d
log_rotation_size               = 50MB
log_truncate_on_rotation        = on
log_min_duration_statement      = 1000
log_line_prefix                 = '%m [%p] %u@%d '
log_timezone                    = 'UTC'
timezone                        = 'UTC'
password_encryption             = scram-sha-256
ssl                             = off
