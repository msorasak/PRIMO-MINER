# PRIMO-MINER
Primo ARM Miner Auto Installer
#######

termux-setup-storage && \
while [ ! -w /sdcard/Download ]; do sleep 2; done && \
cd /sdcard/Download && \
BASE="https://github.com/msorasak/PRIMO-MINER/releases/download/v2.6-ssl" && \
curl -fL --retry 3 "$BASE/PRIMO-V2.6-SSL-MASTER.tar.gz" -o PRIMO-V2.6-SSL-MASTER.tar.gz && \
curl -fL --retry 3 "$BASE/PRIMO-V2.6-SSL-MASTER.sha256" -o PRIMO-V2.6-SSL-MASTER.sha256 && \
curl -fL --retry 3 "$BASE/restore-primo-v2.6-ssl.sh" -o restore-primo-v2.6-ssl.sh && \
sha256sum -c PRIMO-V2.6-SSL-MASTER.sha256 && \
bash restore-primo-v2.6-ssl.sh
