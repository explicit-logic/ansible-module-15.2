# Module 15 - Configuration Management with Ansible

This repository contains a demo project created as part of my **DevOps studies** in the [TechWorld with Nana – DevOps Bootcamp](https://www.techworld-with-nana.com/devops-bootcamp).

**Demo Project:** Automate Nexus Deployment

**Technologies used:** Ansible, Nexus, DigitalOcean, Java, Linux

**Project Description:**

- Create Server on DigitalOcean
- Write Ansible Playbook that creates Linux user for Nexus, configure server, installs and deploys Nexus and verifies that it is running successfully

---

## Prerequisites

- **Ansible** installed on your local control machine. Ansible runs *from here* — it connects to the server over SSH and does the work remotely; nothing needs to be pre-installed on the target.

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

- An **SSH key pair** (e.g. `~/.ssh/id_rsa`) whose public key is added to the droplet, so the control machine can log in as `root` without a password.

---

## Overview

![](./images/overview.png)

---

## 1. Create the server on DigitalOcean

Start with a small droplet to validate the playbook (we resize it later once Nexus needs more memory):

| Resource | Value |
| -------- | ----- |
| CPU      | Regular |
| vCPU     | 1 |
| RAM      | 1 GB |
| Disk     | 25 GB |

![](./images/droplet.png)

---

## 2. Configure the inventory and connection

The [inventory](https://docs.ansible.com/ansible/latest/inventory_guide/intro_inventory.html) tells Ansible which hosts to manage and how to reach them. Copy the example file and fill in your droplet's IP:

```sh
cp hosts.example hosts
```

```ini
[nexus]
<DROPLET-IP> ansible_user=root ansible_ssh_private_key_file=~/.ssh/id_rsa ansible_python_interpreter=/usr/bin/python3.12
```

Connection settings live in [`ansible.cfg`](https://docs.ansible.com/ansible/latest/reference_appendices/config.html):

```ini
[defaults]
host_key_checking = False
inventory = hosts
```

- [`host_key_checking = False`](https://docs.ansible.com/ansible/latest/reference_appendices/config.html#host-key-checking) skips the interactive "are you sure you want to continue connecting?" prompt on the **first** SSH connection to a brand-new host. Convenient for short-lived lab droplets; leave it enabled in production.
- `inventory = hosts` makes the `hosts` file the default, so `-i hosts` can be omitted from every command.

> 📄 The manual steps this playbook automates are captured for reference in [`nexus.sh`](./nexus.sh).

---

## 3. Write the playbook

### Play 1 — Install Java and net-tools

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
```

> 📚 [`apt` module](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/apt_module.html) — `update_cache` refreshes the package index, and `cache_valid_time=3600` skips the refresh if it ran in the last hour, keeping the play fast and idempotent.

Run:
```sh
ansible-playbook deploy-nexus.yaml
```

![](./images/install-java-nexus.png)

Verify on the droplet:
```sh
java -version        # OpenJDK 8
which netstat        # /usr/bin/netstat — confirms net-tools is installed
```

### Play 2 — Download and unpack the Nexus installer

```yaml
- name: Download and unpack Nexus installer
  hosts: nexus
  tasks:
    - name: Check nexus folder stats
      stat:
        path: /opt/nexus
      register: stat_result

    - name: Download Nexus
      get_url:
        url: https://download.sonatype.com/nexus/3/latest-linux-x86_64.tar.gz
        dest: /opt/
      register: download_result
      when: not stat_result.stat.exists

    - name: Untar Nexus installer
      unarchive:
        src: "{{ download_result.dest }}"
        dest: /opt/
        remote_src: yes
      when: not stat_result.stat.exists

    - name: Find nexus folder
      find:
        paths: /opt/
        pattern: "nexus-*"
        file_type: directory
      register: find_result

    - name: Rename nexus folder
      shell: mv {{ find_result.files[0].path }} /opt/nexus
      when: not stat_result.stat.exists
```

Key config points (with docs):

- [`get_url`](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/get_url_module.html) downloads the tarball to the remote host. [`register`](https://docs.ansible.com/ansible/latest/playbook_guide/playbooks_variables.html#registering-variables) captures the result (`download_result.dest` = the downloaded path) for the next task.
- [`unarchive`](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/unarchive_module.html) with **`remote_src: yes`** extracts a file that already lives **on the target**, instead of copying one from the control machine.
- [`find`](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/find_module.html) locates the version-stamped directory so we don't have to hard-code the release number.
- The [`when:`](https://docs.ansible.com/ansible/latest/playbook_guide/playbooks_conditionals.html) conditional on `not stat_result.stat.exists` is what makes the play idempotent — if `/opt/nexus` already exists, these tasks are skipped.

![](./images/untar.png)

On a re-run, the guarded tasks are skipped:

![](./images/skip-renaming.png)

### Play 3 — Create the `nexus` user and set ownership

Nexus must **not** run as `root`. Create a dedicated `nexus` user/group and hand it ownership of the install and data directories.

```yaml
- name: Create nexus user to own nexus folder
  hosts: nexus
  tasks:
    - name: Ensure group nexus exists
      group:
        name: nexus
        state: present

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

> 📚 [`group`](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/group_module.html) and [`user`](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/user_module.html) create the account; [`file`](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/file_module.html) with `recurse: yes` applies ownership to a directory tree. `sonatype-work` holds Nexus's runtime data and must also be owned by `nexus`.

Run:
```sh
ansible-playbook deploy-nexus.yaml
```

Check folder ownership:
```sh
ls -l /opt
su - nexus
```

![](./images/folder-owner.png)

### Play 4 — Run Nexus as the `nexus` user

Nexus's launch script defaults to refusing to run as root. Set `run_as_user="nexus"` and start the service **as that user** via [privilege escalation](https://docs.ansible.com/ansible/latest/playbook_guide/become.html).

```yaml
- name: Start nexus with nexus user
  hosts: nexus
  become: True
  become_user: nexus
  tasks:
    - name: Set run_as_user nexus
      lineinfile:
        path: /opt/nexus/bin/nexus
        regexp: '^#?run_as_user='
        line: 'run_as_user="nexus"'

    - name: Start nexus
      command: /opt/nexus/bin/nexus start
```

Key config points (with docs):

- [`become: True` / `become_user: nexus`](https://docs.ansible.com/ansible/latest/playbook_guide/become.html) run this play's tasks **as the `nexus` user** rather than `root`.
- [`lineinfile`](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/lineinfile_module.html) edits a single line in place. The `regexp` `^#?run_as_user=` matches the setting whether it is commented (`#run_as_user=`) or already set, and replaces it with `line:`. Because it targets one specific line, re-running leaves the file unchanged — idempotent by design.

Run:
```sh
ansible-playbook deploy-nexus.yaml
```

Confirm the setting was written:
```sh
grep run_as_user /opt/nexus/bin/nexus
```

![](./images/run-as-user.png)

#### ⚠️ Out of memory on the 1 GB droplet

Starting Nexus on the 1 GB droplet fails — the JVM can't reserve its heap:

```sh
/opt/nexus/bin/nexus run
```

> There is insufficient memory for the Java Runtime Environment to continue

![](./images/insufficient-memory.png)

**Fix:** destroy the small droplet and create a larger one:

| Resource | Value |
| -------- | ----- |
| CPU      | Regular |
| vCPU     | 2 |
| RAM      | 4 GB |
| Disk     | 80 GB |

Replace the IP in `hosts` with the new droplet's address and re-run:

```sh
ansible-playbook deploy-nexus.yaml
```

Confirm the Nexus process is running:
```sh
ps aux | grep nexus
```

![](./images/check-nexus-process.png)

### Play 5 — Verify Nexus is running

Add a verification play that checks the process, waits for Nexus to finish booting, then confirms it is listening on a port.

To prove the check actually works, stop Nexus manually first:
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
    - debug: msg={{ app_status.stdout_lines }}

    - name: Wait for two minutes
      pause:
        minutes: 2

    - name: Check with netstat
      shell: netstat -plnt
      register: app_status
    - debug: msg={{ app_status.stdout_lines }}
```

Key config points (with docs):

- [`shell`](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/shell_module.html) is used here (not `command`) because `ps aux | grep nexus` needs a **pipe**, which only a shell provides.
- [`register`](https://docs.ansible.com/ansible/latest/playbook_guide/playbooks_variables.html#registering-variables) + [`debug`](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/debug_module.html) capture and print the command output so you can see it in the play recap.
- [`pause`](https://docs.ansible.com/ansible/latest/collections/ansible/builtin/pause_module.html) gives Nexus ~2 minutes to finish initializing before the port check, since `netstat -plnt` would otherwise run before the listener is up.

Run again:
```sh
ansible-playbook deploy-nexus.yaml
```

![](./images/nexus-running.png)
