# RHDH Test Instance

Welcome to the **RHDH Test Instance** documentation!

This site is built from the source docs inside the
[rhdh-test-instance](https://github.com/redhat-developer/rhdh-test-instance) repository and
published to MinIO via TechDocs so you can explore it directly from Red Hat Developer Hub.

## What is RHDH Test Instance?

RHDH Test Instance is a batteries-included OpenShift environment for testing and demonstrating
[Red Hat Developer Hub](https://developers.redhat.com/rhdh) plugin integrations. Open a PR and use
the `/test deploy` slash command — every enabled plugin is automatically deployed, configured, and
wired up.

## Plugins Covered

| Plugin                        | Description                           |
| ----------------------------- | ------------------------------------- |
| [Keycloak](keycloak.md)       | SSO / OIDC authentication             |
| [Lighthouse](lighthouse.md)   | Web performance & accessibility audits |
| [TechDocs](techdocs.md)       | This documentation system             |

## Quick Start

```bash
cp .env.example .env
# Edit .env with your cluster details
./deploy.sh helm 1.9
```

Full instructions are in the
[CONTRIBUTING.md](https://github.com/redhat-developer/rhdh-test-instance/blob/main/CONTRIBUTING.md).
