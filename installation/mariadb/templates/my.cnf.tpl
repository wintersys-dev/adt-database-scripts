# Wintersys Agile Deployment Toolkit - MariaDB Server Configuration
# Auto-tuned for __TOTAL_MB__ MB RAM / __CPU_CORES__ vCPU

[client]
port                    = __MARIADB_PORT__
socket                  = /run/mysqld/mysqld.sock
default-character-set   = utf8mb4

[mysqld]
user                    = __MARIADB_USER__
pid-file                = /run/mysqld/mysqld.pid
socket                  = /run/mysqld/mysqld.sock
port                    = __MARIADB_PORT__
bind-address            = __MARIADB_BIND_ADDRESS__
basedir                 = __BASEDIR__
datadir                 = __DATADIR__
tmpdir                  = /tmp

# Character Set & Collation
character-set-server    = utf8mb4
collation-server        = utf8mb4_unicode_ci

# Network & Connection Limits (RAM + vCPU auto-scaled)
max_connections         = __MAX_CONNECTIONS__
max_connect_errors      = 100000
thread_cache_size       = __THREAD_CACHE_SIZE__
table_open_cache        = __TABLE_OPEN_CACHE__
table_definition_cache  = __TABLE_DEFINITION_CACHE__
open_files_limit        = __OPEN_FILES_LIMIT__
wait_timeout            = 600
interactive_timeout     = 600
max_allowed_packet      = 64M
skip-name-resolve       = 1

# InnoDB Engine & Buffer Pool (RAM auto-scaled)
default_storage_engine          = InnoDB
innodb_buffer_pool_size         = __INNODB_BUFFER_POOL_MB__M
innodb_log_file_size            = __INNODB_LOG_FILE_MB__M
innodb_log_buffer_size          = 16M
innodb_flush_log_at_trx_commit  = 2
innodb_flush_method             = O_DIRECT
innodb_file_per_table           = 1
innodb_lock_wait_timeout        = 30
innodb_io_capacity              = 400
innodb_io_capacity_max          = 1000

# Temp Tables & Buffers
tmp_table_size          = __TMP_TABLE_MB__M
max_heap_table_size     = __TMP_TABLE_MB__M
join_buffer_size        = 2M
sort_buffer_size        = 2M
read_buffer_size        = 1M
read_rnd_buffer_size    = 2M

# Replication & Galera-Ready Binary Logging
server-id               = __SERVER_ID__
log_bin                 = /var/log/mysql/mariadb-bin
binlog_format           = ROW
expire_logs_days        = 7
max_binlog_size         = 128M
innodb_autoinc_lock_mode = 2

# Logging & Security
log_error               = /var/log/mysql/error.log
slow_query_log          = 1
slow_query_log_file     = /var/log/mysql/slow.log
long_query_time         = 2
local_infile            = 0
symbolic-links          = 0

[mysqldump]
quick
quote-names
max_allowed_packet      = 64M
