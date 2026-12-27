# Wintersys Agile Deployment Toolkit - PostgreSQL Host-Based Authentication
# TYPE  DATABASE        USER            ADDRESS                 METHOD

# Local Unix socket (peer auth for local postgres admin user)
local   all             postgres                                peer
local   all             all                                     scram-sha-256

# Block remote superuser logins over TCP
host    all             postgres        0.0.0.0/0               reject
host    all             postgres        ::/0                    reject

# Loopback TCP connections
host    all             all             127.0.0.1/32            scram-sha-256
host    all             all             ::1/128                 scram-sha-256

# Private VPC / RFC1918 application subnets
host    all             all             10.0.0.0/8              scram-sha-256
host    all             all             172.16.0.0/12           scram-sha-256
host    all             all             192.168.0.0/16          scram-sha-256

