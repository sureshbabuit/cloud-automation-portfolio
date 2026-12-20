# Shared Ansible lab baseline

## Role layout

Run the examples from the repository root. The root site.yml is a compatibility import. The controller selects playbooks/rhel_hardening.yml or playbooks/windows_hardening.yml. Both import playbooks/site.yml, which checks the mode, single target and OS before running the matching role. The default operation is audit.

| Component | Responsibility |
| --- | --- |
| roles/rhel_hardening/defaults/main.yml | 13 sysctl settings. A stricter existing ptrace setting is retained. |
| roles/rhel_hardening/tasks/main.yml | Read, optionally persist and apply, then verify runtime values. |
| roles/windows_hardening/tasks/main.yml | Pass the requested operation to the PowerShell policy and collect observations. |
| roles/windows_hardening/files/policy.ps1 | Seven registry settings and the local Guest account on standalone Windows Server 2022. |
| collections/requirements.yml | Windows collection version used by CI. Keep the controller setup pin aligned. |

The controller creates inventory for a single VM at runtime. Never commit real inventories, private keys, passwords or generated reports. Add new runtime dependencies to RUNTIME_FILES in azure/vm-automation/controller.py. The controller stages only listed files in its temporary workspace.

### Validate without VMs

From the repository root on Linux, with ansible-core 2.19 installed, run

```bash
ansible-galaxy collection install -r ansible/collections/requirements.yml
python3 ansible/tests/check_layout.py
```

This checks YAML, staging, control counts and playbook syntax. Run separate audits against lab hosts to verify the effective settings.

This directory has no cloud SDK dependency. Use site.yml with an inventory containing exactly one reachable RHEL 9 host in the rhel group or one Windows Server 2022 stand-alone host in the windows group. Ubuntu is the controller in the Azure lab and is never a target. The default operation is audit. The harden operation changes the target. Use disposable systems until validated.

## Run with an existing inventory

Use a Linux control node with ansible-core 2.19, ansible.windows 3.2.0 and pywinrm 0.5 for Windows. Supply a verified SSH host key and sudo access for RHEL or a trusted WinRM HTTPS listener and credentials for Windows. Keep real inventories, keys, passwords and generated reports outside Git. For AWS or GCP, discover the private endpoint from that provider and pass inventory in this same form. No AWS or GCP discovery pipeline is included.

~~~yaml
rhel:
  hosts:
    example-rhel:
      ansible_host: 192.0.2.10
      ansible_user: labadmin
      ansible_ssh_common_args: '-o StrictHostKeyChecking=yes'
~~~

~~~bash
# Run in a private working copy. Copy the report out after each run.
export ANSIBLE_CONFIG="$PWD/ansible/ansible.cfg"
ansible-playbook -i /secure/one-host.yml ansible/site.yml -e operation=audit
ansible-playbook -i /secure/one-host.yml ansible/site.yml -e operation=harden
~~~

Read ansible/report.json for a local run. It contains before, expected and after values. An audit can succeed while drift exists. Hardening fails on remaining observed drift. No automatic reboot, rollback, full compliance score or independent scanner is included. Some Windows settings need a restart or a password change to take full effect. Re-audit after restarting. The RHEL report covers live sysctl values and does not prove persistence after reboot.

## Scope and references

- [CIS RHEL](https://www.cisecurity.org/benchmark/red_hat_linux) for RHEL 9. The initial subset covers ASLR, ptrace, SYN cookies, ICMP, IPv4 redirects, source routing and martian logging. Review additional per-interface settings separately.
- [CIS Windows Server](https://www.cisecurity.org/benchmark/microsoft_windows_server) for Windows Server 2022 Stand-alone. The initial subset covers Guest, SMB signing and plaintext passwords, anonymous access, LM hashes and insecure guest authentication. Test legacy client compatibility first.

These are selected CIS-aligned controls. They do not implement the complete Level 1 benchmarks. Check the current licensed benchmark, exceptions, manual checks and an independent scan before claiming compliance.

## Azure lab integration

The VM pipeline uses azure/vm-automation/terraform/lab and the shared network module once per build. Select plan only to skip apply and all guest operations. A manual deployment creates rg-portfolio-vm-lab-<build ID>. Hardening defaults off. Turning it on requires RHEL or Windows and automatically includes Ubuntu. Select Ubuntu during creation for later on-demand operations. Older isolated lab groups cannot be targeted.

Ubuntu needs package egress to Ubuntu mirrors, PyPI and Ansible Galaxy. Enable the paid NAT and public IP option only if required. No public inbound VM address is assigned. The Windows bootstrap creates a 30-day local TLS certificate and configures WinRM HTTPS. Restrict other firewall rules independently. The Linux bootstrap authorizes a controller SSH key restricted to the controller IP. The controller stores keys and an encrypted Windows password under /root/portfolio. Controller root can decrypt that password. Treat controller access, VM Run Command permissions and the pipeline service connection as privileged. Only run reviewed code from trusted branches. Never grant these credentials to untrusted PR jobs.

Register pipelines/azure-devops/azure-hardening.yml as a separate manual Azure DevOps pipeline. It uses the existing workload identity connection and azure/vm-automation/controller.py. Run it with labGroup, target (one exact hostname, Azure VM name or private IP) and mode audit or harden. The adapter authenticates the group tags, addresses and expected VM images, and runs the playbook on Ubuntu through Azure VM Run Command. Successful runs publish lab-policy-observations. Investigate a failed play on the controller in /root/portfolio/last-failure.log. Do not publish raw guest logs.

Retained lab resources can incur charges, including on partial failure. Preview the whole group with Portfolio Lab Master Cleanup before deleting it. Deletion removes the controller and all VMs in that build.
