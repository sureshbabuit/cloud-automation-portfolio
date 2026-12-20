"""Exercise the controller payload locally without provisioning or contacting hosts."""
import os
from pathlib import Path
import runpy
import subprocess
import tempfile

import yaml


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'ansible'
os.environ['LAB_GROUP'] = 'rg-portfolio-vm-lab-0'
adapter = runpy.run_path(str(ROOT / 'azure/vm-automation/controller.py'))
for path in SOURCE.rglob('*.yml'):
    yaml.safe_load(path.read_text(encoding='utf-8'))

with tempfile.TemporaryDirectory() as tmp:
    work = Path(tmp)
    subprocess.run(['bash', '-euo', 'pipefail', '-c', adapter['stage_playbooks'](SOURCE)],
                   cwd=work, check=True)
    for name in adapter['RUNTIME_FILES']:
        assert (work / name).read_bytes() == (SOURCE / name).read_bytes(), name
    assert not (work / 'hosts.yml').exists()
    assert not (work / 'report.json').exists()
    settings = yaml.safe_load((work / 'roles/rhel_hardening/defaults/main.yml').read_text())
    assert len(settings['rhel_hardening_sysctl']) == 13
    policy = (work / 'roles/windows_hardening/files/policy.ps1').read_text()
    assert policy.count("@('") == 7 and 'GuestEnabled = $false' in policy
    for base, playbook in [(SOURCE, 'site.yml'), (work, 'playbooks/site.yml'),
                           (work, 'playbooks/rhel_hardening.yml'),
                           (work, 'playbooks/windows_hardening.yml')]:
        env = dict(os.environ, ANSIBLE_CONFIG=str(base / 'ansible.cfg'),
                   ANSIBLE_ROLES_PATH=str(base / 'roles'))
        subprocess.run(['ansible-playbook', '--syntax-check', '-i', 'localhost,', playbook],
                       env=env, cwd=base, check=True)
    print('Controller payload and all four playbook entry points validated.')
