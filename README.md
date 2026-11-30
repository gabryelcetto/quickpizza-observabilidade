# QuickPizza Observabilidade

Projeto final da disciplina **DevOps Tools** (UVV). Um pequeno "ambiente de produção" em
Docker Compose que **executa** a aplicação [QuickPizza](https://github.com/grafana/quickpizza)
e **observa** o seu funcionamento: métricas de infraestrutura (Prometheus + cAdvisor),
dashboard (Grafana), monitoramento de disponibilidade (Uptime Kuma) e alertas no Discord.
O teste de carga é feito com o Apache JMeter.

## Sumário
1. [Pré-requisitos](#pré-requisitos)
2. [Como executar](#como-executar)
3. [Arquitetura](#arquitetura)
4. [Componentes](#componentes)
5. [Estrutura do repositório](#estrutura-do-repositório)
6. [Métricas e consultas (PromQL)](#métricas-e-consultas-promql)
7. [Configuração do Uptime Kuma e do Discord](#configuração-do-uptime-kuma-e-do-discord)
8. [Cenários de teste](#cenários-de-teste)
9. [Evidências](#evidências)
10. [Segurança](#segurança)
11. [Problemas comuns](#problemas-comuns)

## Pré-requisitos
- **Docker** e **Docker Compose** (plugin `docker compose`). Testado em Ubuntu 24.04.
- Cerca de **4 GB de RAM** livres. O primeiro build compila o frontend (npm) e o backend (Go) e
  pode levar alguns minutos.
- Portas livres no computador: **3000, 3001, 3333, 8081 e 9090**.
- Só para o Cenário 3: **Java 8 ou superior** (a VM usa o 21) e o **Apache JMeter 5.6.3** (ver [Cenário 3](#cenário-3--teste-de-carga-com-apache-jmeter)).

## Como executar

```bash
git clone https://github.com/gabryelcetto/quickpizza-observabilidade.git
cd quickpizza-observabilidade
cp .env.example .env        # edite o .env e troque a senha do Grafana
docker compose up -d --build
docker compose ps           # os 5 serviços devem estar "running"
```

| Serviço | Endereço | Para que serve |
|---|---|---|
| QuickPizza | http://localhost:3333 | A aplicação monitorada |
| cAdvisor | http://localhost:8081 | Mede os containers (CPU, RAM, rede) |
| Prometheus | http://localhost:9090 | Guarda as métricas (veja os alvos em `/targets`) |
| Grafana | http://localhost:3000 | Dashboard (login: usuário e senha do `.env`) |
| Uptime Kuma | http://localhost:3001 | Monitor de disponibilidade e alertas |

Comandos úteis:

| Comando | O que faz |
|---|---|
| `docker compose logs -f quickpizza` | Acompanha o log de um serviço |
| `docker compose down` | Desliga tudo; **os volumes (dados) continuam** |
| `docker compose down -v` | Desliga e **apaga os volumes**: perde dashboards salvos, conta e monitores do Kuma |

> O Grafana já sobe com a fonte de dados e o dashboard prontos (provisionamento). O Uptime Kuma
> **não**: o monitor e o Discord são configurados uma vez pela interface (veja a seção própria),
> porque o webhook é secreto e não pode ficar no repositório.

> **Apresentando em outra máquina?** O Git leva tudo, **menos** a configuração do Uptime Kuma (conta, monitor e
> webhooks, que ficam no volume Docker) e a instalação do JMeter. O passo a passo para refazer isso está em
> [docs/roteiro-demonstracao.md](docs/roteiro-demonstracao.md), e o JMeter instala com `bash scripts/instalar-jmeter.sh`.

## Arquitetura

```mermaid
flowchart LR
    subgraph rede["Rede Docker: monitoramento"]
        QP["QuickPizza<br/>:3333<br/>(1 CPU / 2 GB)"]
        CA["cAdvisor<br/>:8080"]
        PR["Prometheus<br/>:9090"]
        GR["Grafana<br/>:3000"]
        UK["Uptime Kuma<br/>:3001"]
    end
    DK[("Docker / kernel<br/>(cgroups)")] -->|"lê o uso dos containers"| CA
    PR -->|"coleta /metrics a cada 15 s"| CA
    PR -->|"coleta /metrics"| QP
    GR -->|"consultas PromQL"| PR
    UK -->|"GET /healthz a cada 20 s"| QP
    UK -->|"webhook: queda e recuperação"| DC["Discord"]
    JM["Apache JMeter<br/>(fora do Docker)"] -->|"carga HTTP"| QP
    U["Navegador"] --> QP & GR & UK
```

Dois caminhos independentes de observação:
- **Infraestrutura (métricas):** cAdvisor mede o container, o Prometheus coleta e guarda, o Grafana desenha.
  Responde "**quanto** recurso o app está usando?".
- **Disponibilidade (sondagem):** o Uptime Kuma pergunta ao app, de tempos em tempos, "você está vivo?" e avisa
  no Discord quando a resposta muda. Responde "o app **está no ar**?".

Os containers conversam pela rede `monitoramento` usando o **nome do serviço** como endereço
(`prometheus:9090`, `quickpizza:3333`...). `localhost` dentro de um container é o próprio container,
por isso nunca é usado entre serviços. Do navegador, usa-se `localhost` + a porta publicada.

## Componentes

| Componente | Imagem | Função e configuração |
|---|---|---|
| **QuickPizza** | construída de [app/Dockerfile](app/Dockerfile) | Aplicação web (Go + SvelteKit). Limite de **1 CPU e 2 GB** (`deploy.resources.limits`). Expõe `/healthz`, `/ready` e `/metrics`. O banco é em memória, por isso não tem volume. |
| **cAdvisor** | `gcr.io/cadvisor/cadvisor:v0.49.1` | Lê o consumo de cada container (cgroups do kernel) e publica em `/metrics`. Precisa de `privileged` e dos volumes `/sys`, `/var/lib/docker` e `/var/run` para enxergar o Docker. |
| **Prometheus** | `prom/prometheus:v3.16.0` | Coleta (*scrape*) a cada 15 s os alvos `prometheus`, `cadvisor` e `quickpizza`, definidos em [prometheus/prometheus.yml](prometheus/prometheus.yml). Dados no volume `prometheus_data`. |
| **Grafana** | `grafana/grafana:13.3.2` | Visualização. Fonte de dados Prometheus e dashboard **provisionados por arquivo** (pasta [grafana/provisioning/](grafana/provisioning/)). Dados no volume `grafana_data`. Senha vem do `.env`. |
| **Uptime Kuma** | `louislam/uptime-kuma:2` | Monitor HTTP(s) e alertas. Dados (conta, monitores, histórico, webhook) no volume `kuma_data`. |

Em todos os serviços: `restart: unless-stopped` (voltam sozinhos após reinício do Docker, mas
**não** depois de um `docker stop` manual) e a mesma rede `monitoramento`.

### Sobre o Dockerfile
O enunciado pede um Dockerfile para construir a imagem da aplicação. Usamos o
[app/Dockerfile](app/Dockerfile) do próprio projeto QuickPizza, **mantido sem alterar nenhuma
instrução** (apenas comentamos cada etapa em português). Ele é *multi-stage*:

1. **fe-builder** (Node/npm): compila o frontend.
2. **builder** (Go): compila o backend em um único executável estático, embutindo o frontend.
3. **final** (distroless): copia só o executável. Imagem pequena, sem shell, mais segura.

O limite de 1 CPU e 2 GB é aplicado na **execução**, no `docker-compose.yml`, não no Dockerfile.

## Estrutura do repositório

```
.
├── docker-compose.yml            # os 5 serviços, rede, volumes, limites
├── .env.example                  # modelo de variáveis (sem segredos); copie para .env
├── app/                          # código do QuickPizza + Dockerfile
├── prometheus/prometheus.yml     # alvos e intervalo de coleta
├── grafana/provisioning/
│   ├── datasources/prometheus.yml    # fonte de dados (uid fixo: prometheus)
│   └── dashboards/
│       ├── dashboards.yml            # diz ao Grafana para ler os .json desta pasta
│       └── quickpizza-infra.json     # dashboard "QuickPizza - Infraestrutura"
├── jmeter/
│   ├── quickpizza.jmx            # plano de teste (150 usuários x 10 requisições)
│   └── resultados/               # plano e resultados.jtl da execução (o relatório HTML é regerado)
└── docs/evidencias/              # prints dos dashboards, monitor, alertas e testes
```

## Métricas e consultas (PromQL)

Todas filtram o container da aplicação pelo label `name="quickpizza"` (sem o filtro, viria uma
linha para cada container). A regra para escolher a consulta:

> **Gauge** (sobe e desce, já diz o valor de agora) → usa-se direto.
> **Counter** (só cresce, é um total acumulado) → usa-se `rate()`, que dá a velocidade.

| Painel | Consulta | Tipo | Leitura |
|---|---|---|---|
| CPU | `rate(container_cpu_usage_seconds_total{name="quickpizza"}[1m])` | counter | Segundos de CPU por segundo. `1,0` = 100% do limite de 1 CPU |
| RAM | `container_memory_working_set_bytes{name="quickpizza"}` | gauge | Memória em uso agora, em bytes |
| Rede entrada | `rate(container_network_receive_bytes_total{name="quickpizza"}[1m])` | counter | Bytes recebidos por segundo |
| Rede saída | `rate(container_network_transmit_bytes_total{name="quickpizza"}[1m])` | counter | Bytes enviados por segundo |
| Estado/uptime | `time() - container_start_time_seconds{name="quickpizza"}` | gauge | Há quanto tempo o container está de pé. Volta a zero em um reinício e some se o container for parado |

O dashboard tem 6 painéis: medidores de CPU e RAM (valor atual), gráficos de linha de CPU e RAM
ao longo do tempo, rede entrada/saída e estado do container.

## Configuração do Uptime Kuma e do Discord

Feito uma única vez pela interface (http://localhost:3001). Fica salvo no volume `kuma_data`.

1. Crie a conta de administrador.
2. **Adicionar novo monitor**:

| Campo | Valor |
|---|---|
| Tipo de monitor | `HTTP(s)` |
| Apelido | `Quickpizza` |
| URL | `http://quickpizza:3333/healthz` |
| Intervalo de heartbeat | `20` segundos |
| Novas tentativas | `1` (evita alarme falso por uma única falha) |
| Intervalo de repetição | `20` segundos |
| Timeout da requisição | `10` segundos |

   O host é `quickpizza` (nome do serviço na rede Docker) e **não** `localhost`.
   > O checklist do enunciado cita `/health`. A aplicação **não tem** essa rota (responde 404);
   > as rotas de saúde dela são `/healthz` e `/ready`, ambas com HTTP 200. Por isso usamos `/healthz`.

3. **Configurar notificação → Discord**: cole a URL do webhook no campo próprio, ligue
   *Padrão (Standard enabled)* e *Aplicar a todos os monitores existentes* e salve.
   Com 1 nova tentativa, a queda é declarada em cerca de 20 a 40 s.

O monitor pode ter **várias** notificações ao mesmo tempo (usamos o webhook do professor e um
canal próprio do grupo para conseguir registrar as evidências).

## Cenários de teste

### Cenário 1 — Indisponibilidade
```bash
docker stop quickpizza
```
Resultado esperado: o Kuma passa por *pendente* (a nova tentativa) e depois **Desligado**; o Discord
recebe "went down"; o histórico do monitor registra o evento; no Grafana, o painel de estado do
container fica sem dados.

### Cenário 2 — Recuperação
```bash
docker start quickpizza
```
Resultado esperado: o Kuma volta a **Ligado**; o Discord recebe "is up" (com o tempo fora do ar);
o histórico mostra as duas mudanças de estado; o uptime do container no Grafana recomeça do zero.

### Cenário 3 — Teste de carga com Apache JMeter

**Instalação** (fora do repositório; exige Java instalado). Atalho: `bash scripts/instalar-jmeter.sh`. Passo a passo manual:
```bash
mkdir -p ~/tools/jmeter-download && cd ~/tools/jmeter-download
curl -O https://downloads.apache.org/jmeter/binaries/apache-jmeter-5.6.3.tgz
curl -O https://downloads.apache.org/jmeter/binaries/apache-jmeter-5.6.3.tgz.sha512
sha512sum -c apache-jmeter-5.6.3.tgz.sha512        # deve dizer SUCESSO/OK
mkdir -p ~/tools/jmeter && tar -xzf apache-jmeter-5.6.3.tgz -C ~/tools/jmeter --strip-components=1
```

**Plano de teste** ([jmeter/quickpizza.jmx](jmeter/quickpizza.jmx)):

| Elemento | Valor |
|---|---|
| Usuários virtuais (threads) | **150** |
| Ramp-up | 30 s (os usuários entram aos poucos) |
| Repetições por usuário (loop) | **10** requisições por usuário, ou seja, **1.500** no total |
| Requisição | `GET /` em `localhost:3333` |
| Asserção | resposta deve ser HTTP `200`, senão conta como erro |
| Timeouts | conexão 5 s, resposta 10 s |

Os valores são parâmetros (`-Jthreads`, `-Jrampup`, `-Jloops`, `-Jhost`, `-Jport`) com esses padrões.

**Execução** (sem interface gráfica, que gasta menos memória). Rode a partir da raiz do projeto e
use `-j` para o log não cair na raiz:
```bash
PASTA=jmeter/resultados/carga-$(date +%Y%m%d-%H%M); mkdir -p "$PASTA"
~/tools/jmeter/bin/jmeter -n -t jmeter/quickpizza.jmx \
  -l "$PASTA/resultados.jtl" -e -o "$PASTA/relatorio-html" -j "$PASTA/jmeter.log"
```
Enquanto roda, acompanhe CPU e memória no Grafana (período *Last 15 minutes*, atualização de 10 s).
Para ver uma execução já passada, ajuste o período do Grafana para o horário do teste.
Atenção: se o app ficar lento, o Kuma pode marcar queda e **enviar alertas aos canais do Discord**.

**Resultado da execução registrada** (28/11/2026, 22:02:07 a 22:02:41, horário da VM; resultados em
[jmeter/resultados/carga-150-usuarios-20261128-2202/](jmeter/resultados/carga-150-usuarios-20261128-2202/),
o relatório HTML não é versionado, veja como regerá-lo abaixo):

| Medida | Resultado |
|---|---|
| Requisições | 1.500 |
| Erros HTTP | **0** (todas responderam `200`) |
| Tempo de resposta | média 0,6 ms · mediana 1 ms · p95 2 ms · p99 2 ms · máximo 31 ms |
| Vazão | cerca de 50 requisições/s |
| CPU do container | mediana ≈ 0,03% · **pico ≈ 1%** de 1 CPU (1,04% no gráfico, janela de 1 min; ≈ 1,5% com janela de 30 s) |
| RAM do container | de 10,2 MiB para **11,2 MiB** (limite 2 GiB) |
| Rede | saída com pico de ≈ 150 KiB/s; entrada ≈ 14 KiB/s |
| Uptime Kuma | permaneceu **Ligado**, ping máximo de 2 ms, nenhum alerta |

**Regerar o relatório HTML** a partir do resultado versionado (abra o `index.html` gerado no navegador):
```bash
PASTA=jmeter/resultados/carga-150-usuarios-20261128-2202
~/tools/jmeter/bin/jmeter -g "$PASTA/resultados.jtl" -o "$PASTA/relatorio-html" -j /tmp/jmeter-report.log
```

**Análise.**
- **Tempo de resposta:** não houve aumento perceptível. O máximo de 31 ms foi a **primeira requisição**
  do teste (18 ms só para abrir a conexão); apenas 2 das 1.500 passaram de 5 ms e o restante ficou em 1 a 3 ms.
- **Erros HTTP e indisponibilidade:** nenhum. Nenhuma requisição estourou o timeout e o `/healthz`
  continuou respondendo, por isso o Kuma não disparou alerta.
- **Recursos:** a CPU usou no máximo ≈ 1% do limite e a RAM subiu cerca de 1 MiB. O padrão no Grafana é
  um pico curto e a volta imediata ao repouso.
- **Por que o app aguentou com folga:** o QuickPizza é escrito em Go (concorrência barata), as
  requisições são leves (página estática de ~3 KB, sem cálculo) e o banco é em memória. O gargalo
  não é a aplicação nem o limite de 1 CPU / 2 GB.
- **Limitações do teste (para ser honesto na análise):** a rampa de 30 s faz com que bem menos de 150
  usuários estejam ativos *ao mesmo tempo*; o teste dura só ~34 s, então o Prometheus (coleta a cada
  15 s) registra poucos pontos do pico; o JMeter roda na mesma VM e disputa CPU com o app; e a rota
  testada é a mais simples. Para procurar o limite real, rodaria-se com `-Jrampup=1` e muito mais
  repetições (`-Jloops=...`), ou rotas mais pesadas.

## Evidências

Capturas de tela em [docs/evidencias/](docs/evidencias/). O webhook do Discord não aparece em nenhuma delas.

### Dashboard e monitor
| Evidência | Imagem |
|---|---|
| Dashboard do Grafana (CPU, RAM, rede e estado do container) | ![](docs/evidencias/01-grafana-dashboard.jpeg) |
| Monitor HTTP do Uptime Kuma (intervalo de 20 s) | ![](docs/evidencias/02-kuma-monitor-ligado.jpeg) |
| Configuração do monitor (URL, tentativas, notificação) | ![](docs/evidencias/03-kuma-config-monitor.jpeg) |
| Notificação do Discord no Kuma (URL do webhook oculta) | ![](docs/evidencias/04-kuma-notificacao-discord.jpeg) |

### Cenário 1: indisponibilidade
| Evidência | Imagem |
|---|---|
| Kuma marca o monitor como Desligado | ![](docs/evidencias/05-cenario1-kuma-down.jpeg) |
| Alerta de queda recebido no Discord | ![](docs/evidencias/06-cenario1-discord-queda.jpeg) |
| Grafana durante a queda (estado do container sem dados) | ![](docs/evidencias/07-cenario1-grafana-sem-dados.jpeg) |

### Cenário 2: recuperação
| Evidência | Imagem |
|---|---|
| Alerta de recuperação no Discord (tempo fora do ar: 6m40s) | ![](docs/evidencias/08-cenario2-discord-recuperacao.jpeg) |
| Kuma de volta a Ligado, com o histórico das duas mudanças de estado | ![](docs/evidencias/09-cenario2-kuma-recuperado.jpeg) |

### Cenário 3: teste de carga (JMeter)
| Evidência | Imagem |
|---|---|
| Resultado da execução no JMeter (relatório) | ![](docs/evidencias/10-cenario3-jmeter-resultado.png) |
| Grafana durante o período de carga (CPU, RAM e rede) | ![](docs/evidencias/11-cenario3-grafana-carga.png) |

O plano de teste está versionado em [jmeter/quickpizza.jmx](jmeter/quickpizza.jmx).

## Segurança
- **Nenhum segredo está versionado.** O `.env` está no `.gitignore`; o repositório traz apenas o
  [.env.example](.env.example), com valores de exemplo.
- O **webhook do Discord** é configurado só pela interface do Uptime Kuma e fica no volume Docker
  `kuma_data`. Não aparece em arquivos, no README nem nos prints (a URL foi ocultada).
- Versões das imagens fixadas (sem `:latest`) para o ambiente ser reproduzível.

## Problemas comuns
- **`port is already allocated`:** outra coisa usa 3000, 3001, 3333, 8081 ou 9090 (por exemplo outro
  Grafana, Prometheus ou Kuma na mesma máquina). Veja com `docker ps` e desligue o que conflita.
- **O primeiro `up --build` demora ou fica lento:** é a compilação do frontend e do Go; aguarde.
- **Grafana pede senha:** use o usuário e a senha do `.env`. Tentativas erradas seguidas bloqueiam o
  login por alguns minutos.
- **`name="quickpizza"` não retorna dados no Prometheus:** confira em http://localhost:9090/targets se o
  `cadvisor` está UP e se o container se chama `quickpizza`.
- **Alvo `quickpizza` em Prometheus como DOWN:** o container está parado (Cenário 1) ou ainda iniciando.
