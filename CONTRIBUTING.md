# Contributing to RHDH Test Instance

Thank you for your interest in contributing to the RHDH Test Instance project! This guide will help you get started.

## Table of Contents

- [Getting Started](#getting-started)
- [Development Setup](#development-setup)
- [Adding New Plugins](#adding-new-plugins)
  - [Using Cursor IDE (Recommended)](#using-cursor-ide-recommended)
  - [Manual Approach](#manual-approach)
- [Code Conventions](#code-conventions)
- [Submitting Changes](#submitting-changes)
- [Documentation](#documentation)

## Getting Started

Before contributing, please:

1. Familiarize yourself with the [README](README.md) to understand the project's purpose
2. Review existing [issues](https://github.com/redhat-developer/rhdh-test-instance/issues) to avoid duplicating work
3. Check the `docs/` folder for plugin-specific documentation

## Development Setup

### Prerequisites

- Access to an OpenShift cluster (disposable/non-production recommended)
- `oc` CLI installed and configured
- `helm` CLI installed
- Bash shell

### Local Development

1. Clone the repository:

   ```bash
   git clone https://github.com/redhat-developer/rhdh-test-instance.git
   cd rhdh-test-instance
   ```

2. Copy the sample environment file:

   ```bash
   cp .env.example .env
   ```

3. Edit `.env` with your cluster credentials and configuration

4. Run the deploy:

   ```bash
   make deploy-helm VERSION=1.9
   ```

### Testing Changes

- Test your changes against a disposable OpenShift cluster
- Run `make undeploy-helm` to clean up resources after testing
- Verify that both setup and teardown complete without errors

## Adding New Plugins

When adding support for a new RHDH plugin, you'll need to create several components. You can use the Cursor IDE with our scaffolding rule for guided assistance, or follow the manual checklist below.

### Using Cursor IDE (Recommended)

If you're using [Cursor IDE](https://cursor.sh/), this repository includes a scaffolding rule that provides guided assistance when adding new plugins.

#### How It Works

The rule at `.cursor/rules/plugin-scaffolding.mdc` automatically activates when you're working with:

- `scripts/config-*-plugin*.sh` files
- `resources/**/` directories
- `docs/*.md` files
- `config-plugins.sh`

#### Getting Started with Cursor

1. Open the repository in Cursor IDE

2. Start a new chat and ask Cursor to help add a plugin:

   ```text
   I want to add support for the <plugin-name> plugin. Can you help me scaffold the necessary files?
   ```

3. Cursor will guide you through creating:
   - Documentation file in `docs/`
   - Configuration script in `scripts/plugins/`
   - Resource manifests in `resources/<plugin>/`
   - Updates to `scripts/config-plugins.sh`
   - Secret placeholder updates in `scripts/setup-resources.sh`

#### Example Prompts

- "Add support for the Ansible plugin to this project"
- "Create scaffolding for integrating the Quay plugin"
- "Help me add the SonarQube plugin"

The rule includes templates, checklists, and examples to ensure consistency with existing plugins.

---

### Manual Approach

If you're not using Cursor, follow this checklist:

#### Required Files

| File                                                  | Purpose                                             |
| ----------------------------------------------------- | --------------------------------------------------- |
| `docs/<plugin-name>.md`                               | Documentation for the plugin                        |
| `scripts/plugins/config-<plugin-name>-plugin.sh`      | Configuration script                                |
| `resources/<plugin-name>/dynamic-plugins.yaml`        | Plugin's dynamic config overlay (bare list)         |
| `resources/<plugin-name>/populate-demo-data-job.yaml` | Demo data job (required for service-backed plugins) |
| `resources/<plugin-name>/`                            | Additional manifests (if needed)                    |

#### Required Updates

1. **`scripts/config-plugins.sh`** - Add entries to:
   - `CATEGORY_SETUP_FUNCTIONS` - Define setup functions in round-robin order
   - `CATEGORY_TEARDOWN_FUNCTIONS` - Define teardown functions

2. **`scripts/setup-resources.sh`** - Add secret placeholder keys to the `oc create secret` call (initialized to `""`)

3. **`resources/<plugin>/dynamic-plugins.yaml`** - Define the plugin's dynamic config as a **bare YAML list** (no `plugins:` wrapper)

4. **`resources/catalog-entities/components.yaml`** (or `operators.yaml` / `resources.yaml`) - Add catalog entities for the plugin's service. Entities are **not owned by plugin scripts** — they live here and are applied unconditionally by `setup-resources.sh`.

5. **`.env.example`** - Add any user-provided variables that cannot be auto-discovered

#### Plugin Script Template

Your configuration script must live at `scripts/plugins/config-<plugin-name>-plugin.sh` and follow this structure. Functions are called in **round-robin order** across all enabled plugins by the orchestrator — `deploy_*` must be fast (no polling), and readiness waiting belongs at the start of `config_secrets_*`.

```bash
#!/bin/bash

deploy_<plugin>() {
  # Apply infrastructure via Helm or plain manifests — return immediately, no polling
  # helm upgrade --install ... || oc apply -f ...
}

config_secrets_for_<plugin>_plugins() {
  # Poll for readiness here (SECONDS-based loop, timeouts are warnings not failures)
  # Then patch rhdh-secrets with plugin-owned keys
  # oc patch secret rhdh-secrets -n "${NAMESPACE}" --type=merge -p '...'
  #
  # Append dynamic plugin config to config/dynamic-plugins.yaml
  _append_plugin_dynamic_config "${PWD}/resources/<plugin>/dynamic-plugins.yaml" "<Plugin>"
}

apply_<plugin>_labels() {
  # Apply backstage.io/kubernetes-id labels to pods/deployments/services
}

run_<plugin>_initial_scan() {
  # Submit demo data job — fire-and-forget, never wait for completion
  # oc apply -f "${PWD}/resources/<plugin>/populate-demo-data-job.yaml"
}

uninstall_<plugin>() {
  # Cleanup: helm uninstall, oc delete route, oc delete pvc
  # Explicitly delete PVCs — Helm does not remove StatefulSet volumeClaimTemplate PVCs
}

main() {
  if [[ ! -f "${PWD}/.env" ]]; then
    echo "Error: .env file not found. Copy .env.example to .env and fill in your values."
    exit 1
  fi
  source "${PWD}/.env"

  deploy_<plugin>
  config_secrets_for_<plugin>_plugins
  apply_<plugin>_labels
  run_<plugin>_initial_scan
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main
fi
```

#### Plugin Guidelines

- **Prefer Helm over operators** — Use Bitnami or community Helm charts for backing services. Use plain Deployment/Service/PVC manifests when no suitable chart exists. OLM operator subscriptions are a last resort only when no Helm/plain alternative exists.
- **License-free**: Only include resources for services that can run without commercial licenses
- **Self-contained**: Plugins should work within a single cluster without external dependencies
- **Demo-ready**: Include a `populate-demo-data-job.yaml` for any plugin that deploys a service
- **Round-robin safe**: `deploy_*` must return immediately with no waiting; readiness polling goes in `config_secrets_*`
- **Timeouts are warnings**: Readiness polling loops must continue (not `exit 1`) on timeout so partial deployments don't abort entirely

## Code Conventions

### Shell Scripts

- Use `#!/bin/bash` shebang
- Include a header comment describing the script's purpose
- Use meaningful function names: `deploy_*`, `config_*`, `uninstall_*`
- In `main()`, check for `.env` and source it — do NOT reference `env_variables.sh` (it does not exist)
- Use `${VARIABLE}` syntax for variable expansion
- Quote variables to prevent word splitting: `"${NAMESPACE}"`

### YAML Files

- Use 2-space indentation
- Include comments explaining non-obvious configurations
- Use `---` to separate multiple documents in a single file

### Naming Conventions

| Type       | Convention                  | Example                   |
| ---------- | --------------------------- | ------------------------- |
| Scripts    | `config-<plugin>-plugin.sh` | `config-argocd-plugin.sh` |
| Docs       | `<plugin>.md`               | `argocd.md`               |
| Resources  | `resources/<plugin>/`       | `resources/argocd/`       |
| Categories | `UPPERCASE`                 | `ARGOCD`, `KEYCLOAK`      |

## Submitting Changes

### Pull Request Process

1. Create a feature branch from `main`:

   ```bash
   git checkout -b feature/add-<plugin>-support
   ```

2. Make your changes following the conventions above

3. Test your changes thoroughly

4. Commit with a descriptive message:

   ```bash
   git commit -m "Add support for <plugin> plugin"
   ```

5. Push and create a pull request

### PR Requirements

- [ ] All new scripts are executable (`chmod +x`)
- [ ] Script lives at `scripts/plugins/config-<plugin-name>-plugin.sh`
- [ ] Documentation is included for new plugins in `docs/`
- [ ] `scripts/config-plugins.sh` is updated with new category mappings
- [ ] Secret placeholder keys are added to `scripts/setup-resources.sh`
- [ ] `resources/<plugin>/dynamic-plugins.yaml` exists as a bare list (no wrapper)
- [ ] `resources/<plugin>/populate-demo-data-job.yaml` exists for service-backed plugins
- [ ] Catalog entities added to the appropriate `resources/catalog-entities/` file
- [ ] `backstage.io/kubernetes-id` in catalog entities matches the label in `apply_<plugin>_labels`
- [ ] Changes tested against a real cluster
- [ ] No secrets or credentials committed

### What to Avoid

- **Do not commit secrets** - Use `.env` (gitignored) for credentials
- **Do not edit `config/dynamic-plugins.yaml`** directly for plugin-specific config — use `resources/<plugin>/dynamic-plugins.yaml` instead
- **Do not hardcode cluster URLs** - Use environment variables
- **Do not reference `env_variables.sh`** - This file does not exist; source `.env` directly in `main()`
- **Do not use OLM operators** unless no Helm/plain alternative exists — document the reason in the script header if you must

## Documentation

### Plugin Documentation Template

Each plugin should have documentation in `docs/<plugin-name>.md` covering:

1. **Description** - What the plugin does
2. **Manual Setup** - Step-by-step manual configuration
3. **Automatic Setup** - How to use the scripts
4. **Demo** - Verification steps
5. **Related Files** - Links to scripts and resources

See existing docs in the `docs/` folder for examples.

### README Updates

If your contribution adds significant new functionality, update the README:

- Add to the features list if applicable
- Update the plugin configuration section if adding new plugins
- Add any new prerequisites

## Questions?

If you have questions or need help:

1. Check existing documentation in `docs/`
2. Review similar plugin scripts in `scripts/plugins/` for patterns to follow
3. Open an issue for discussion before starting large changes

Thank you for contributing!
