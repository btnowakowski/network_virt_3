---
title: "Wdrożenie systemu Wazuh w środowisku Docker na Ubuntu Server - sprawozdanie z ćwiczenia"
author:
  - "Bartosz Nowakowski 141961"
  # - "Imię Nazwisko Numer Albumu"
  # - "Imię Nazwisko Numer Albumu"
date: "12.12.2026"
lang: pl
---

## Środowisko

Ćwiczenie wykonano 12.12.2026 na dwóch maszynach wirtualnych VirtualBox 7.2 uruchomionych na komputerze z procesorem Apple Silicon. Obie maszyny mają dwie karty sieciowe: NAT (dostęp do Internetu) oraz kartę w sieci laboratoryjnej host-only 192.168.56.0/24.

| Maszyna | Rola | Adres IP | Zasoby | System |
| --- | --- | --- | --- | --- |
| wazuh-srv | Docker + Wazuh (Manager, Indexer, Dashboard) | 192.168.56.10 | 4 vCPU, 8 GB RAM, 50 GB dysku | Ubuntu Server 24.04.5 LTS, arm64 |
| agent01 | Monitorowany serwer z agentem Wazuh | 192.168.56.20 | 1 vCPU, 2 GB RAM, 20 GB dysku | Ubuntu Server 24.04.5 LTS, arm64 |

## Etap 1. Przygotowanie Ubuntu Server

```bash
ssh student@192.168.56.10
hostnamectl
lscpu
free -h
df -h
ip -br addr
```

Wynik (skrócony):

```text
 Static hostname: wazuh-srv
Operating System: Ubuntu 24.04.5 LTS
          Kernel: Linux 6.8.0-147-generic
    Architecture: arm64

Architecture:        aarch64
CPU(s):              4

               total        used        free      shared  buff/cache   available
Mem:           7.6Gi       322Mi       7.1Gi       4.7Mi       355Mi       7.3Gi
Swap:             0B          0B          0B

Filesystem      Size  Used Avail Use% Mounted on
/dev/sda1        48G  1.8G   46G   4% /
/dev/sda16      891M   61M  768M   8% /boot

lo               UNKNOWN        127.0.0.1/8 ::1/128
enp0s8           UP             10.0.2.15/24          (NAT)
enp0s9           UP             192.168.56.10/24      (sieć laboratoryjna)
```

System zaktualizowano i doinstalowano narzędzia. Aktualizacja objęła 130 pakietów, a `git`, `curl` i `ca-certificates` były już zainstalowane.

```bash
sudo apt update
sudo apt upgrade -y
sudo apt install -y git curl ca-certificates
```

Parametr jądra wymagany przez Wazuh Indexer:

```bash
echo 'vm.max_map_count=262144' | sudo tee /etc/sysctl.d/99-wazuh.conf
sudo sysctl --system
sysctl vm.max_map_count
```

```text
vm.max_map_count = 262144
```

Wpis w `/etc/sysctl.d/` jest trwały. Potwierdziło się to w praktyce: po późniejszych restartach maszyny wartość nadal wynosiła 262144.

## Etap 2. Instalacja Dockera

Docker zainstalowano z oficjalnego repozytorium Docker, zgodnie z instrukcją.

```bash
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
  -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

sudo tee /etc/apt/sources.list.d/docker.sources > /dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF

sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io \
  docker-buildx-plugin docker-compose-plugin

sudo systemctl enable --now docker
sudo docker version
sudo docker compose version
sudo docker run --rm hello-world
```

Wynik (skrócony):

```text
$ systemctl is-active docker; systemctl is-enabled docker
active
enabled

Client: Docker Engine - Community
 Version:           29.10.2
 OS/Arch:           linux/arm64
Server: Docker Engine - Community
 Engine:
  Version:          29.10.2
 containerd:
  Version:          v2.4.3

Docker Compose version v5.8.1

Hello from Docker!
This message shows that your installation appears to be working correctly.
```

### Punkt kontrolny 1

Kontener `hello-world` uruchomił się poprawnie, usługa `docker` jest aktywna i włączona przy starcie systemu, a parametry maszyny udokumentowano w etapie 1.

## Etap 3. Pobranie i przygotowanie Wazuh

```bash
git clone https://github.com/wazuh/wazuh-docker.git -b v4.14.8
cd wazuh-docker/single-node
ls -lah
ls -lah config
```

```text
drwxrwxr-x  3 student student 4.0K Dec 12 13:37 .
-rw-rw-r--  1 student student  868 Dec 12 13:37 README.md
drwxrwxr-x  5 student student 4.0K Dec 12 13:37 config
-rw-rw-r--  1 student student 4.3K Dec 12 13:37 docker-compose.yml
-rw-rw-r--  1 student student  326 Dec 12 13:37 generate-indexer-certs.yml

config:
-rwxrwxr-x 1 student student  332 Dec 12 13:37 certs.yml
drwxrwxr-x 2 student student 4.0K Dec 12 13:37 wazuh_cluster
drwxrwxr-x 2 student student 4.0K Dec 12 13:37 wazuh_dashboard
drwxrwxr-x 2 student student 4.0K Dec 12 13:37 wazuh_indexer
```

Rola plików:

- `docker-compose.yml` opisuje trzy usługi (`wazuh.manager`, `wazuh.indexer`, `wazuh.dashboard`, wszystkie z obrazów w wersji 4.14.8), publikowane porty, wolumeny i zmienne środowiskowe.
- `generate-indexer-certs.yml` uruchamia jednorazowy kontener `wazuh-certs-generator`, który tworzy certyfikaty.
- `config/` zawiera konfigurację komponentów oraz `certs.yml` z listą węzłów, dla których powstają certyfikaty.

Poprawność pliku Compose (polecenie przy braku błędów nic nie wypisuje, dlatego dodano kod wyjścia):

```bash
sudo docker compose config --quiet; echo $?
```

```text
0
```

Generowanie certyfikatów TLS:

```bash
sudo docker compose -f generate-indexer-certs.yml run --rm generator
sudo ls -lah config/wazuh_indexer_ssl_certs/
```

```text
INFO: Generating the root certificate.
INFO: Admin certificates created.
INFO: Wazuh indexer certificates created.
INFO: Wazuh Filebeat certificates created.
INFO: Wazuh dashboard certificates created.

-r-------- admin-key.pem            -r-------- admin.pem
-r-------- root-ca-manager.key      -r-------- root-ca-manager.pem
-r-------- root-ca.key              -r-------- root-ca.pem
-r-------- wazuh.dashboard-key.pem  -r-------- wazuh.dashboard.pem
-r-------- wazuh.indexer-key.pem    -r-------- wazuh.indexer.pem
-r-------- wazuh.manager-key.pem    -r-------- wazuh.manager.pem
```

Powstało 12 plików: urząd certyfikacji (root CA) oraz pary certyfikat–klucz dla administratora, indeksatora, managera i dashboardu. Pliki mają prawa tylko do odczytu dla właściciela.

## Etap 4. Uruchomienie środowiska

```bash
sudo docker compose pull
sudo docker compose up -d
sudo docker compose ps
```

```text
NAME                            SERVICE           STATUS          PORTS
single-node-wazuh.dashboard-1   wazuh.dashboard   Up 17 seconds   0.0.0.0:443->5601/tcp
single-node-wazuh.indexer-1     wazuh.indexer     Up 17 seconds   0.0.0.0:9200->9200/tcp
single-node-wazuh.manager-1     wazuh.manager     Up 17 seconds   0.0.0.0:1514-1515->1514-1515/tcp,
                                                                  0.0.0.0:514->514/udp, 0.0.0.0:55000->55000/tcp
```

Logi komponentów:

```bash
sudo docker compose logs --tail=50 wazuh.manager
sudo docker compose logs --tail=50 wazuh.indexer
sudo docker compose logs --tail=50 wazuh.dashboard
```

W pierwszych sekundach Dashboard zgłaszał brak połączenia z indeksatorem:

```text
wazuh.dashboard-1 | "tags":["error","opensearch","data"], "message":"[ConnectionError]: connect ECONNREFUSED 172.18.0.2:9200"
wazuh.dashboard-1 | "tags":["error","savedobjects-service"], "message":"Unable to retrieve version information from OpenSearch nodes."
```

Komunikaty pojawiały się tylko przez kilka sekund po starcie (12:38:51–12:38:59 UTC), czyli do chwili, gdy indeksator zaczął przyjmować połączenia. Strona logowania Dashboard odpowiadała kodem 200 po około 20 sekundach. Stan indeksatora sprawdzony później przez jego API to `green`, bez nieprzypisanych fragmentów indeksów.

W logach managera pozostaje jedno ostrzeżenie Filebeat: `Syscall filter could not be installed … unsupported arch: arm64`. Dotyczy ono filtra seccomp na architekturze arm64 i nie wpływa na przesyłanie alertów.

### Punkt kontrolny 2

Wszystkie trzy komponenty działają, a błędy połączenia z indeksatorem wystąpiły wyłącznie podczas inicjalizacji.

## Etap 5. Dostęp do Wazuh Dashboard

```bash
hostname -I
```

```text
10.0.2.15 192.168.56.10 172.17.0.1 172.18.0.1
```

Dashboard jest dostępny pod adresem `https://192.168.56.10`. Przeglądarka zgłasza ostrzeżenie o certyfikacie, ponieważ wystawił go lokalny urząd certyfikacji z etapu 3. Zalogowano się kontem administratora z konfiguracji demonstracyjnej; przed udostępnieniem systemu innym osobom hasło trzeba zmienić.

![Zrzut 1. Strona główna Wazuh Dashboard po zalogowaniu (przed rejestracją agenta).](zrzuty/09-dashboard-home.png)

Sekcje wskazane w instrukcji:

| Sekcja | Gdzie | Co pokazuje |
| --- | --- | --- |
| Przegląd zdarzeń bezpieczeństwa | Overview, Threat Hunting | Liczba alertów według poziomu, wykresy i lista zdarzeń |
| Zarządzanie agentami | Agents management -> Summary (Endpoints) | Lista agentów, ich status, system i wersja |
| Stan komponentów | Server management -> Status | Uruchomione demony managera i informacje o węźle |

![Zrzut 2. Threat Hunting – przegląd zdarzeń bezpieczeństwa.](zrzuty/10a-threat-hunting.png)

![Zrzut 3. Endpoints – zarządzanie agentami, jeszcze bez zarejestrowanych agentów.](zrzuty/10b-agents-summary.png)

![Zrzut 4. Server management -> Status – stan demonów managera.](zrzuty/10c-server-status.png)

## Etap 6. Instalacja i rejestracja agenta

W Dashboard wybrano Endpoints -> Deploy new agent, a w formularzu: Linux, pakiet DEB aarch64, adres serwera 192.168.56.10, nazwa agenta agent01.

![Zrzut 5. Wypełniony formularz wdrożenia agenta wraz z wygenerowanym poleceniem.](zrzuty/11-deploy-agent-formularz.png){ width=75% }

Przed instalacją sprawdzono z agent01 dostępność portów serwera:

```text
student@agent01:~$ nc -zv 192.168.56.10 1514; nc -zv 192.168.56.10 1515
Connection to 192.168.56.10 1514 port [tcp/*] succeeded!
Connection to 192.168.56.10 1515 port [tcp/*] succeeded!
```

Polecenie wygenerowane przez Dashboard wykonano na agent01, po czym uruchomiono usługę:

```bash
wget https://packages.wazuh.com/4.x/apt/pool/main/w/wazuh-agent/wazuh-agent_4.14.8-1_arm64.deb && \
  sudo WAZUH_MANAGER='192.168.56.10' WAZUH_AGENT_NAME='agent01' \
  dpkg -i ./wazuh-agent_4.14.8-1_arm64.deb

sudo systemctl daemon-reload
sudo systemctl enable --now wazuh-agent
sudo systemctl status wazuh-agent
```

```text
Unpacking wazuh-agent (4.14.8-1) ...
Setting up wazuh-agent (4.14.8-1) ...

● wazuh-agent.service - Wazuh agent
     Loaded: loaded (/usr/lib/systemd/system/wazuh-agent.service; enabled; preset: enabled)
     Active: active (running) since Sat 2026-12-12 14:26:43 CET; 20s ago
     CGroup: /system.slice/wazuh-agent.service
             ├─3018 /var/ossec/bin/wazuh-execd
             ├─3055 /var/ossec/bin/wazuh-agentd
             ├─3069 /var/ossec/bin/wazuh-syscheckd
             ├─3081 /var/ossec/bin/wazuh-logcollector
             └─3098 /var/ossec/bin/wazuh-modulesd
```

Połączenie potwierdza log agenta:

```bash
sudo tail -n 100 /var/ossec/logs/ossec.log
```

```text
2026/12/12 14:26:37 wazuh-agentd: INFO: Requesting a key from server: 192.168.56.10
2026/12/12 14:26:37 wazuh-agentd: INFO: Valid key received
2026/12/12 14:26:57 wazuh-agentd: INFO: (4102): Connected to the server ([192.168.56.10]:1514/tcp).
```

![Zrzut 6. Agent agent01 (ID 001, 192.168.56.20, v4.14.8) ze statusem active.](zrzuty/13-agent-active.png)

## Etap 7. Generowanie i analiza zdarzeń

### Monitorowanie integralności plików – konfiguracja

Katalog `/opt/wazuh-lab` dodano do konfiguracji FIM przed utworzeniem pliku, z monitorowaniem w czasie rzeczywistym. Gdyby plik powstał wcześniej, trafiłby do skanu bazowego i alert o dodaniu by się nie pojawił.

```bash
sudo mkdir -p /opt/wazuh-lab
sudo nano /var/ossec/etc/ossec.conf      # sekcja <syscheck>
sudo systemctl restart wazuh-agent
```

```text
114:    <directories>/etc,/usr/bin,/usr/sbin</directories>
115:    <directories realtime="yes" check_all="yes">/opt/wazuh-lab</directories>
116:    <directories>/bin,/sbin,/boot</directories>

2026/12/12 14:27:46 wazuh-syscheckd: INFO: (6008): File integrity monitoring scan started.
2026/12/12 14:27:47 wazuh-syscheckd: INFO: (6009): File integrity monitoring scan ended.
2026/12/12 14:27:47 wazuh-syscheckd: INFO: (6012): Real-time file integrity monitoring started.
```

### Nieudane logowania

Na agent01 utworzono lokalne konto testowe `testlab` z losowym hasłem. Obraz Ubuntu ma domyślnie wyłączone logowanie hasłem przez SSH, więc na czas testu włączono je osobnym plikiem konfiguracyjnym. Następnie wykonano cztery połączenia SSH na `testlab@localhost`, w każdym trzykrotnie podając błędne hasło (łącznie 12 nieudanych prób).

```bash
sudo useradd -m -s /bin/bash testlab
echo 'PasswordAuthentication yes' | sudo tee /etc/ssh/sshd_config.d/10-lab.conf
sudo systemctl restart ssh
ssh testlab@localhost
```

```text
student@agent01:~$ ssh testlab@localhost
Permission denied, please try again.
Permission denied, please try again.
testlab@localhost: Permission denied (publickey,password).

student@agent01:~$ sudo journalctl -u ssh --since "-2min" --no-pager | grep -c "Failed password"
12
```

### Operacje na pliku

```bash
sudo touch /opt/wazuh-lab/test.txt
echo "zmiana" | sudo tee -a /opt/wazuh-lab/test.txt
sudo chmod 600 /opt/wazuh-lab/test.txt
sudo rm /opt/wazuh-lab/test.txt
```

### Zarejestrowane zdarzenia

Zdarzenia odszukano w Threat Hunting -> Events (filtr `agent.name: agent01` z identyfikatorami reguł) oraz w module File Integrity Monitoring -> Events. Czasy podano w czasie lokalnym (CET).

![Zrzut 7. Threat Hunting -> Events – zdarzenia agenta agent01 z etapu 7.](zrzuty/16a-zdarzenia-agent01.png)

![Zrzut 8. File Integrity Monitoring -> Events – zdarzenia dotyczące pliku /opt/wazuh-lab/test.txt.](zrzuty/16b-fim-zdarzenia.png)

| Nr | Czas | Agent | Reguła | Poziom | Opis reguły |
| --- | --- | --- | --- | --- | --- |
| 1 | 14:32:38 | 001 agent01 | 5902 | 8 | New user added to the system |
| 2 | 14:32:40 | 001 agent01 | 5760 | 5 | sshd: authentication failed |
| 3 | 14:32:48 | 001 agent01 | 2502 | 10 | syslog: User missed the password more than one time |
| 4 | 14:33:08 | 001 agent01 | 5763 | 10 | sshd: brute force trying to get access to the system. Authentication failed |
| 5 | 14:33:29 | 001 agent01 | 554 | 5 | File added to the system |
| 6 | 14:33:44 | 001 agent01 | 550 | 7 | Integrity checksum changed (zmiana zawartości) |
| 7 | 14:33:59 | 001 agent01 | 550 | 7 | Integrity checksum changed (zmiana uprawnień) |
| 8 | 14:34:14 | 001 agent01 | 553 | 7 | File deleted |

Z 12 błędnych haseł 11 dało alert 5760, a jedno (ósme) zostało podniesione do alertu 5763. Reguła 2502 zadziałała cztery razy, raz na każde połączenie.

### Analiza wybranych zdarzeń

**Zdarzenie 2 – nieudane uwierzytelnienie SSH (reguła 5760, poziom 5).** Wywołało je podanie błędnego hasła dla konta `testlab`. Agent odczytał wpis `Failed password for testlab from 127.0.0.1` z dziennika systemowego, a manager zdekodował go dekoderem `sshd` i dopasował do reguły. Administrator poznaje konto będące celem (`data.dstuser: testlab`), adres i port źródłowy (`data.srcip: 127.0.0.1`), maszynę, na której to się stało, oraz dokładny czas. Pojedyncze zdarzenie tego typu to zwykle pomyłka użytkownika, stąd niski poziom.

![Zrzut 9. Szczegóły zdarzenia reguły 5760.](zrzuty/16c-szczegoly-5760.png)

**Zdarzenie 4 – wykrycie ataku siłowego (reguła 5763, poziom 10).** To reguła korelacyjna: zadziałała po serii zdarzeń 5760 z tego samego adresu w krótkim czasie (tu po ósmej nieudanej próbie, 28 sekund od pierwszej). W polu `previous_output` widać wcześniejsze wpisy, które złożyły się na alert. Wyższy poziom oznacza, że zdarzenie wymaga reakcji: administrator dostaje adres do zablokowania i powinien sprawdzić, czy po serii błędów nie nastąpiło udane logowanie na to konto.

![Zrzut 10. Szczegóły zdarzenia reguły 5763 – widoczne pole previous_output z wcześniejszymi próbami.](zrzuty/16d-szczegoly-5763.png)

**Zdarzenie 5 – dodanie pliku (reguła 554, poziom 5).** Wywołało je utworzenie `/opt/wazuh-lab/test.txt`. Zdarzenie podaje ścieżkę (`syscheck.path`), typ operacji (`syscheck.event: added`), tryb wykrycia (`realtime`), właściciela (`root`), uprawnienia (`rw-r--r--`), rozmiar 0 i sumy kontrolne. Pozwala to wykryć np. podrzucenie pliku do katalogu aplikacji.

![Zrzut 11. Szczegóły zdarzenia reguły 554.](zrzuty/16e-szczegoly-554.png)

**Zdarzenia 6 i 7 – zmiana pliku (reguła 550, poziom 7).** Pierwsze wywołało dopisanie tekstu: zmieniły się atrybuty `size`, `mtime`, `md5`, `sha1`, `sha256`, a rozmiar wzrósł z 0 do 7 bajtów. Drugie wywołało polecenie `chmod 600`: zmienił się tylko atrybut `permission`, z `rw-r--r--` na `rw-------`. Administrator widzi więc nie tylko, że plik zmodyfikowano, ale też co dokładnie się zmieniło i kiedy, co pozwala odróżnić zmianę treści od zmiany uprawnień.

![Zrzut 12. Szczegóły zdarzenia reguły 550.](zrzuty/16f-szczegoly-550.png)

**Zdarzenie 1 – nowe konto (reguła 5902, poziom 8).** Zadziałała przy `useradd testlab`, czyli jeszcze przed próbami logowania. To zdarzenie nie było celem testu, ale pokazuje, że Wazuh sygnalizuje tworzenie kont, co jest typowym krokiem utrwalania dostępu przez intruza.

## Etap 8. Analiza sieci i wolumenów Docker

### Sieć

```bash
sudo docker network ls
sudo docker network inspect single-node_default
```

```text
NETWORK ID     NAME                  DRIVER    SCOPE
51111bc9323d   bridge                bridge    local
c6fe5ac29c54   host                  host      local
2fb7c8999e93   none                  null      local
d46beb24ca84   single-node_default   bridge    local

"Subnet": "172.18.0.0/16", "Gateway": "172.18.0.1"
"Containers":
  single-node-wazuh.manager-1     172.18.0.2/16
  single-node-wazuh.dashboard-1   172.18.0.3/16
  single-node-wazuh.indexer-1     172.18.0.4/16
```

Compose utworzył dla projektu własną sieć typu bridge `single-node_default` (172.18.0.0/16). Wszystkie trzy kontenery są do niej podłączone i odnajdują się po nazwach usług dzięki wbudowanemu DNS Dockera, dlatego w konfiguracji występują nazwy `wazuh.indexer` czy `wazuh.manager`, a nie adresy IP. Adresy kontenerów nie są stałe: przy pierwszym uruchomieniu indeksator miał 172.18.0.2, a po restarcie 172.18.0.4. Z zewnątrz dostępne są tylko porty jawnie opublikowane w pliku Compose.

### Wolumeny

```bash
sudo docker volume ls
sudo docker system df -v
```

```text
VOLUME NAME                           LINKS     SIZE
single-node_wazuh-indexer-data        1         8.145MB
single-node_wazuh_etc                 1         2.831MB
single-node_wazuh_logs                1         4.155MB
single-node_wazuh_queue               1         11.31GB
single-node_wazuh_api_configuration   1         108kB
single-node_wazuh_active_response     1         900.2kB
single-node_wazuh_agentless           1         29.29kB
single-node_wazuh_integrations        1         58.87kB
single-node_wazuh_var_multigroups     1         0B
single-node_wazuh_wodles              1         318.9kB
single-node_filebeat_etc              1         483.1kB
single-node_filebeat_var              1         55.8kB
single-node_wazuh-dashboard-config    1         5.301kB
single-node_wazuh-dashboard-custom    1         0B
```

| Wolumen | Zawartość | Skutek utraty |
| --- | --- | --- |
| `single-node_wazuh-indexer-data` | Indeksy z alertami i zdarzeniami | Utrata całej historii zdarzeń |
| `single-node_wazuh_etc` | Konfiguracja managera, reguły, klucze agentów | Agenci muszą rejestrować się ponownie |
| `single-node_wazuh_logs` | Logi managera i pliki alertów | Brak materiału do diagnostyki |
| `single-node_wazuh_queue` | Kolejki, bazy agentów, baza podatności | Ponowne pobieranie bazy i synchronizacja agentów |

Trwałość jest istotna, bo kontener jest z założenia wymienialny: `docker compose down` lub aktualizacja obrazu usuwa jego warstwę zapisu. Dane w nazwanych wolumenach istnieją niezależnie od kontenera i są ponownie montowane po jego odtworzeniu.

Największym wolumenem nie jest indeksator, tylko `wazuh_queue` (11,3 GB). Prawie całość zajmuje katalog `vd/feed` (8,7 GB), czyli baza podatności pobierana przez manager po pierwszym uruchomieniu.

### Porty

```bash
sudo docker compose ps
sudo ss -tuln
```

```text
udp   UNCONN 0      0            0.0.0.0:514        0.0.0.0:*
tcp   LISTEN 0      4096         0.0.0.0:9200       0.0.0.0:*
tcp   LISTEN 0      4096         0.0.0.0:443        0.0.0.0:*
tcp   LISTEN 0      4096         0.0.0.0:22         0.0.0.0:*
tcp   LISTEN 0      4096         0.0.0.0:55000      0.0.0.0:*
tcp   LISTEN 0      4096         0.0.0.0:1514       0.0.0.0:*
tcp   LISTEN 0      4096         0.0.0.0:1515       0.0.0.0:*
```

| Port | Usługa | Funkcja |
| --- | --- | --- |
| 443/TCP | Dashboard | Interfejs WWW po HTTPS (mapowany na 5601 w kontenerze) |
| 1514/TCP | Manager | Odbiór zdarzeń od agentów |
| 1515/TCP | Manager | Rejestracja nowych agentów |
| 55000/TCP | Manager | API serwera Wazuh, używane m.in. przez Dashboard |
| 9200/TCP | Indexer | API indeksatora: zapytania i zapis danych |

Wszystkie porty nasłuchują na `0.0.0.0`, czyli na każdym interfejsie maszyny. Porty 55000 i 9200 dają dostęp administracyjny do konfiguracji i wszystkich danych. W laboratorium są osiągalne tylko z sieci 192.168.56.0/24, ale w środowisku produkcyjnym należałoby ograniczyć je zaporą albo powiązać w pliku Compose z adresem 127.0.0.1.

## Etap 9. Test trwałości danych i diagnostyka

Przed zatrzymaniem zapisano liczbę alertów agenta i listę agentów, a następnie zatrzymano środowisko bez parametru `-v` i uruchomiono je ponownie.

```bash
sudo docker compose down
sudo docker ps -a; sudo docker volume ls
sudo docker compose up -d
```

```text
Przed zatrzymaniem (14:37:23):
  alerty agent01 w indeksatorze: 1064
  ID: 001, Name: agent01, IP: any, Active

 Container single-node-wazuh.dashboard-1 Removed
 Container single-node-wazuh.indexer-1 Removed
 Container single-node-wazuh.manager-1 Removed
 Network single-node_default Removed

CONTAINER ID   IMAGE     COMMAND   CREATED   STATUS    PORTS     NAMES
DRIVER    VOLUME NAME
local     single-node_wazuh-indexer-data
local     single-node_wazuh_etc
local     single-node_wazuh_logs
local     single-node_wazuh_queue
...       (wszystkie 14 wolumenów nadal obecnych)

Po ponownym uruchomieniu (14:38:32):
  wazuh.dashboard   Up 55 seconds
  wazuh.indexer     Up 55 seconds
  wazuh.manager     Up 55 seconds
  alerty agent01 w indeksatorze: 1148
  ID: 001, Name: agent01, IP: any, Active
```

Po `down` nie istniał żaden kontener ani sieć projektu, ale wolumeny pozostały. Po ponownym uruchomieniu agent agent01 był nadal zarejestrowany pod tym samym identyfikatorem 001 i sam wrócił do statusu Active, bez ponownej rejestracji. Liczba alertów nie zmalała (1064 -> 1148; przyrost to nowe zdarzenia zebrane po restarcie), a zdarzenia z etapu 7 z czasem sprzed restartu są nadal widoczne w Dashboard.

![Zrzut 13. Lista agentów po ponownym uruchomieniu – agent01 nadal zarejestrowany jako 001, status active.](zrzuty/21a-agent-po-restarcie.png)

![Zrzut 14. Zdarzenia z godz. 14:32–14:34, czyli sprzed restartu (14:37), widoczne po ponownym uruchomieniu.](zrzuty/21b-zdarzenia-po-restarcie.png)

### Diagnostyka

```bash
sudo docker compose ps
sudo docker stats --no-stream
sudo docker compose logs --tail=100
sudo df -h
sudo free -h
```

```text
NAME                            CPU %     MEM USAGE / LIMIT     MEM %
single-node-wazuh.dashboard-1   0.11%     178.3MiB / 7.608GiB   2.29%
single-node-wazuh.manager-1     0.85%     415.9MiB / 7.608GiB   5.34%
single-node-wazuh.indexer-1     2.27%     1.395GiB / 7.608GiB   18.34%

Filesystem      Size  Used Avail Use% Mounted on
/dev/sda1        48G   19G   29G  40% /

               total        used        free      shared  buff/cache   available
Mem:           7.6Gi       2.4Gi       1.9Gi       5.1Mi       3.5Gi       5.2Gi
Swap:             0B          0B          0B
```

Interpretacja:

- **Pamięć:** kontenery zużywają razem około 2 GB, z czego 1,4 GB indeksator, który działa na maszynie wirtualnej Javy z zarezerwowaną stertą. Przy 8 GB zostaje 5,2 GB dostępnej pamięci. Przy 4 GB zapas byłby niewielki, a maszyna nie ma pamięci wymiany, więc przy braku RAM jądro zakończyłoby proces indeksatora, kontener by się restartował, a Dashboard zgłaszałby jego niedostępność.
- **Procesor:** w spoczynku obciążenie jest znikome (poniżej 3% na kontener, średnie obciążenie systemu 0,30). Rośnie przy starcie i przy dużej liczbie zdarzeń; zbyt mało rdzeni wydłuża inicjalizację i opóźnia pojawianie się alertów.
- **Dysk:** zajęte jest 19 GB z 48 GB, przy czym obrazy Dockera to około 7,4 GB, a wolumen `wazuh_queue` 11,3 GB. Dysk 20–25 GB byłby więc za mały już w pierwszych minutach pracy. Przy dłuższej pracy rosną dodatkowo indeksy, a po przekroczeniu progu zajętości indeksator przełącza je w tryb tylko do odczytu i nowe zdarzenia przestają się zapisywać.

### Punkt kontrolny 3

Środowisko zatrzymano i odtworzono bez utraty danych. Zdarzenia przechowuje wolumen `single-node_wazuh-indexer-data`, a rejestrację agenta (klucze) wolumen `single-node_wazuh_etc`.

## Napotkane problemy

| Problem | Przyczyna | Rozwiązanie |
| --- | --- | --- |
| `ssh testlab@localhost` kończyło się od razu, bez pytania o hasło | Obraz Ubuntu ma wyłączone logowanie hasłem przez SSH, więc nie powstawały wpisy „Failed password” | Włączenie `PasswordAuthentication yes` w osobnym pliku w `/etc/ssh/sshd_config.d/` i restart usługi `ssh` |
| Błędy `ECONNREFUSED` w logach Dashboard | Indeksator jeszcze się inicjalizował | Odczekanie kilkunastu sekund; błędy ustały samoistnie |

## Wnioski

- Docker Compose pozwala wdrożyć trzy powiązane usługi jednym plikiem YAML, razem z siecią, portami i wolumenami. Cały start od `up -d` do działającego Dashboard trwał poniżej minuty.
- Nazwane wolumeny oddzielają dane od kontenerów. Potwierdził to test `down`/`up`: agent i zdarzenia pozostały.
- Wazuh koreluje pojedyncze zdarzenia w alerty o wyższym poziomie: 12 nieudanych logowań (poziom 5) dało alerty o wielokrotnie błędnym haśle i o ataku siłowym (poziom 10).
- FIM w trybie czasu rzeczywistego rozróżnia dodanie, zmianę treści, zmianę uprawnień i usunięcie pliku, podając wartości przed zmianą i po niej.
- Wymagania dyskowe wynikają głównie z bazy podatności i obrazów, a nie z samych zdarzeń.
- Konfiguracja demonstracyjna nie nadaje się do pracy produkcyjnej bez zmiany haseł i ograniczenia dostępu do portów 9200 i 55000.

## Odpowiedzi na pytania kontrolne

1. **Czym różni się kontener od maszyny wirtualnej?** Maszyna wirtualna emuluje sprzęt i uruchamia pełny system operacyjny z własnym jądrem. Kontener to izolowany proces (lub grupa procesów) korzystający z jądra hosta, z własnym systemem plików, siecią i ograniczeniami zasobów. Kontener startuje w sekundy i zużywa mniej zasobów, ale izolacja jest słabsza. W ćwiczeniu widać oba poziomy: `wazuh-srv` to maszyna wirtualna, a w niej działają trzy kontenery dzielące jedno jądro.
2. **Jakie funkcje realizują Wazuh Manager, Indexer i Dashboard?** Manager odbiera dane od agentów, dekoduje je i porównuje z regułami, tworząc alerty; obsługuje też rejestrację agentów i API. Indexer przechowuje i indeksuje alerty, umożliwiając szybkie wyszukiwanie. Dashboard to interfejs WWW do przeglądania danych i zarządzania platformą.
3. **Dlaczego Wazuh Indexer wymaga odpowiedniej konfiguracji vm.max_map_count?** Indexer (oparty na OpenSearch) mapuje pliki indeksów do pamięci wirtualnej i potrzebuje bardzo wielu takich mapowań. Domyślny limit 65530 jest za niski, przez co indexer nie przechodzi testów startowych lub działa niestabilnie. Parametr ustawia się na hoście, bo kontenery współdzielą jego jądro.
4. **Jaką funkcję pełnią certyfikaty TLS w środowisku Wazuh?** Szyfrują komunikację między komponentami (Filebeat w managerze -> indexer, dashboard -> indexer, przeglądarka -> dashboard) i pozwalają im wzajemnie potwierdzić tożsamość dzięki wspólnemu urzędowi certyfikacji. Chronią przed podsłuchem i podszyciem się pod któryś z komponentów.
5. **Dlaczego dane indeksatora należy przechowywać w trwałym wolumenie?** Warstwa zapisu kontenera znika razem z nim. Bez wolumenu każda aktualizacja obrazu lub `docker compose down` kasowałaby całą historię zdarzeń.
6. **Jakie są różnice pomiędzy docker compose stop a docker compose down?** `stop` tylko zatrzymuje kontenery, które można wznowić przez `start`; zachowują swoją warstwę zapisu i adresy. `down` zatrzymuje i usuwa kontenery oraz sieci projektu. Wolumeny nazwane zostają w obu przypadkach, chyba że użyje się `down -v`.
7. **Dlaczego porty administracyjne nie powinny być publicznie dostępne?** Porty 55000 (API managera) i 9200 (API indeksatora) dają dostęp do konfiguracji systemu i wszystkich zebranych danych. Wystawione publicznie są celem ataków słownikowych i prób wykorzystania podatności, a ich przejęcie pozwala odczytać, zmienić lub usunąć zapisy, w tym ślady włamania.
8. **Jakie informacje można uzyskać z logów agenta Wazuh?** Stan połączenia z managerem, przebieg rejestracji i otrzymania klucza, uruchomione moduły (FIM, zbieranie logów, ocena konfiguracji), początek i koniec skanów oraz błędy konfiguracji i sieci. W ćwiczeniu log pokazał m.in. otrzymanie klucza, połączenie z serwerem na porcie 1514 i uruchomienie monitorowania w czasie rzeczywistym.
9. **W jaki sposób można ograniczyć wykorzystanie pamięci RAM przez kontenery?** Limitem w pliku Compose (`mem_limit` lub `deploy.resources.limits.memory`), opcją `--memory` w `docker run`, a w przypadku indeksatora także rozmiarem sterty Javy w zmiennej `OPENSEARCH_JAVA_OPTS`, np. `-Xms1g -Xmx1g`. Limit kontenera musi być większy od sterty, bo Java zużywa pamięć także poza nią.
10. **Dlaczego kopia zapasowa jest konieczna mimo wykorzystania trwałych wolumenów?** Wolumen leży na dysku tego samego hosta. Nie chroni przed awarią dysku, przypadkowym `down -v`, błędem administratora, uszkodzeniem indeksów ani oprogramowaniem szyfrującym.
