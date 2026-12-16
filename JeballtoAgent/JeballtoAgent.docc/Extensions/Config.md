# ``Config``

## Overview

`Config` holds the runtime configuration for the agent. At startup, ``loadForStartup(from:defaults:)`` reads
`~/Library/Application Support/Jeballto/config.json` or uses defaults if the file is absent. It checks the
configured VM database, image index, and their `.bak` files before the agent accesses the Keychain, saves the
configuration, or runs store recovery. An unversioned config with `api.token` or `api.enableHTTPS`, or a database,
index, or backup with `version: 1`, causes startup to stop and report the incompatible file.
If a store file cannot be read or its version cannot be decoded, startup stops before recovery.

The agent saves config with a top-level integer `version` of `1` and permissions `0o600` (owner read/write only).
The Bearer token is stored in the macOS Keychain. OCI registry credentials use a separate Jeballto Keychain service.
Release builds require the data protection Keychain and a provisioning profile that authorizes the application
identifier and the expanded `keychain-access-groups` entry in `JeballtoAgent.entitlements`. Debug builds without
the required access group use the login Keychain.

In the data protection Keychain, the API token and registry credentials use `AfterFirstUnlockThisDeviceOnly`.
After a Mac reboot, those items become accessible at the first unlock and stay accessible when the screen locks
again. The agent preserves an existing valid token when it updates the token’s accessibility.

**Start at Login** registers Jeballto as a macOS login item. During startup, Jeballto waits for its API token
before saving configuration and starting the REST API. If the Keychain reports temporary unavailability,
the menu shows **Waiting for Keychain...** and the agent retries every five seconds. Once the token is
available, the agent rereads the configuration before saving it. See <doc:OperatingTheAgent> for the login item setting.

Changes made via `PATCH /v1/config` are saved to the active config path atomically using `Config.save(to:)`. Logging
and image settings apply at runtime. Networking settings are accepted and persisted, then take effect after an agent
restart. A patch must include a supported field with a non-null value, or set `logging.timezone` or
`images.defaultRegistry` to `null` to clear it.

Configuration validation rejects overlapping SSH and VNC ranges and an API port inside either forwarding range.
VM storage, image storage, the database, image index, and log directory must use absolute paths. Managed directories
cannot be the filesystem or home root and cannot overlap. Index files must be distinct and live outside the managed
VM, image, and log directories. Existing paths must have the expected file or directory type. Custom `orasPath` and
`zstdPath` values must name existing executable files. Registry hostnames must be lowercase, use a valid optional
port, and cannot be duplicated in `insecureRegistries`. `images.defaultRegistry` allows otherwise unqualified OCI
references; without it, a registry is required.
Entries in `insecureRegistries` use plain HTTP and do not protect registry credentials or VM image artifacts in
transit.

## Topics

### Loading and Saving

- ``load(from:)``
- ``loadForStartup(from:defaults:)``
- ``save(to:)``
- ``default``
- ``defaultConfigPath()``

### API Server

- ``api``
- ``APIConfig``

### Storage

- ``storage``
- ``StorageConfig``

### Logging

`LoggingConfig` controls the log level, file logging, retention, and timestamp timezone. The `timezone` field accepts any IANA identifier (e.g. `"UTC"`, `"Europe/Warsaw"`). When `nil` (the default), log timestamps use the system timezone. Changes via `PATCH /v1/config` apply to new log entries immediately.
`maxTotalSize` accepts a positive whole number followed by `MB` or `GB`, for example `500MB` or `2GB`. These suffixes
use 1024-based units. Historical files are removed by the retention pass. If the active daily file reaches the
configured budget, it is truncated before the next entry is written so one day's log cannot grow without a bound.

- ``logging``
- ``LoggingConfig``

### Networking

- ``networking``
- ``NetworkingConfig``

### Image Management

- ``images``
- ``ImageConfig``
