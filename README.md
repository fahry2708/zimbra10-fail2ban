# zimbra10-fail2ban

Filter, jail, dan action Fail2Ban untuk server **Zimbra 10.x** dan **SSH**.
Diuji di Zimbra 10.1.14 FOSS, Ubuntu 22.04, fail2ban 0.11.2.

| Jail          | Sumber log                    | Yang diblok                                                                       |
|---------------|-------------------------------|-----------------------------------------------------------------------------------|
| `zimbra-smtp` | `/var/log/zimbra.log`         | Brute-force SMTP AUTH di port 25, 465 (smtps), dan 587 (submission)               |
| `zimbra-web`  | `/opt/zimbra/log/mailbox.log` | Login gagal di webmail, admin console (7071), dan SOAP                            |
| `sshd`        | systemd journal               | Brute-force/scan SSH: password salah, user tidak dikenal, koneksi putus `[preauth]` |

IP diblok dengan route `unreachable` (`action.d/route.conf`), tanpa iptables.

| Jail          | maxretry | findtime | bantime |
|---------------|----------|----------|---------|
| `zimbra-smtp` | 3        | 24 jam   | 24 jam  |
| `zimbra-web`  | 5        | 24 jam   | 24 jam  |
| `sshd`        | 5        | 1 jam    | 7 hari  |

## Kenapa repo ini ada

Filter lama yang beredar **tidak menangkap apa pun** di Zimbra 10 (`fail2ban-regex` mendapat 0 match):

- `zimbra-smtp` hanya cocok dengan `postfix/smtpd` dan `postfix/submission/smtpd`, padahal brute-force datang lewat port 465 (`postfix/smtps/smtpd`).
- `zimbra-web` mencari `WARN ... authentication failed ... ip=`, padahal Zimbra 10 menulis `INFO [...oip=IP;...] SoapEngine - handler exception: authentication failed for [...]`, dengan IP di depan pesan.

## 1. Prasyarat: install fail2ban (manual)

Repo ini **tidak** meng-install fail2ban. Install dulu secara manual di server Zimbra:

```bash
apt update
apt install -y fail2ban python3-systemd iproute2 git
systemctl enable --now fail2ban
fail2ban-client version      # pastikan jalan (diuji di 0.11.2)
fail2ban-client status
```

- `python3-systemd` dibutuhkan jail `sshd`, karena jail itu membaca systemd journal (`backend = systemd`).
- Pastikan log Zimbra ada: `/var/log/zimbra.log` (dari syslog/rsyslog) dan `/opt/zimbra/log/mailbox.log`.

## 2. Deploy

Jalankan di server Zimbra sebagai root:

```bash
git clone https://github.com/fahry2708/zimbra10-fail2ban.git
cd zimbra10-fail2ban

# Wajib: whitelist IP admin / jump host / monitoring supaya tidak ikut ter-ban
IGNOREIP="192.0.2.10 203.0.113.5" ./install.sh --dry-run   # test + preview, tidak mengubah apa pun
IGNOREIP="192.0.2.10 203.0.113.5" ./install.sh             # pasang + reload
```

`install.sh` melakukan:

1. Menjalankan `tests/run.sh`. Kalau ada test yang gagal, install dibatalkan.
2. Menguji filter terhadap log live dan menampilkan jumlah baris yang match.
3. Mem-backup file yang akan diganti ke `*.bak-TIMESTAMP`, lalu memasangnya ke `/etc/fail2ban/`.
4. Menulis `/etc/fail2ban/jail.d/00-ignoreip.local` berisi `127.0.0.1/8 ::1`, **IP sesi SSH kamu saat ini** (otomatis), dan isi `IGNOREIP`.
5. Menjalankan `fail2ban-client -t`, lalu `fail2ban-client reload`, lalu menampilkan status jail.

## 3. Cek setelah deploy

```bash
fail2ban-client status zimbra-smtp
fail2ban-client status zimbra-web
fail2ban-client status sshd
fail2ban-client get sshd ignoreip
ip route show type unreachable          # IP yang sedang diblok
```

## Struktur

```
filter.d/zimbra-smtp.conf   filter SASL auth gagal (Postfix)
filter.d/zimbra-web.conf    filter login gagal di mailbox.log
action.d/route.conf         ban via ip route unreachable
jail.d/zimbra.local         jail zimbra-smtp + zimbra-web
jail.d/sshd.local           jail sshd (filter sshd bawaan, mode aggressive)
tests/                      contoh log + tests/run.sh
install.sh                  test, backup, pasang, whitelist, cek config, reload
```

## Test

```bash
./tests/run.sh
fail2ban-regex /var/log/zimbra.log filter.d/zimbra-smtp.conf
fail2ban-regex /opt/zimbra/log/mailbox.log filter.d/zimbra-web.conf
fail2ban-regex systemd-journal 'sshd[mode=aggressive]'
```

## Catatan

- **Whitelist dulu sebelum deploy.** Jail `sshd` memakai `mode = aggressive`, yang juga menghitung koneksi putus `[preauth]`. Klien yang menawarkan key yang ditolak (misalnya key `ssh-rsa` lama) bisa ikut terhitung. Tanpa whitelist, IP admin bisa ter-ban.
- Kalau `[sshd]` sudah didefinisikan di file lain (misalnya `defaults-debian.conf`), `jail.d/sshd.local` dibaca paling akhir dan menimpa setting yang sama.
- `zimbra-web` mengabaikan baris dengan `oproto=smtp;`, karena login gagal lewat SMTP sudah dihitung oleh `zimbra-smtp`. Dari setiap event hanya baris `SoapEngine` yang dihitung, supaya satu percobaan tidak tercatat dua kali.
- Fail2ban hanya membaca baris log **baru** setelah reload. Percobaan lama tidak menyebabkan ban.
- Unban manual: `fail2ban-client set <jail> unbanip <IP>`.
- Rollback: kembalikan file `*.bak-TIMESTAMP` di `/etc/fail2ban/`, hapus `jail.d/sshd.local` dan `jail.d/00-ignoreip.local`, lalu `fail2ban-client reload`.
