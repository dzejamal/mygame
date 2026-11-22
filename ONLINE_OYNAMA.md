# Arkadaşlarla online oynama (Tailscale ile)

Oyun ENet (UDP, port **6789**) kullanır. Router ayarı yapmadan oynamanın en kolay yolu Tailscale.

## 1. Kurulum (herkes)
1. https://tailscale.com/download adresinden Tailscale'i kur, giriş yap.
2. Arkadaşların seninle **aynı ağda** olmalı: Tailscale yönetim panelinden (login.tailscale.com) onları davet et
   ya da senin bilgisayarını (Machines → ... → Share) onlarla paylaş.
3. Herkeste oyunun **aynı sürümü** (aynı .lua dosyaları) ve LÖVE 11.x olmalı.

## 2. Host (oyunu kuran kişi)
1. Fedora güvenlik duvarında Tailscale'e izin ver (bir kez):
   ```
   sudo firewall-cmd --permanent --zone=trusted --add-interface=tailscale0
   sudo firewall-cmd --reload
   ```
   (ya da sadece portu aç: `sudo firewall-cmd --permanent --add-port=6789/udp && sudo firewall-cmd --reload`)
2. IP adresini öğren: `tailscale ip -4`  → örn. `100.101.102.103`
3. Oyunu aç: `love .` → **HOST** → takma ad + harita adı → **START HOSTING**.
   (Terminalden: `love . host Jamal dunya1`)
4. IP adresini arkadaşlarına ver.

## 3. Katılan oyuncu
1. `love .` → **JOIN** → takma ad + host'un IP'si → **CONNECT**.
   (Terminalden: `love . client Ali 100.101.102.103`)
2. Aynı takma adla iki kişi giremez. Bağlanamazsa 10 saniye sonra menüye dönüp nedenini yazar.

## Oyun içi
- **F10**: ana menüye dön (host isen harita kaydedilir, diğerleri bağlantısı kopup menüye döner).
- Bağlanırken **Esc**: vazgeç.
- Sağ üst köşe: client'ta `ping`, host'ta oyuncu sayısı.

## Sorun giderme
- "Could not connect": host oyunu açık mı? `tailscale status` ile ikiniz de görünüyor musunuz? Güvenlik duvarı adımı yapıldı mı?
- "UDP port 6789 is busy": aynı bilgisayarda oyunun başka kopyası açık.
- Aynı bilgisayarda iki kopya denemek için: biri host, diğeri `love . client Ali localhost`.
- Port değiştirmek için `network.lua` içindeki `network.PORT` değerini (hem host hem client'ta) değiştir;
  katılırken `IP:port` yazabilirsin (örn. `100.101.102.103:7000`).
- İnternetten (Tailscale'siz) oynamak için router'da UDP 6789'u host bilgisayarına yönlendirmek gerekir; önerilmez.
