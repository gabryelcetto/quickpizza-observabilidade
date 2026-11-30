# Roteiro de demonstração (montar o ambiente do zero e apresentar)

Use este roteiro quando for apresentar em **outra máquina** (por exemplo, a VM do laboratório da UVV).
Tudo o que está no Git sobe sozinho. O que **não** vai no Git precisa ser refeito: a configuração do
Uptime Kuma (conta, monitor, Discord) e a instalação do JMeter.

> Faça a Parte 1 **antes** da apresentação (leva uns 20 a 30 minutos, quase todo no primeiro build).

## Parte 1: preparar (antes de apresentar)

### 1. Baixar e ligar o projeto
```bash
git clone https://github.com/gabryelcetto/quickpizza-observabilidade.git
cd quickpizza-observabilidade
cp .env.example .env          # abra o .env e troque a senha do Grafana
docker compose up -d --build  # o primeiro build leva alguns minutos
docker compose ps             # os 5 serviços devem estar "Up"
```
- Se algum serviço der `port is already allocated`, desligue o que usa a porta (veja `docker ps`).
- Confirme: http://localhost:3333 abre o site e http://localhost:9090/targets mostra 3 alvos **UP**.

### 2. Configurar o Uptime Kuma (não vai no Git)
Abra http://localhost:3001 e:
1. Crie a conta de administrador (anote usuário e senha).
2. **Adicionar novo monitor** com:
   - Tipo `HTTP(s)`, apelido `Quickpizza`, URL `http://quickpizza:3333/healthz`
   - Intervalo `20` s, novas tentativas `1`, intervalo de repetição `20` s, timeout `10` s
3. **Configurar notificação → Discord** (faça duas, uma para cada canal) e clique em **Test** em cada:
   - **Do professor:** cole o webhook do enunciado. Copie as duas linhas do PDF para um editor de texto,
     junte numa linha só, **sem espaços**, e só então cole no Kuma. Não salve esse texto em arquivo.
   - **Do grupo:** crie um servidor seu no Discord (canal de texto → Editar canal → Integrações →
     Webhooks → Novo webhook → Copiar URL). É nele que você mostra o alerta chegando.
   - Ligue *Padrão* e *Aplicar a todos os monitores existentes* e clique em **Save**.
4. O monitor deve ficar **verde**. Confira que as duas notificações estão ligadas nele.

> O webhook é secreto: só vai no campo do Kuma. Não vai para arquivo, README ou print.

### 3. Instalar o JMeter (não vai no Git)
```bash
bash scripts/instalar-jmeter.sh   # precisa de Java e internet; confere o SHA-512
```

### 4. Deixar as abas prontas
- Grafana (http://localhost:3000) → Dashboards → pasta **QuickPizza**, período *Last 15 minutes*, atualização 10 s
- Prometheus: http://localhost:9090/targets
- Uptime Kuma: página do monitor `Quickpizza`
- Discord do grupo, aberto no canal de alertas
- Um terminal na pasta do projeto

### 5. Se algo der errado
Todos os prints estão em [docs/evidencias/](evidencias/). Mostre-os como reserva e explique o que
aconteceria. **Não** use `docker compose down -v` (apaga conta e monitores do Kuma).

## Parte 2: apresentar (ordem sugerida)

| # | O que mostrar | O que dizer |
|---|---|---|
| 1 | `docker-compose.yml` e `docker compose ps` | 5 serviços, uma rede (`monitoramento`), volumes e limite de 1 CPU / 2 GB no site |
| 2 | Prometheus → `/targets` | Coleta a cada 15 s do cAdvisor, do próprio Prometheus e do site |
| 3 | Grafana → dashboard | CPU, RAM, rede e estado. **Gauge** (RAM) lê direto; **counter** (CPU, rede) usa `rate()` |
| 4 | Kuma → monitor | Verifica `/healthz` a cada 20 s, 1 nova tentativa, avisa no Discord |
| 5 | **Cenário 1:** `docker stop quickpizza` | Em 20 a 40 s o Kuma fica vermelho e chega o alerta de queda. Mostre o histórico |
| 6 | **Cenário 2:** `docker start quickpizza` | O Kuma volta a verde, chega o alerta de recuperação com o tempo fora do ar |
| 7 | **Cenário 3:** carga com o JMeter (abaixo) | Olhe CPU e RAM no Grafana durante o teste |
| 8 | `jmeter/resultados/...` e README | Análise: 0 erros, pico de CPU baixo, por que o site aguentou |

Enquanto espera o Kuma perceber a queda (passos 5 e 6), aproveite para explicar o intervalo e a nova tentativa.

### Cenário 3 (comando)
Rode a partir da pasta do projeto, com o Grafana aberto:
```bash
PASTA=jmeter/resultados/carga-$(date +%Y%m%d-%H%M); mkdir -p "$PASTA"
~/tools/jmeter/bin/jmeter -n -t jmeter/quickpizza.jmx \
  -l "$PASTA/resultados.jtl" -e -o "$PASTA/relatorio-html" -j "$PASTA/jmeter.log"
```
O teste dura cerca de 35 s (150 usuários × 10 requisições). Depois abra
`$PASTA/relatorio-html/index.html` no navegador para mostrar a tabela *Statistics*.
Resultado de referência (28/11/2026): 1.500 requisições, 0 erros, média 0,6 ms, CPU em torno de 1%.

## Depois da apresentação
Saia das contas (Discord, GitHub, Google) nos navegadores da máquina do laboratório e apague o `.env`
e a pasta do projeto, se a máquina for de uso comum. O webhook fica guardado no volume do Kuma:
rode `docker compose down -v` **só no final**, para apagar de vez os dados.
