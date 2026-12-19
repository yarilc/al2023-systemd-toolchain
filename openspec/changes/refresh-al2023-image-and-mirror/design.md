# Design

## Context

The systemd image and the architecture-matched split CDN profiles currently share a fixed AL2023 release. Operators can install only a mirror through either platform script. See `proposal.md` for the affected input.

## Goals / Non-Goals

**Goals**

- Select and verify an admitted release of the Amazon Linux 2023 image and RPM snapshot.
- Preserve the existing acceptance contracts that the updated input serves.

**Non-Goals**

- Unrelated pin changes or publication outside the existing release procedure.

## Decisions

1. **Admission and evidence.** Use the family update admission policy in `hull-core/docs/propagation.md` before editing the pin. The December 19 availability check is a baseline for review. Record the check time, source publication times, any exclusions, package and advisory findings, and the decision in the owning repository's `docs/validation.md`. Recheck both architectures, the official ECR versioned image and both AWS `mirror.list` endpoints plus `repomd.xml`. The December 17 mirror-list became 36 hours old at about 03:23 UTC on December 19. The December 18 mirror appeared later and requires a matching admitted image before displacing the paired release.
2. **Update scope.** Select the versioned ECR manifest by digest and derive both CDN GUID URLs from the official versioned mirror lists. Keep RPM package-signature verification, the AL2023 blobstore and no-mirror behavior.
3. **Integration and rollout.** Keep the kit version and release-smoke files within the existing release procedure. Verify the changed inputs with the kit's Bash/PowerShell entry points as applicable.

## Risks / Trade-offs

- The mutable `2023` tag and mirror can advance independently → use a verified same-release base and repository pair and keep the prior pair if either is pending.

## Migration Plan

1. Verify the source and artifact identity before selecting the candidate.
2. Stage the scoped changes and run the applicable session checks before treating the candidate as usable.
3. If validation finds a regression, retain the previous pin and record the failure. If a candidate image or kit was already installed for a smoke run, revert to the last verified installation through its existing rollback or registration procedure.

## Upstream Sources

- [AL2023 release notes](https://docs.aws.amazon.com/linux/al2023/release-notes/relnotes-2023.12.20261217.html), [Public ECR](https://gallery.ecr.aws/amazonlinux/amazonlinux), and [AWS Security Center](https://alas.aws.amazon.com/)
