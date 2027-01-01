#!/usr/bin/env bash
# construir-rumisos.sh - genera la ISO de rumisOS (base Ubuntu 24.04 LTS, amd64)
# Uso, en un Ubuntu 24.04 con internet y ~25 GB libres:
#   sudo bash construir-rumisos.sh
set -euo pipefail

# ---------- Personalizacion ----------
NOMBRE="rumisOS"
VERSION="1.0"
SUITE="noble"
ZONA="America/Argentina/Buenos_Aires"
IDIOMA="es_AR.UTF-8"
TECLADO="latam"
# Programas extra: agrega o quita lo que quieras
APPS="libreoffice-writer libreoffice-calc libreoffice-impress libreoffice-gtk3 libreoffice-l10n-es vlc gimp git curl htop gparted"
# -------------------------------------

TRABAJO="${TRABAJO:-/var/tmp/rumisos}"
RAIZ="$TRABAJO/raiz"
ISO="$TRABAJO/iso"
SALIDA="$PWD/$NOMBRE-$VERSION-amd64.iso"
MIRROR="http://archive.ubuntu.com/ubuntu"

[[ $EUID -eq 0 ]] || { echo "Ejecutalo con sudo."; exit 1; }
[[ $(dpkg --print-architecture) == amd64 ]] || { echo "Se necesita un equipo amd64."; exit 1; }

desmontar() {
  local m
  for m in run sys proc dev; do
    if mountpoint -q "$RAIZ/$m"; then umount -R "$RAIZ/$m" || umount -lR "$RAIZ/$m"; fi
  done
}
trap desmontar EXIT

echo "==> 1/6 Instalando herramientas"
apt-get update
apt-get install -y debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin grub-common mtools dosfstools curl

echo "==> 2/6 Creando el sistema base"
desmontar
if grep -q " $RAIZ/" /proc/mounts; then echo "Quedaron montajes en $RAIZ; reinicia."; exit 1; fi
rm -rf --one-file-system "$TRABAJO"
mkdir -p "$RAIZ" "$ISO/casper" "$ISO/boot/grub" "$ISO/.disk"
debootstrap --arch=amd64 "$SUITE" "$RAIZ" "$MIRROR"

cat > "$RAIZ/etc/apt/sources.list" <<EOF
deb $MIRROR $SUITE main restricted universe multiverse
deb $MIRROR $SUITE-updates main restricted universe multiverse
deb http://security.ubuntu.com/ubuntu $SUITE-security main restricted universe multiverse
EOF

# Firefox desde el repositorio de Mozilla (el de Ubuntu es un snap y falla aca)
mkdir -p "$RAIZ/etc/apt/keyrings"
curl -fsSL https://packages.mozilla.org/apt/repo-signing-key.gpg -o "$RAIZ/etc/apt/keyrings/mozilla.asc"
echo "deb [signed-by=/etc/apt/keyrings/mozilla.asc] https://packages.mozilla.org/apt mozilla main" \
  > "$RAIZ/etc/apt/sources.list.d/mozilla.list"
printf 'Package: firefox*\nPin: origin packages.mozilla.org\nPin-Priority: 1001\n' \
  > "$RAIZ/etc/apt/preferences.d/mozilla"

for m in dev proc sys run; do mkdir -p "$RAIZ/$m"; done
mount --rbind /dev "$RAIZ/dev"; mount --make-rslave "$RAIZ/dev"
mount -t proc proc "$RAIZ/proc"
mount --rbind /sys "$RAIZ/sys"; mount --make-rslave "$RAIZ/sys"
mount -t tmpfs tmpfs "$RAIZ/run"
rm -f "$RAIZ/etc/resolv.conf"
cp -L /etc/resolv.conf "$RAIZ/etc/resolv.conf"
printf '#!/bin/sh\nexit 101\n' > "$RAIZ/usr/sbin/policy-rc.d"
chmod +x "$RAIZ/usr/sbin/policy-rc.d"

echo "==> 3/6 Instalando kernel, escritorio y programas (tarda bastante)"
chroot "$RAIZ" /usr/bin/env DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 bash -euo pipefail <<EOF
apt-get update
apt-get -y full-upgrade
apt-get install -y linux-generic casper initramfs-tools locales \
  grub-pc grub-efi-amd64-signed shim-signed efibootmgr os-prober
apt-get install -y xubuntu-desktop-minimal lightdm network-manager sudo \
  language-pack-es language-pack-gnome-es calamares \
  qml-module-qtquick2 firefox firefox-l10n-es-ar $APPS
locale-gen $IDIOMA
update-locale LANG=$IDIOMA
ln -sf /usr/share/zoneinfo/$ZONA /etc/localtime
echo $ZONA > /etc/timezone
sed -i 's/^XKBLAYOUT=.*/XKBLAYOUT="$TECLADO"/' /etc/default/keyboard
EOF

echo "==> 4/6 Poniendo la identidad de $NOMBRE"
sed -i "s/^PRETTY_NAME=.*/PRETTY_NAME=\"$NOMBRE $VERSION\"/; s/^NAME=.*/NAME=\"$NOMBRE\"/" "$RAIZ/usr/lib/os-release"
sed -i "s/^DISTRIB_DESCRIPTION=.*/DISTRIB_DESCRIPTION=\"$NOMBRE $VERSION\"/" "$RAIZ/etc/lsb-release"
echo "$NOMBRE $VERSION \\n \\l" > "$RAIZ/etc/issue"
echo "rumisos" > "$RAIZ/etc/hostname"
mkdir -p "$RAIZ/etc/default/grub.d"
echo "GRUB_DISTRIBUTOR=\"$NOMBRE\"" > "$RAIZ/etc/default/grub.d/99-rumisos.cfg"
cat > "$RAIZ/etc/netplan/01-network-manager.yaml" <<'EOF'
network:
  version: 2
  renderer: NetworkManager
EOF
chmod 600 "$RAIZ/etc/netplan/01-network-manager.yaml"
cat > "$RAIZ/etc/casper.conf" <<EOF
export USERNAME="rumis"
export USERFULLNAME="Usuario $NOMBRE"
export HOST="rumisos"
export BUILD_SYSTEM="Ubuntu"
export FLAVOUR="$NOMBRE"
EOF

# Logo y fondo de pantalla
mkdir -p "$RAIZ/usr/share/backgrounds/rumisos" "$RAIZ/etc/calamares/branding/rumisos" "$RAIZ/etc/calamares/modules"
cat > "$RAIZ/usr/share/backgrounds/rumisos/fondo.svg" <<EOF
<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080">
  <rect width="1920" height="1080" fill="#14213d"/>
  <path d="M0 1080 L600 560 L960 860 L1300 480 L1920 1080 Z" fill="#1f3a5f"/>
  <text x="960" y="320" font-family="sans-serif" font-size="110" fill="#fca311" text-anchor="middle">$NOMBRE</text>
</svg>
EOF
cat > "$RAIZ/etc/calamares/branding/rumisos/logo.svg" <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128">
  <rect width="128" height="128" rx="24" fill="#14213d"/>
  <text x="64" y="94" font-family="sans-serif" font-size="90" fill="#fca311" text-anchor="middle">R</text>
</svg>
EOF

cat > "$RAIZ/usr/local/bin/rumisos-fondo" <<'EOF'
#!/bin/sh
# Pone el fondo de rumisOS solo en el primer inicio de cada usuario
marca="$HOME/.config/rumisos-fondo-listo"
[ -e "$marca" ] && exit 0
sleep 4
for p in $(xfconf-query -c xfce4-desktop -l | grep last-image); do
  xfconf-query -c xfce4-desktop -p "$p" -s /usr/share/backgrounds/rumisos/fondo.svg
done
mkdir -p "$HOME/.config" && touch "$marca"
EOF
chmod +x "$RAIZ/usr/local/bin/rumisos-fondo"
cat > "$RAIZ/etc/xdg/autostart/rumisos-fondo.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Fondo rumisOS
Exec=/usr/local/bin/rumisos-fondo
OnlyShowIn=XFCE;
EOF

# ---------- Instalador (Calamares) ----------
C="$RAIZ/etc/calamares"
cat > "$C/settings.conf" <<'EOF'
---
modules-search: [ local ]
instances:
- id: limpiar
  module: shellprocess
  config: limpiar.conf
sequence:
- show: [ welcome, locale, keyboard, partition, users, summary ]
- exec: [ partition, mount, unpackfs, machineid, fstab, locale, keyboard, localecfg,
          shellprocess@limpiar, users, displaymanager, networkcfg, hwclock,
          grubcfg, bootloader, umount ]
- show: [ finished ]
branding: rumisos
prompt-install: true
dont-chroot: false
EOF

cat > "$C/branding/rumisos/branding.desc" <<EOF
---
componentName: rumisos
welcomeStyleCalamares: false
welcomeExpandingLogo: true
strings:
  productName: "$NOMBRE"
  shortProductName: "$NOMBRE"
  version: "$VERSION"
  shortVersion: "$VERSION"
  versionedName: "$NOMBRE $VERSION"
  shortVersionedName: "$NOMBRE $VERSION"
  bootloaderEntryName: "$NOMBRE"
images:
  productLogo: "logo.svg"
  productIcon: "logo.svg"
slideshow: "show.qml"
slideshowAPI: 2
style:
  SidebarBackground: "#14213d"
  SidebarText: "#ffffff"
  SidebarTextCurrent: "#14213d"
  SidebarBackgroundCurrent: "#fca311"
EOF

cat > "$C/branding/rumisos/show.qml" <<EOF
import QtQuick 2.0
import calamares.slideshow 1.0
Presentation {
    id: presentation
    Slide {
        Text { anchors.centerIn: parent; font.pixelSize: 28; text: "Instalando $NOMBRE..." }
    }
}
EOF

cat > "$C/modules/welcome.conf" <<'EOF'
---
showSupportUrl: false
showKnownIssuesUrl: false
showReleaseNotesUrl: false
requirements:
  requiredStorage: 20
  requiredRam: 2.0
  check: [ storage, ram, root ]
  required: [ storage, ram, root ]
EOF
cat > "$C/modules/locale.conf" <<EOF
---
region: "America"
zone: "Argentina/Buenos_Aires"
EOF
cat > "$C/modules/partition.conf" <<'EOF'
---
efi:
  mountPoint: "/boot/efi"
  recommendedSize: 512MiB
userSwapChoices: [ none, file ]
initialSwapChoice: file
defaultFileSystemType: "ext4"
enableLuksAutomatedPartitioning: false
EOF
cat > "$C/modules/mount.conf" <<'EOF'
---
extraMounts:
  - { device: proc, fs: proc, mountPoint: /proc }
  - { device: sys, fs: sysfs, mountPoint: /sys }
  - { device: /dev, mountPoint: /dev, options: [ bind ] }
  - { device: tmpfs, fs: tmpfs, mountPoint: /run }
  - { device: /run/udev, mountPoint: /run/udev, options: [ bind ] }
  - { device: efivarfs, fs: efivarfs, mountPoint: /sys/firmware/efi/efivars, efi: true }
EOF
cat > "$C/modules/unpackfs.conf" <<'EOF'
---
unpack:
  - source: "/cdrom/casper/filesystem.squashfs"
    sourcefs: "squashfs"
    destination: ""
EOF
cat > "$C/modules/fstab.conf" <<'EOF'
---
crypttabOptions: luks
tmpOptions: {}
EOF
cat > "$C/modules/limpiar.conf" <<'EOF'
---
dontChroot: false
timeout: 600
script:
  - "rm -f /etc/skel/Desktop/instalar-rumisos.desktop /usr/share/applications/instalar-rumisos.desktop"
  - "DEBIAN_FRONTEND=noninteractive apt-get purge -y casper calamares"
  - "update-initramfs -u -k all"
EOF
cat > "$C/modules/users.conf" <<'EOF'
---
defaultGroups: [ adm, cdrom, sudo, dip, plugdev, users, lpadmin ]
sudoersGroup: sudo
setRootPassword: false
doAutologin: false
userShell: /bin/bash
passwordRequirements:
  minLength: 6
EOF
cat > "$C/modules/displaymanager.conf" <<'EOF'
---
displaymanagers: [ lightdm ]
basicSetup: false
EOF
# efiBootloaderId debe ser "ubuntu": el GRUB firmado busca su config ahi
cat > "$C/modules/bootloader.conf" <<'EOF'
---
efiBootLoader: "grub"
grubInstall: "grub-install"
grubMkconfig: "grub-mkconfig"
grubCfg: "/boot/grub/grub.cfg"
grubProbe: "grub-probe"
efiBootMgr: "efibootmgr"
efiBootloaderId: "ubuntu"
installEFIFallback: true
EOF
cat > "$C/modules/grubcfg.conf" <<'EOF'
---
overwrite: false
keepDistributor: true
EOF

mkdir -p "$RAIZ/etc/skel/Desktop"
cat > "$RAIZ/usr/share/applications/instalar-rumisos.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Instalar $NOMBRE
Exec=sudo -E calamares
Icon=system-software-install
Terminal=false
Categories=System;
EOF
cp "$RAIZ/usr/share/applications/instalar-rumisos.desktop" "$RAIZ/etc/skel/Desktop/"
chmod +x "$RAIZ/etc/skel/Desktop/instalar-rumisos.desktop"

echo "==> 5/6 Comprimiendo el sistema"
chroot "$RAIZ" update-initramfs -u -k all
chroot "$RAIZ" apt-get clean
rm -f "$RAIZ/usr/sbin/policy-rc.d" "$RAIZ/etc/resolv.conf"
ln -s ../run/systemd/resolve/stub-resolv.conf "$RAIZ/etc/resolv.conf"
: > "$RAIZ/etc/machine-id"
rm -rf "${RAIZ:?}"/tmp/*
desmontar

cp "$(ls -v "$RAIZ"/boot/vmlinuz-* | tail -1)" "$ISO/casper/vmlinuz"
cp "$(ls -v "$RAIZ"/boot/initrd.img-* | tail -1)" "$ISO/casper/initrd"
mksquashfs "$RAIZ" "$ISO/casper/filesystem.squashfs" -comp xz -Xbcj x86 -b 1M -noappend
du -sx --block-size=1 "$RAIZ" | cut -f1 > "$ISO/casper/filesystem.size"
echo "$NOMBRE $VERSION - amd64" > "$ISO/.disk/info"
touch "$ISO/rumisos"

ARRANQUE="boot=casper locale=$IDIOMA keyboard-configuration/layoutcode=$TECLADO"
cat > "$ISO/boot/grub/grub.cfg" <<EOF
search --set=root --file /rumisos
set default=0
set timeout=10
menuentry "Probar o instalar $NOMBRE" {
  linux /casper/vmlinuz $ARRANQUE quiet splash ---
  initrd /casper/initrd
}
menuentry "$NOMBRE (graficos seguros)" {
  linux /casper/vmlinuz $ARRANQUE nomodeset ---
  initrd /casper/initrd
}
EOF

echo "==> 6/6 Generando la ISO"
grub-mkrescue -o "$SALIDA" "$ISO" -- -volid RUMISOS
( cd "$(dirname "$SALIDA")" && sha256sum "$(basename "$SALIDA")" > "$(basename "$SALIDA").sha256" )
echo "LISTO: $SALIDA"
