"""Azure adapter for the cloud-independent single-node playbook. Run from repo root."""
import base64
import ipaddress
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile

GROUP = os.environ['LAB_GROUP']
CONTROLLER = 'vm-portfolio-lab'
NAMES = {'ubuntu': CONTROLLER, 'rhel': 'vm-portfolio-rhel', 'windows': 'vm-portfolio-win'}
IMAGES = {'ubuntu': ('canonical', 'ubuntu-24_04-lts'), 'rhel': ('redhat', 'rhel'),
          'windows': ('microsoftwindowsserver', 'windowsserver')}
if not re.fullmatch(r'rg-portfolio-vm-lab-[0-9]+', GROUP):
    raise SystemExit('Expected a shared lab resource group ending in a build ID')


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def az(*args):
    result = subprocess.check_output(['az', *args, '--only-show-errors', '-o', 'json'])
    return json.loads(result)


def invoke(osname, script):
    win = osname == 'windows'
    kind = 'RunPowerShellScript' if win else 'RunShellScript'
    script = ("$ErrorActionPreference = 'Stop'\n" if win else 'set -eu\numask 077\n') + script
    script += "\nWrite-Output 'LAB_OK'\n" if win else "\necho LAB_OK\n"
    with tempfile.NamedTemporaryFile(mode='w', suffix='.ps1' if win else '.sh') as f:
        f.write(script)
        f.flush()
        data = az('vm', 'run-command', 'invoke', '-g', GROUP, '-n', NAMES[osname],
                  '--command-id', kind, '--scripts', '@' + f.name)
    output = '\n'.join(x.get('message', '') for x in data['value'])
    require('LAB_OK' in output.splitlines(), 'Guest command failed on ' + osname + '. Review the VM agent log privately.')
    return output


def field(output, key):
    values = [x[len(key)+1:].strip() for x in output.splitlines() if x.startswith(key + '=')]
    require(len(values) == 1, 'Missing or ambiguous ' + key)
    return values[0]


def enc(data):
    return base64.b64encode(data).decode()


def inventory():
    tags = az('group', 'show', '-n', GROUP)['tags'] or {}
    require(tags.get('portfolioLab') == 'true' and tags.get('labType') == 'ansible-v1', 'Wrong lab tags')
    machines = {}
    for vm in az('vm', 'list', '-g', GROUP):
        osname = next((k for k,v in NAMES.items() if v == vm['name']), None)
        require(osname and osname not in machines and vm['provisioningState'] == 'Succeeded', 'Unexpected or unready VM')
        image = vm['storageProfile']['imageReference']
        require((image['publisher'].lower(), image['offer'].lower()) == IMAGES[osname], 'Image mismatch')
        nics = vm['networkProfile']['networkInterfaces']
        require(len(nics) == 1, 'Expected one NIC')
        nic = az('network', 'nic', 'show', '--ids', nics[0]['id'])
        configs = nic['ipConfigurations']
        require(len(configs) == 1 and not configs[0].get('publicIPAddress'), 'Expected a private NIC')
        subnet = configs[0]['subnet']['id'].lower()
        require('/resourcegroups/rg-portfolio-network-lab/providers/microsoft.network/virtualnetworks/vnet-portfolio-lab/subnets/snet-vm' in subnet, 'Unexpected subnet')
        ip = str(ipaddress.IPv4Address(configs[0]['privateIPAddress']))
        machines[osname] = (ip, vm['osProfile']['computerName'].lower(), subnet)
    require(len({v[2] for v in machines.values()}) == 1, 'Expected a single shared subnet')
    return machines


BOOT = r'''
install -d -m 700 /root/portfolio
cd /root/portfolio
export DEBIAN_FRONTEND=noninteractive
apt-get -o Acquire::Retries=3 update >install.log 2>&1
apt-get -y install python3-venv openssh-client openssl >>install.log 2>&1
python3 -m venv env
env/bin/pip install 'ansible-core>=2.19,<2.20' 'pywinrm>=0.5,<0.6' >>install.log 2>&1
env/bin/ansible-galaxy collection install 'ansible.windows:3.2.0' >>install.log 2>&1
env/bin/ansible-playbook --version
test -f id_ed25519 || ssh-keygen -q -t ed25519 -N '' -f id_ed25519
test -f transport.pem || openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out transport.pem 2>>install.log
echo SSHKEY="$(cut -d' ' -f2 id_ed25519.pub)"
echo TRANSPORT="$(openssl pkey -in transport.pem -pubout -outform DER | base64 -w0)"
'''

WIN = r'''
$cert = New-SelfSignedCertificate -Subject 'CN=portfolio-win' -TextExtension @('2.5.29.17={text}IPAddress=TARGET_IP&DNS=portfolio-win') -CertStoreLocation Cert:\LocalMachine\My -NotAfter (Get-Date).AddDays(30)
Set-Service WinRM -StartupType Automatic
Start-Service WinRM
New-Item -Path WSMan:\localhost\Listener -Transport HTTPS -Address * -CertificateThumbPrint $cert.Thumbprint -Force | Out-Null
Get-NetFirewallRule -DisplayName 'Portfolio HTTPS controller' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName 'Portfolio HTTPS controller' -Direction Inbound -LocalPort 5986 -Protocol TCP -Action Allow -RemoteAddress 'CONTROLLER_IP' | Out-Null
Write-Output ('CERT=' + [Convert]::ToBase64String($cert.RawData))
'''


def provision(machines):
    if 'ubuntu' not in machines:
        require(os.environ.get('CREATE_UBUNTU', '').lower() == 'true', 'Select createUbuntu or supply a lab with Ubuntu')
        subnet = next(iter(machines.values()))[2]
        subprocess.run(['az', 'vm', 'create', '-g', GROUP, '-n', CONTROLLER,
                        '--image', 'Canonical:ubuntu-24_04-lts:server:latest', '--size', 'Standard_B2s',
                        '--subnet', subnet, '--public-ip-address', '', '--nsg', '', '--storage-sku', 'Standard_LRS',
                        '--admin-username', 'azureadmin', '--ssh-key-values', 'shared/keys/vm-lab.pub',
                        '--only-show-errors', '-o', 'none'], check=True)
        machines = inventory()
    require('ubuntu' in machines, 'Ubuntu controller missing')
    boot = invoke('ubuntu', BOOT)
    ctrl = machines['ubuntu'][0]
    setup = 'cd /root/portfolio\n'
    if 'rhel' in machines:
        key = field(boot, 'SSHKEY')
        base64.b64decode(key, validate=True)
        auth = 'from="' + ctrl + '",restrict ssh-ed25519 ' + key + ' lab-controller'
        host = invoke('rhel', 'file=/home/azureadmin/.ssh/authorized_keys\n' +
                      'test -f "$file"\nsed -i "/ lab-controller$/d" "$file"\nprintf "\\n%s\\n" ' + shlex.quote(auth) + ' >>"$file"\n' +
                      'echo HOST="$(cut -d\' \' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)"')
        known = machines['rhel'][0] + ' ' + field(host, 'HOST')
        setup += 'echo ' + shlex.quote(known) + ' >known_hosts\n'
    if 'windows' in machines:
        cert = field(invoke('windows', WIN.replace('TARGET_IP', machines['windows'][0]).replace('CONTROLLER_IP', ctrl)), 'CERT')
        base64.b64decode(cert, validate=True)
        setup += 'echo ' + cert + ' | base64 -d >cert.der\nopenssl x509 -inform DER -in cert.der -out win.pem\n'

    invoke('ubuntu', setup)


# Explicit runtime manifest: never ship inventories, reports or unrelated files.
RUNTIME_FILES = (
    'ansible.cfg',
    'playbooks/site.yml',
    'playbooks/rhel_hardening.yml',
    'playbooks/windows_hardening.yml',
    'roles/rhel_hardening/defaults/main.yml',
    'roles/rhel_hardening/tasks/main.yml',
    'roles/windows_hardening/files/policy.ps1',
    'roles/windows_hardening/tasks/main.yml',
)


def stage_playbooks(source):
    """Rebuild the reviewed role tree inside the private per-run directory."""
    commands = []
    for name in RUNTIME_FILES:
        path = source / name
        require(path.resolve() == source.resolve() / name and path.is_file(),
                f'Missing or linked Ansible file: {name}')
        commands.append('mkdir -p ' + shlex.quote(str(Path(name).parent)))
        commands.append('echo ' + enc(path.read_bytes()) + ' | base64 -d >' + shlex.quote(name))
    return '\n'.join(commands) + '\n'


def run(machines, osname, mode):
    require(osname in ('rhel', 'windows') and osname in machines and 'ubuntu' in machines, 'Need Ubuntu and a supported target')
    require(mode in ('audit', 'harden'), 'Unknown mode')
    ip = machines[osname][0]
    root = '/root/portfolio/'
    vars_ = {'ansible_host': ip, 'ansible_user': 'azureadmin'}
    script = '''cd /root/portfolio
test -x env/bin/ansible-playbook
env/bin/ansible-playbook --version
env/bin/ansible-doc -t module ansible.windows.win_powershell >/dev/null
work=$(mktemp -d /root/portfolio/run.XXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
'''
    if osname == 'rhel':
        vars_.update(ansible_connection='ssh', ansible_ssh_private_key_file=root+'id_ed25519',
                     ansible_ssh_common_args='-o StrictHostKeyChecking=yes -o UserKnownHostsFile='+root+'known_hosts')
    else:
        vars_.update(ansible_connection='winrm', ansible_port=5986, ansible_winrm_scheme='https',
                     ansible_winrm_transport='ntlm', ansible_winrm_server_cert_validation='validate',
                     ansible_winrm_ca_trust_path=root+'win.pem', ansible_password="{{ lookup('env', 'LAB_WIN_PASSWORD') }}")
        password = os.environ.pop('WIN_SECRET', '')
        require(password and password != '$(WINDOWS_ADMIN_PASSWORD)' and '\n' not in password and '\r' not in password, 'Missing or invalid Windows Library secret')
        boot = invoke('ubuntu', 'cd /root/portfolio\n' + BOOT.splitlines()[-1])
        pub = base64.b64decode(field(boot, 'TRANSPORT'), validate=True)
        with tempfile.NamedTemporaryFile() as f:
            f.write(pub)
            f.flush()
            cipher = subprocess.check_output(['openssl', 'pkeyutl', '-encrypt', '-pubin', '-keyform', 'DER', '-inkey', f.name,
                                              '-pkeyopt', 'rsa_padding_mode:oaep', '-pkeyopt', 'rsa_oaep_md:sha256'],
                                             input=password.encode())
        script += 'echo ' + enc(cipher) + ' | base64 -d >win.enc\n'
        script += '''LAB_WIN_PASSWORD=$(openssl pkeyutl -decrypt -inkey ../transport.pem -in win.enc -pkeyopt rsa_padding_mode:oaep -pkeyopt rsa_oaep_md:sha256)
export LAB_WIN_PASSWORD
'''
    inventory_data = {osname: {'hosts': {NAMES[osname]: vars_}}}
    # JSON is valid YAML. No user-supplied host patterns are passed to Ansible.
    script += 'echo ' + enc(json.dumps(inventory_data).encode()) + ' | base64 -d >hosts.yml\n'
    script += stage_playbooks(Path('ansible'))
    script += 'export ANSIBLE_CONFIG="$PWD/ansible.cfg" ANSIBLE_ROLES_PATH="$PWD/roles"\n'
    script += f'playbook=playbooks/{osname}_hardening.yml\n'
    script += '''export ANSIBLE_NOCOLOR=1
../env/bin/ansible-playbook -i hosts.yml "$playbook" --syntax-check
../env/bin/ansible-playbook -i hosts.yml "$playbook" -e operation=MODE >ansible.log 2>&1 || { exit 1; }
echo REPORT="$(gzip -c report.json | base64 -w0)"
'''.replace('MODE', mode)
    import gzip
    output = invoke('ubuntu', script)
    report = json.loads(gzip.decompress(base64.b64decode(field(output, 'REPORT'), validate=True)))
    require(report['target'] == NAMES[osname] and report['mode'] == mode, 'Report target mismatch')
    dest = Path(os.environ['REPORT_DIR'])
    dest.mkdir(parents=True, exist_ok=True)
    (dest / (osname + '.json')).write_text(json.dumps(report, indent=2))
    print(osname, mode, 'drift:', [k for k,v in report['expected'].items() if report['after'].get(k) != v])


if __name__ == '__main__':
    hosts = inventory()
    if sys.argv[1:] == ['verify']:
        require(set(hosts) == set(json.loads(os.environ['TF_VAR_targets'])), 'Unexpected target set')
        print('Verified lab VMs:', sorted(hosts))
    elif sys.argv[1:] == ['setup']:
        provision(hosts)
    elif sys.argv[1:] == ['target']:
        target = os.environ['TARGET'].strip().lower()
        choices = [osname for osname, (ip, hostname, _) in hosts.items() if target and target in (ip, hostname, NAMES[osname])]
        require(len(choices) == 1 and choices[0] != 'ubuntu', 'Provide one exact RHEL or Windows hostname or private IP')
        run(hosts, choices[0], os.environ['MODE'])
    else:
        raise SystemExit('Expected verify, setup or target')
