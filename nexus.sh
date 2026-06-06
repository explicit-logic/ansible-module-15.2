apt-get update
apt install openjdk-8-jre-headless
apt install net-tools

cd /opt
wget https://download.sonatype.com/nexus/3/latest-linux-x86_64.tar.gz
tar -zxvf latest-unix.tar.gz

adduser nexus
chown -R nexus:nexus nexus
chown -R nexus:nexus sonatype-work

vim nexus/bin/nexus
run_as_user="nexus"

su - nexus
/opt/nexus/bin/nexus start

ps aux | grep nexus
netstat -lnpt
