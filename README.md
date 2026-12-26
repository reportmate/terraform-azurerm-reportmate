# ReportMate Azure Terraform Module

![ReportMate](https://img.shields.io/badge/ReportMate-v1.0-blue)
![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.7-purple)
![Azure](https://img.shields.io/badge/Azure-Cloud-blue)

A comprehensive Terraform module for deploying ReportMate infrastructure on Azure. This module provisions a complete osquery fleet management platform with web interface, API, and monitoring.

## Directory Structure

```
infrastructure/azure/
├── main.tf                 # Primary infrastructure definition
├── variables.tf            # Input variables
├── outputs.tf              # Output values
├── versions.tf             # Provider and version constraints
├── backend.tf              # State backend configuration (gitignored)
├── terraform.tfvars        # Deployment variables (gitignored)
├── modules/                # Reusable Terraform modules
│   ├── api/                # FastAPI container application
│   │   ├── main.py         # FastAPI application (4300+ lines)
│   │   ├── Dockerfile      # Container build definition
│   │   ├── requirements.txt
│   │   ├── sql/            # External SQL queries (43 files)
│   │   │   ├── devices/    # Device query files
│   │   │   ├── events/     # Event query files
│   │   │   ├── admin/      # Admin operation queries
│   │   │   └── tests/      # pgAdmin test wrappers
│   │   └── scripts/        # API utility scripts
│   ├── auth/               # Authentication module
│   ├── containers/         # Container Apps module
│   ├── database/           # PostgreSQL database module
│   ├── functions/          # Azure Functions (deprecated)
│   ├── identity/           # Managed Identity module
│   ├── key_vault/          # Key Vault module
│   ├── maintenance/        # Database maintenance jobs
│   ├── monitoring/         # Application Insights module
│   ├── networking/         # Front Door module
│   └── storage/            # Azure Storage module
├── scripts/                # Deployment and utility scripts
├── pipelines/              # CI/CD pipeline definitions
├── docs/                   # Detailed guides
└── wiki/                   # Source of the GitHub wiki
```

For detailed documentation, see [docs/README.md](./docs/README.md)

## Quick Start

### Prerequisites

**Required Tools:**
- **Azure CLI**: `winget install Microsoft.AzureCLI` or [Download](https://learn.microsoft.com/cli/azure/install-azure-cli)
- **Terraform**: `winget install Hashicorp.Terraform` or [Download](https://www.terraform.io/downloads)
- **PowerShell 7+**: `winget install Microsoft.PowerShell` (for scripts)
- **Docker**: Required for container builds

**Azure Authentication:**
```powershell
az login
az account set --subscription "<your-subscription-id>"
az account show  # Verify your account
```

### Deploy with the sample pipeline

The [`pipelines/`](./pipelines/README.md) directory holds sample Azure DevOps pipelines derived from a production deployment: one mirrors the published images into your registry, applies Terraform and rolls both container apps; the other runs a read-only plan as a pull request check. Adapt the variables in each before use.

### Operational scripts

Deploy the database maintenance jobs:
```powershell
.\scripts\deploy-maintenance.ps1
```

Check system health and component status:
```powershell
.\scripts\check.ps1
.\scripts\status.ps1
```

### Manual Terraform Deployment

If you prefer manual control or CI/CD integration:

**1. Configure Terraform Backend:**
```powershell
# One-time setup: Create storage account for Terraform state
az group create --name Terraform --location canadacentral
az storage account create --name youruniquename --resource-group Terraform --sku Standard_LRS
az storage container create --name terraform-state --account-name youruniquename

# Create backend configuration from example
Copy-Item backend.tf.example backend.tf
# Edit backend.tf with your storage account details
# NOTE: backend.tf is gitignored - never commit it!
```

**2. Configure Variables:**
```powershell
# Copy and configure variables
Copy-Item terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your deployment values
# NOTE: terraform.tfvars is gitignored - contains secrets!
```

**3. Deploy Infrastructure:**
```powershell
terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

**4. Database:**

There is nothing to run. The API creates and upgrades its own tables when it starts ([`alembic/versions`](https://github.com/reportmate/reportmate-api/tree/main/alembic/versions) in reportmate-api), so deploy an API image that includes revision `0014`. A database that already has the tables keeps them as they are. To add columns missing from tables created by an older version of this repository, run the idempotent [`init.sql`](https://github.com/reportmate/selfhosted-docker-reportmate/blob/main/schema/init.sql) from the self-hosted stack against it. `/api/v1/health` reports `migrations` as `failed` if the upgrade did not finish.

## Scripts and Pipelines

The scripts in [`scripts/`](./scripts/README.md) and the pipelines in [`pipelines/`](./pipelines/README.md) are samples to adapt to your environment, not turnkey tooling.

| File | Purpose |
|------|---------|
| `pipelines/deploy.azure-pipelines.yaml` | Plan on main, then after environment approval mirror pinned images, apply, roll container apps |
| `pipelines/plan.azure-pipelines.yaml` | Read-only plan for pull requests, with read-only credentials and no secrets |
| `scripts/deploy-maintenance.ps1` | Deploy database maintenance jobs |
| `scripts/check.ps1` | Health checks and diagnostics |
| `scripts/status.ps1` | Detailed component status |
| `scripts/setup-local-env.ps1` | Restore local env files from Key Vault |
| `scripts/migrate-secrets.ps1` | Rename Key Vault secrets and update container app references |

## Architecture

ReportMate provides a complete osquery fleet management platform with:

- **Web Application**: Next.js frontend with real-time dashboard and modular architecture
- **REST API**: FastAPI container with external SQL queries and comprehensive endpoints
- **Database**: PostgreSQL for storing osquery results and configurations
- **Container Platform**: Azure Container Apps for scalable hosting
- **Monitoring**: Application Insights for observability and analytics
- **Security**: Machine group authentication and managed identities

### REST API Endpoints

The FastAPI application (in the [reportmate-api](https://github.com/reportmate/reportmate-api) repo) provides these endpoint categories:

#### Health and Status
- **GET** `/api/health` - API health status and database connectivity
- **GET** `/api/docs` - Interactive OpenAPI documentation

#### Device Management
- **GET** `/api/devices` - List all devices with filtering
- **GET** `/api/device/{serial}` - Get device with all module data
- **POST** `/api/events` - Ingest device telemetry data
- **POST** `/api/device/{serial}/archive` - Archive a device
- **POST** `/api/device/{serial}/unarchive` - Restore archived device
- **DELETE** `/api/device/{serial}` - Permanently delete device

#### Bulk Fleet Endpoints
- **GET** `/api/devices/hardware` - Hardware inventory across fleet
- **GET** `/api/devices/installs` - Managed installations fleet-wide
- **GET** `/api/devices/network` - Network configuration summary
- **GET** `/api/devices/security` - Security posture overview
- **GET** `/api/devices/profiles` - Configuration profiles summary
- **GET** `/api/devices/management` - MDM enrollment summary
- **GET** `/api/devices/inventory` - Asset management summary
- **GET** `/api/devices/system` - Operating system distribution
- **GET** `/api/devices/peripherals` - Displays and printers

#### Events
- **GET** `/api/events` - List events with filtering
- **GET** `/api/events/{id}` - Get specific event
- **GET** `/api/events/{id}/payload` - Get event raw payload

#### Dashboard
- **GET** `/api/dashboard` - Aggregated dashboard data

### SQL Query Architecture

SQL queries are externalized to `.sql` files for maintainability (in the [reportmate-api](https://github.com/reportmate/reportmate-api) repo):

```
sql/
├── devices/           # 20 device query files
│   ├── bulk_hardware.sql
│   ├── bulk_installs.sql
│   ├── list_devices.sql
│   └── ...
├── events/            # 3 event query files
├── admin/             # 8 admin operation files
└── tests/             # 12 pgAdmin test wrappers
```

Benefits:
- Test queries directly in pgAdmin
- Syntax highlighting in SQL editors
- Version control friendly diffs
- Security: Path traversal validation
- Performance: Queries preloaded at startup

### Data Processing Modules

ReportMate processes 11 data modules from client telemetry:

| Module | Description |
|--------|-------------|
| `applications` | Installed software inventory |
| `hardware` | Physical hardware specifications |
| `inventory` | Asset management and device tracking |
| `system` | Operating system information |
| `management` | MDM enrollment status |
| `security` | Security features and compliance |
| `network` | Network interfaces and connectivity |
| `profiles` | Configuration profiles and policies |
| `installs` | Managed installations (Munki, Cimian) |
| `displays` | Connected display information |
| `printers` | Connected printer information |

## Container Strategy

ReportMate uses Azure Container Apps for both API and frontend:

### API Container
- **Image**: `ghcr.io/reportmate/reportmate-api` (built by the [reportmate-api](https://github.com/reportmate/reportmate-api) repo CI), mirrored into Azure Container Registry at deploy
- **Registry**: Azure Container Registry (<registry>.azurecr.io)
- **Deployment**: [deploy pipeline sample](./pipelines/deploy.azure-pipelines.yaml)

### Frontend Container
- **Image**: `ghcr.io/reportmate/web:latest` (default)
- **Registry**: GitHub Container Registry or custom ACR
- **Deployment**: [deploy pipeline sample](./pipelines/deploy.azure-pipelines.yaml)

### Custom Container Registry (Optional)
For enterprise environments requiring custom modifications:
```hcl
use_custom_registry = true
container_registry_name = "mycompanyacr"
frontend_image_name = "reportmate-web"
frontend_image_tag  = "custom"
```

## Terraform Module Usage

```hcl
module "reportmate" {
  source = "reportmate/reportmate/azurerm"
  
  # Required variables
  resource_group_name = "my-reportmate-rg"
  location           = "East US"
  
  # Database configuration
  db_username = "reportmate_admin"
  db_password = "your-secure-password"
  
  # Optional: Custom domain
  enable_custom_domain = true
  custom_domain_name   = "reportmate.yourdomain.com"
  
  # Web image, pulled as <registry>/<frontend_image_name>:<frontend_image_tag>
  frontend_image_name = "reportmate"
  frontend_image_tag  = "latest"
}
```

## Backend Configuration

This module requires a configured Terraform backend for state storage:

```hcl
terraform {
  backend "azurerm" {
    resource_group_name  = "your-terraform-state-rg"
    storage_account_name = "yourterraformstate"
    container_name       = "terraform-state"
    key                  = "reportmate.tfstate"
  }
}
```

## Variables

### Required Variables

| Name | Type | Description |
|------|------|-------------|
| `resource_group_name` | `string` | Name of the Azure resource group |
| `location` | `string` | Azure region for deployment |
| `db_password` | `string` | PostgreSQL administrator password (sensitive) |

### Optional Variables

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `db_username` | `string` | `"reportmate"` | PostgreSQL administrator username |
| `db_name` | `string` | `"reportmate"` | Name of the PostgreSQL database |
| `frontend_image_name` | `string` | `"reportmate"` | Web image name, without the registry |
| `frontend_image_tag` | `string` | `"latest"` | Web image tag |
| `container_image` | `string` | `null` | Deprecated: has no effect |
| `enable_custom_domain` | `bool` | `false` | Enable custom domain with Azure Front Door |
| `custom_domain_name` | `string` | `""` | Custom domain name |
| `environment` | `string` | `"prod"` | Deployment environment (dev, prod) |

See [variables.tf](./variables.tf) for complete list.

## Outputs

| Name | Description |
|------|-------------|
| `function_app_name` | Name of the Azure Functions App (null unless `enable_functions = true`) |
| `function_app_url` | Default hostname of the Functions App (null unless `enable_functions = true`) |
| `function_app_identity_principal_id` | Principal ID of the Functions App managed identity (null unless `enable_functions = true`) |
| `maintenance_job_name` | Name of the database maintenance Container App Job |
| `maintenance_job_id` | ID of the Container App Job for maintenance |
| `maintenance_schedule` | Cron schedule for the maintenance job |

## Requirements

- Terraform >= 1.7
- Azure CLI authenticated
- Docker (for container builds)
- Contributor access to Azure subscription

## Documentation

The [wiki](https://github.com/reportmate/terraform-azurerm-reportmate/wiki) is published from the [`wiki/`](wiki) folder. Change a page there by pull request; edits made directly on the wiki are overwritten.

## Additional Documentation

For detailed guides and operational documentation, see the [docs/](./docs/) directory:

- **[Container Updates](./docs/CONTAINER_UPDATE_GUIDE.md)** - Production container deployment procedures
- **[Security Best Practices](./docs/SECURITY_PRACTICES.md)** - Security configuration and secrets management
- **[Database Maintenance](./docs/DATABASE_MAINTENANCE_OPTIONS.md)** - Database optimization and cleanup
- **[Device Archive](./docs/DEVICE_ARCHIVE_API.md)** - Device lifecycle management

Full documentation index: [docs/README.md](./docs/README.md)

## License

MIT License - see [LICENSE](./LICENSE) for details.

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Submit a pull request

## Support

- Documentation: [ReportMate Docs](https://github.com/reportmate/reportmate)
- Issues: [GitHub Issues](https://github.com/reportmate/terraform-azurerm-reportmate/issues)
