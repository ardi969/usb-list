# usb-list

Daftar perangkat USB yang terhubung, dibaca langsung dari
`/sys/bus/usb/devices` — tanpa `lsusb`, tanpa `usbutils`, cuma Bash.
Read-only: tidak mengubah apa pun, hanya membaca sysfs.

Per perangkat ditampilkan: bus-device, ID `VID:PID`, kecepatan link
yang dinegosiasikan (low/full/high/super), class perangkat, driver
interface yang terikat, dan nama manufacturer + product. Nama
diindentasi mengikuti kedalaman hub, jadi kelihatan perangkat mana
nempel di hub mana. Flag `[HUB]`, `[REMOVABLE]`, dan
`[UNAUTHORIZED]` (perangkat yang diblokir USBGuard / belum
diauthorize kernel) ditandai di akhir baris.

## Install

```bash
git clone https://github.com/ardi969/usb-list
cd usb-list
chmod +x usb-list
# opsional: taruh di PATH
sudo cp usb-list /usr/local/bin/
```

Butuh Bash 4+ dan `awk` (standar di semua distro). Tidak butuh root —
atribut sysfs USB bisa dibaca user biasa.

## Contoh pakai

```console
$ usb-list
BUS-DEV  ID         SPEED        CLASS         DRIVER  DEVICE
1-1      1d6b:0002  480M high    hub           hub     Linux 6.8.0 xhci-hcd xHCI Host Controller [HUB]
1-2      05e3:0610  480M high    hub           hub       Genesys Logic USB2.0 Hub [HUB]
1-3      046d:c31c  12M full     hid           usbhid      Logitech Keyboard K120
1-4      046d:c52b  12M full     hid           usbhid      Logitech USB Receiver
2-1      1d6b:0003  5G super     hub           hub     Linux 6.8.0 xhci-hcd xHCI Host Controller [HUB]
2-2      0781:5581  5G super     mass-storage  uas       SanDisk Ultra [REMOVABLE]
6 USB device(s).
```

```bash
usb-list --no-hubs            # sembunyikan hub + root hub
usb-list --hubs-only          # hub saja
usb-list --match logitech     # cari nama / VID:PID / class / driver
usb-list --min-speed 480      # yang high-speed ke atas saja
usb-list --sort speed         # tercepat di atas (bus|speed|name)
usb-list --detail             # + versi USB, jumlah port, removable, ...
usb-list --serial             # tampilkan serial number (default disembunyikan)
usb-list --json               # output JSON (selalu array)
usb-list --quiet              # baris tabel saja, tanpa header/ringkasan
```

Contoh `--no-hubs --detail`:

```console
$ usb-list --no-hubs --detail
BUS-DEV  ID         SPEED        CLASS         DRIVER  DEVICE
1-3      046d:c31c  12M full     hid           usbhid      Logitech Keyboard K120
                                                           sysfs 1-1.2
1-4      046d:c52b  12M full     hid           usbhid      Logitech USB Receiver
                                                           sysfs 1-1.4
2-2      0781:5581  5G super     mass-storage  uas       SanDisk Ultra [REMOVABLE]
                                                         sysfs 2-1, USB 3.00, removable
3 of 6 USB device(s) shown.
```

## Catatan

- **Serial number disembunyikan secara default** (di tabel maupun
  JSON) karena sering dipakai sebagai identifier unik perangkat.
  Pakai `--serial` kalau memang butuh.
- Nama perangkat berasal dari string descriptor manufacturer/product
  perangkat itu sendiri. Perangkat tanpa string ditampilkan sebagai
  `(unnamed device)`; `usb-list` tidak membawa database VID:PID
  seperti `lsusb` (itu file `usb.ids` yang besar).
- `SPEED` adalah kecepatan link yang dinegosiasikan, bukan
  throughput nyata. Flash drive USB 3 yang nempel di hub USB 2 akan
  tampil `480M high` — itu justru gunanya: kelihatan bottleneck-nya.
- `DRIVER` digabung dari semua interface perangkat (didedup), misal
  `usb-storage,uas` untuk storage dengan dua interface.
- Warna aktif otomatis di terminal (`--color`/`--no-color`,
  menghormati `NO_COLOR`): kecepatan super hijau, `UNAUTHORIZED`
  merah.
- `--sysfs DIR` membaca dari direktori lain — berguna buat snapshot
  sysfs atau testing.
- Exit code: `0` ada perangkat ditampilkan, `1` tidak ada yang
  cocok/tidak ada perangkat, `2` salah pakai atau direktori sysfs
  tidak ada. Jadi bisa dipakai di script:
  `usb-list --match 0781 >/dev/null && echo "flash drive nempel"`.

## Testing

```bash
bash tests/smoke.sh
```

58 assertion terhadap fixture sysfs (root hub, hub eksternal, flash
drive di belakang hub dengan dua interface, keyboard unauthorized,
perangkat vendor tanpa nama/speed/driver): label kecepatan, nama
class, dedup driver, indentasi pohon hub, flag, serial
tersembunyi/terbuka, filter match/no-hubs/hubs-only/min-speed,
sort, JSON valid + null, warna, exit code 0/1/2.

Catatan jujur: VM tempat project ini dibangun tidak punya perangkat
USB sama sekali (`/sys/bus/usb/devices` kosong), jadi output contoh
di atas berasal dari fixture sysfs realistis, dan jalur baca sysfs
asli terverifikasi hanya sebatas "tidak crash, exit 1 dengan pesan
benar" di mesin tanpa USB. Atribut yang dibaca (`idVendor`,
`speed`, `bDeviceClass`, symlink `driver` per interface, dst.)
adalah atribut sysfs USB standar kernel.

## License

MIT — lihat [LICENSE](LICENSE).
