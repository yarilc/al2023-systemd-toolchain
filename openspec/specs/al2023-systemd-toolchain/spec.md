# al2023-systemd-toolchain Specification

## Purpose

Provides an Amazon Linux 2023 target that can run systemd and support end-to-end service tests in a sandbox session.

## Requirements

### Requirement: Build an Amazon Linux 2023 systemd image
The project SHALL provide a PowerShell command that builds a versioned image in the sandbox's rootless Windows Podman Machine. The build SHALL use an official Amazon Linux 2023 base pinned by digest and install systemd from the versioned repository that corresponds to that base. The resulting image SHALL start `/sbin/init` by default.

#### Scenario: Build on Windows Podman Machine
- **WHEN** an operator runs the build command against the prepared rootless Podman Machine with access to the base registry and the required Amazon Linux repository
- **THEN** the machine has the versioned image with Amazon Linux 2023 and systemd installed

### Requirement: Generate a recipe for the built image
The build SHALL publish a schema 2 image-only recipe named `al2023-systemd` after a successful build and inspection. The recipe SHALL name the exact local image ID and a versioned `localhost/` reference. The build SHALL write the recipe to an operator-controlled path outside session-writable workspaces.

#### Scenario: Build and generate the recipe
- **WHEN** the image build and inspection succeed
- **THEN** the recipe records the image's full `sha256:` ID and the command shows how to register it with the sandbox wrapper

#### Scenario: Build or inspection fails
- **WHEN** the image build or inspection fails
- **THEN** the command exits nonzero, identifies the failed step and publishes no recipe for that attempt

### Requirement: Register and use the image offline
The recipe SHALL register the local image in the shared toolchain library and check the Amazon Linux 2023 release and systemd installation without network access. The documentation SHALL show registration from PowerShell and how a session discovers the image reference in `/toolchains/toolchains.md`.

#### Scenario: Register for a running session
- **WHEN** an operator registers the recipe on the machine hosting a session that already has a container engine
- **THEN** the offline recipe check succeeds and the session can launch the registered image under the documented local reference without pulling it

### Requirement: Verify systemd in a nested container
The project SHALL provide an offline smoke test that checks systemd as PID 1, observes a boot state of `running` or `degraded`, runs a transient unit and verifies its output in the journal. The test SHALL use the rootless session engine and remove the container it creates.

#### Scenario: Pass the systemd smoke test
- **WHEN** a developer runs the smoke test with the image registered and the session engine eligible for nested systemd
- **THEN** the test confirms boot, unit and journal checks and exits successfully after removing the container

#### Scenario: Fail a systemd smoke test
- **WHEN** the image is missing, the test cannot start the container, or a check fails or exceeds its deadline
- **THEN** the test exits nonzero, identifies the failed step and removes any test container it created
