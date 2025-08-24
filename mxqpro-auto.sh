#!/usr/bin/env bash
set -euo pipefail

# ==========================
# CONFIGURAÇÕES EDITÁVEIS
# ==========================
TARGET_USER="user"
NEW_ROOT_PASS="bemtevi"
NEW_USER_PASS="bemtevi"

# Papel de parede
SET_WALLPAPER="yes"            # yes|no
DESKTOP_ENV="xfce"             # suporte: xfce
WALLPAPER_BASENAMES=("wallpaper.jpg" "wallpaper/wallpaper.jpg")
WALLPAPER_INSTALL_PATH="/usr/share/backgrounds/wallpaper.jpg"

# Pacotes
LANG_PACKS=(language-pack-pt language-pack-pt-base language-pack-gnome-pt language-pack-gnome-pt-base)
PKG_META_CANDIDATOS=("kde-edu")
PKGS_EDU=(kalzium kig kmplot ktouch kturtle cantor kalgebra kanagram marble kgeography kiten klettres parley rocs scratch3 scratch)

# Log
LOG="/var/log/mxqpro_setup.log"
mkdir -p "$(dirname "$LOG")"; touch "$LOG"; chmod 600 "$LOG"

# ==========================
step(){ echo -e "\n==> $*"; }
ok(){   echo "✔ $*"; }
warn(){ echo "• $*"; }
err(){  echo "✖ $*"; }

# Reexecuta como root
if [[ $EUID -ne 0 ]]; then exec sudo -E bash "$0" "$@"; fi

command -v apt-get >/dev/null || { err "APT não encontrado"; exit 1; }

# ---------- utilidades ----------
pkg_disponivel(){ apt-cache show "$1" >/dev/null 2>&1; }
instala_pacote(){
  local p="$1"
  if pkg_disponivel "$p"; then
    if DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$p" >>"$LOG" 2>&1; then
      ok "Instalado: $p"
    else
      err "Falha: $p (veja $LOG)"
    fi
  else
    warn "Indisponível: $p"
  fi
}

# ---------- pwquality relax/restore ----------
linha_pwq="# ajustes temporários para facilitar senha (serão comentados ao final)"
afrouxa_pwquality(){
  local f=/etc/security/pwquality.conf
  step "Ajustando política de senha (temporário)"
  cp -a "$f" "${f}.bak.$(date +%F-%H%M%S)" 2>/dev/null || true
  {
    echo "$linha_pwq"
    echo "enforcing=0"
    echo "minlen=1"
    echo "difok=0"
    echo "dcredit=0"
    echo "ucredit=0"
    echo "lcredit=0"
    echo "ocredit=0"
  } >> "$f"
  ok "Política relaxada"
}
restaura_pwquality(){
  local f=/etc/security/pwquality.conf
  step "Restaurando política de senha"
  sed -i -E "s/^\s*(enforcing|minlen|difok|dcredit|ucredit|lcredit|ocredit)\s*=/# \0/" "$f" || true
  grep -q "^$linha_pwq$" "$f" && sed -i "s/^$linha_pwq$/# $linha_pwq/" "$f"
  ok "Política comentada"
}

troca_senha(){ echo "$1:$2" | chpasswd && ok "Senha de $1 alterada"; }

garante_locale_ptbr(){
  step "Configurando locale pt_BR.UTF-8"
  sed -i -E 's/^#?\s*pt_BR.UTF-8/pt_BR.UTF-8/' /etc/locale.gen || echo "pt_BR.UTF-8 UTF-8" >> /etc/locale.gen
  locale-gen pt_BR.UTF-8 >>"$LOG" 2>&1
  update-locale LANG=pt_BR.UTF-8 LANGUAGE="pt_BR:pt:en" LC_ALL=pt_BR.UTF-8
  printf 'LANG=pt_BR.UTF-8\nLANGUAGE=pt_BR:pt:en\nLC_ALL=pt_BR.UTF-8\n' > /etc/default/locale
  ok "Locale definido"
}

# ---------- localizar wallpaper no cartão ----------
find_wallpaper_source(){
  # 1) ao lado do script
  local script_dir; script_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
  for cand in "${WALLPAPER_BASENAMES[@]}"; do
    if [[ -f "$script_dir/$cand" ]]; then echo "$script_dir/$cand"; return 0; fi
  done
  # 2) auto-montados: /media/*/*/wallpaper(.jpg)
  for base in "${WALLPAPER_BASENAMES[@]}"; do
    for f in /media/*/*/"$base"; do
      [[ -f "$f" ]] && { echo "$f"; return 0; }
    done
  done
  # 3) manual mount comum (se o admin montou em /mnt/usb)
  for base in "${WALLPAPER_BASENAMES[@]}"; do
    [[ -f "/mnt/usb/$base" ]] && { echo "/mnt/usb/$base"; return 0; }
  done
  return 1
}

configura_wallpaper_xfce(){
  step "Configurando papel de parede (XFCE)"
  local src
  if ! src="$(find_wallpaper_source)"; then
    warn "Wallpaper não encontrado no cartão (procurei por: ${WALLPAPER_BASENAMES[*]}). Pulando."
    return
  fi
  mkdir -p "$(dirname "$WALLPAPER_INSTALL_PATH")"
  install -m 644 "$src" "$WALLPAPER_INSTALL_PATH"

  cat >/usr/local/bin/set-wallpaper-xfce.sh <<'EOS'
#!/usr/bin/env bash
IMG="/usr/share/backgrounds/wallpaper.jpg"
for p in $(xfconf-query -c xfce4-desktop -l | grep last-image); do
  xfconf-query -c xfce4-desktop -p "$p" -s "$IMG"
done
for p in $(xfconf-query -c xfce4-desktop -l | grep image-style); do
  xfconf-query -c xfce4-desktop -p "$p" -s 5
done
EOS
  chmod +x /usr/local/bin/set-wallpaper-xfce.sh

  cat >/etc/xdg/autostart/set-wallpaper-xfce.desktop <<'EOS'
[Desktop Entry]
Type=Application
Name=Set System Wallpaper (XFCE)
Exec=/usr/local/bin/set-wallpaper-xfce.sh
OnlyShowIn=XFCE;
X-GNOME-Autostart-enabled=true
EOS
  ok "Wallpaper pronto; aplica no próximo login"
}

# ---------- execução ----------
step "Atualizando índices APT"
# apt-get update -y -qq >>"$LOG" 2>&1; ok "APT atualizado"

# Senhas root/user
afrouxa_pwquality
step "Alterando senhas (root e ${TARGET_USER})"
passwd -S root | grep -q " L " && passwd -u root || true
getent passwd root | grep -qE ':/usr/sbin/nologin$' && chsh -s /bin/bash root || true
troca_senha root "$NEW_ROOT_PASS"
troca_senha "$TARGET_USER" "$NEW_USER_PASS"
restaura_pwquality

# Idioma/locale
step "Instalando pacotes de idioma"
for p in "${LANG_PACKS[@]}"; do instala_pacote "$p"; done
garante_locale_ptbr

# KDE-Edu + apps
step "Instalando metapacote KDE-Edu (se existir)"
for m in "${PKG_META_CANDIDATOS[@]}"; do instala_pacote "$m" && break || true; done
step "Instalando aplicativos educacionais"
for p in "${PKGS_EDU[@]}"; do instala_pacote "$p"; done

# Wallpaper do cartão
if [[ "$SET_WALLPAPER" == "yes" && "$DESKTOP_ENV" == "xfce" ]]; then
  # suporte a exFAT/NTFS caso precise ler do cartão
  instala_pacote exfatprogs || true
  instala_pacote ntfs-3g || true
  configura_wallpaper_xfce
fi

step "Concluído. Reinicie para aplicar completamente o idioma."
ok   "Log detalhado: $LOG"
exit 0
