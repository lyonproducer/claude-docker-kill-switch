---
name: claude-windscribe-docker-share
description: "Trigger: share Docker, publish Docker, compartir Docker, subir a Git. Prepare and verify a clean shareable copy of this project."
license: "UNLICENSED"
metadata:
  author: "Project maintainers"
  version: "1.0"
---

# Prepare the Docker workspace for sharing

## Activation Contract

Use when asked to package, share, or publish this workspace. Do not use for routine container operation.

## Hard Rules

- Share only source, tests, docs, project skills, and a placeholder-only `.env.example`. Never include `.env`, VPN profiles, `workspace/`, browser profiles, volumes, account state, logs, local tool indexes, task logbooks, or memory exports.
- Do not use `git add .` in the working directory. Ignore rules do not protect files that are already tracked.
- Do not initialize, commit, or publish on a question about feasibility alone. Do not perform remote work without an authorized destination, operation, and credential or session.

## Decision Gates

- No publication authorization: report the candidate without contacting a remote.
- Unexpected staged file or suspected secret: stop; sanitize before committing. If a credential was committed, treat it as exposed and rotate it before resolving history.
- Nonempty remote history: preserve it; do not force-push or replace it.

## Execution Steps

1. Read the guide's sharing checklist. Stage exact allowlisted files only; verify the workspace and local secrets are excluded.
2. Inspect the staged paths, scan the exact staged contents for secrets, and run `bash tests/check.sh` with fixtures. Do not print matching secret values.
3. Obtain any missing approval. Before publishing, verify the destination, visibility, and intended revision. If authorized to push, verify the resulting remote branch and revision.

## Output Contract

Report staged paths or their count, checks and limitations, and whether the candidate was published. Never include credential values or raw scan hits.

## References

- [Spanish walkthrough and sharing checklist](../../../GUIA.md#compartir-por-git)
- [Replication skill](../claude-windscribe-docker/SKILL.md)
