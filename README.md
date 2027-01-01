# Cloud Automation Portfolio

A portfolio of Terraform automation patterns and reproducible labs for Azure, AWS and Google Cloud.

**Technical blog:** [techench — Cloud Architecture, DevOps and Infrastructure as Code](https://techench.blogspot.com/)

| Cloud | Planned coverage |
| --- | --- |
| [Azure](azure/) | VM, Azure SQL, AKS, subscription management, networking, storage and monitoring |
| [AWS](aws/) | EC2, RDS and account management |
| [Google Cloud](gcp/) | Compute Engine, Cloud SQL and project management |

## Current implementation

The Azure VM automation lab includes Terraform infrastructure and a controller that stages shared Ansible configuration for individual VM targets. The shared Ansible baseline supports RHEL 9 and Windows Server 2022, with separate audit and harden operations. Audit mode is the default; hardening should only be performed against authorised lab targets.

- [Azure VM automation](azure/vm-automation/) — infrastructure and controller implementation.
- [Shared Ansible baseline](ansible/) — role structure, runtime inventory requirements, validation and operating instructions.
- [Azure DevOps pipelines](pipelines/azure-devops/) — pipeline definitions and validation workflow.

## Validation approach

Use the documented Ansible layout and syntax checks before running against a lab VM. Review generated reports and verify effective settings separately. Static validation is not a substitute for a successful infrastructure deployment or an independent compliance assessment.

## Delivery and evidence

- [Azure DevOps pipelines](pipelines/azure-devops/)
- [GitHub Actions workflows](.github/workflows/)
- [Evidence index](docs/evidence-index.md)

Azure implementation is in progress. AWS and Google Cloud coverage remains planned; implementation and verification records will be added as each lab is developed and tested.
