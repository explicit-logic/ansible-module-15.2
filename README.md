# Module 15 - Configuration Management with Ansible

This repository contains a demo project created as part of my **DevOps studies** in the [TechWorld with Nana – DevOps Bootcamp](https://www.techworld-with-nana.com/devops-bootcamp).

**Demo Project:** Automate Nexus Deployment

**Technologies used:** Ansible, Nexus, DigitalOcean, Java, Linux

**Project Description:**

- Create Server on DigitalOcean
- Write Ansible Playbook that creates Linux user for Nexus, configure server, installs and deploys Nexus and verifies that it is running successfully

---

## Prerequisites

- **Ansible** installed on your local control machine. Ansible runs *from here* — it connects to the server over SSH; nothing is installed on the target ahead of time.

macOS (Homebrew):
```sh
brew install ansible
```

With pip (any OS with Python ≥ 3.9):
```sh
pip install ansible
```

Verify the install and see which Python interpreter Ansible uses:
```sh
ansible --version
```

- **Node.js & npm** on your local machine, used to build the application package with `npm pack`.
- An **SSH key pair** (e.g. `~/.ssh/id_rsa`) whose public key is added to the droplet.
- The **`community.general`** collection, which provides the `npm` module used by this playbook:
```sh
ansible-galaxy collection install community.general
```

> ℹ️ `apt`, `user`, `unarchive`, `command`, and `shell` ship with `ansible-core`. The `npm` module lives in the separate `community.general` collection, so it must be installed before running the playbook.

---

Overview

![](./images/overview.png)


### Create Server on DigitalOcean


CPU Option: Regular
vCPU: 1
RAM: 1 GB
Disk: 25 GB

![](./images/droplet.png)

Create the inventory (`hosts`) file

```sh
cp hosts.example hosts
```

```conf
nexus ansible_host=<DROPLET-IP> ansible_user=root ansible_ssh_private_key_file=~/.ssh/id_rsa ansible_python_interpreter=/usr/bin/python3.12
```

Nexus installation with sh script (reference): `nexus.sh`

### Write Ansible Playbook that creates Linux user for Nexus, configure server, installs and deploys Nexus and verifies that it is running successfully

# Install java and Nexus

```yaml
---
- name: Install java and net-tools
  hosts: nexus
  tasks:
    - name: Update apt repo and cache
      apt: update_cache=yes force_apt_get=yes cache_valid_time=3600
    - name: Install Java 8
      apt: name=openjdk-8-jre-headless
    - name: Install net-tools
      apt: name=net-tools

- name: Download and unpack Nexus installer
  hosts: nexus
  tasks:
    - name: Download Nexus
      get_url:
        url: https://download.sonatype.com/nexus/3/latest-linux-x86_64.tar.gz
        dest: /opt/
```

Run
```sh
ansible-playbook deploy-nexus.yaml
```

![](./images/install-java-nexus.png)

Check on the droplet

```sh
ls /opt/
java -version
net-tools
```

```yaml
   - name: Untar Nexus installer
      unarchive:
        src: "{{download_result.dest}}"
        dest: /opt/
        remote_src: yes
```

![](./images/untar.png)


Rename Nexus directory if it not exists

```yaml
    - name: Find nexus folder
      find:
        paths: /opt/
        pattern: "nexus-*"
        file_type: directory
      register: find_result
    - name: Check nexus folder stats
      stat:
        path: /opt/nexus
      register: stat_result
    - name: Rename nexus folder
      shell: mv {{find_result.files[0].path}} /opt/nexus
      when: not stat_result.stat.exists
```

![](./images/skip-renaming.png)


### Automate Nexus Deployment

- Create nexus user

```yaml
    - name: Create nexus user
      user:
        name: nexus
        group: nexus
    - name: Make nexus user owner of nexus folder
      file:
        path: /opt/nexus
        state: directory
        owner: nexus
        group: nexus
        recurse: yes
    - name: Make nexus user owner of sonatype-work folder
      file:
        path: /opt/sonatype-work
        state: directory
        owner: nexus
        group: nexus
        recurse: yes
```

Run
```sh
ansible-playbook deploy-nexus.yaml
```

Check folders ownership:

```sh
ls -l /opt
su - nexus
```

![](./images/folder-owner.png)


- Start nexus with nexus user

```yaml
- name: Start nexus with nexus user
  hosts: nexus
  tasks:
    - name: Set run_as_user nexus
      lineinfile:
        path: /opt/nexus/bin/nexus
        regexp: '^#?run_as_user='
        line: 'run_as_user="nexus"'
```
Run
```sh
ansible-playbook deploy-nexus.yaml
```

Check

```sh
cat /opt/nexus/bin/nexus | grep run_as_user
```

![](./images/run-as-user.png)

- Start nexus

```yaml
    - name: Start nexus
      command: /opt/nexus/bin/nexus start
```

Check nexus status
```sh
/opt/nexus/bin/nexus run
```

>  There is insufficient memory for the Java Runtime Environment to continue
![](./images/insufficient-memory.png)

- Remove the current droplet

- Create a bigger one

CPU Option: Regular
vCPU: 2
RAM: 4 GB
Disk: 80 GB

Replace IP address in `hosts` with a new one

Run again
```sh
ansible-playbook deploy-nexus.yaml
```

Check the status of the nexus process:

```sh
ps aux | grep nexus
```

![](./images/check-nexus-process.png)

- Add nexus running check

Stop nexus process manually

```sh
kill -9 <nexus-pid>
```

```yaml
- name: Verify nexus running
  hosts: nexus
  tasks:
    - name: Check with ps
      shell: ps aux | grep nexus
      register: app_status
    - debug: msg={{app_status.stdout_lines}}
    - name: Wait for two minutes
      pause:
        minutes: 2
    - name: Check with netstat
      shell: netstat -plnt
      register: app_status
    - debug: msg={{app_status.stdout_lines}}
```

Run again
```sh
ansible-playbook deploy-nexus.yaml
```

![](./images/nexus-running.png)
