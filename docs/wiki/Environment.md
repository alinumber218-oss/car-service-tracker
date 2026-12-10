# Environment

| Item | Value |
|---|---|
| Computer | MacBook Pro M5 Max (arm64), 48 GB RAM, 2 TB |
| Cluster | Docker Desktop, 1 control plane and 2 workers |
| VM | ali-devops (Ubuntu) |
| GitLab | 19.6, http://ali-devops:8080 |
| Nexus | 3.99, http://ali-devops:8081 |
| Ceph | separate VM, not created yet |

## Memory starting point (estimate, adjust after measuring)

| Part | RAM |
|---|---|
| ali-devops | 16 GB |
| Ceph VM | 8 GB |
| Docker Desktop | 12 GB |
| macOS, Xcode, emulator | 12 GB |

Images must support arm64.
