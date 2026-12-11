# 04 — Cenários experimentais

Este documento descreve os quatro cenários executados pelo laboratório, as
hipóteses associadas, as variáveis controladas e os critérios de avaliação.
A **matriz experimental** (§11 do enunciado) é preenchida exclusivamente com
resultados observados; valores esperados nunca são apresentados como medições.

## 1. Topologia comum

```
   attacker                         firewall                          target
 10.10.0.10/24                   10.10.0.1/24                      10.20.0.10/24
   eth0 ──────── EXTERNA ──────── eth0      eth1 ────── INTERNA ────── eth0
                                        (10.20.0.1/24)
```

- Três máquinas User-mode Linux; dois domínios de colisão (`EXTERNA`,
  `INTERNA`) conectados apenas pelo nó `firewall`.
- Endereços exclusivamente sintéticos (`10.10.0.0/24` e `10.20.0.0/24`).
- Serviço demonstrativo no alvo: HTTP em `10.20.0.10:8080`, conteúdo fixo e
  sem qualquer dado real (`lab/target/http-server.py`).
- Nenhuma interface TAP, nenhuma bridge do hospedeiro, nenhuma porta publicada.

## 2. Variáveis

| Tipo | Variável | Valores |
|---|---|---|
| Independente | estado da política do firewall | inicial (`baseline`) / pós-contramedidas (`hardening`) |
| Independente | origem do tráfego | endereço compatível (`10.10.0.10`) / incompatível (`10.20.0.5` na zona EXTERNA) |
| Independente | protocolo/porta | TCP 8080 autorizado / TCP 9999 não autorizado / ICMP echo |
| Independente | payload ICMP | padrão / marcador sintético `0x4e4b4c41` ("NKLA") |
| Dependente | conectividade observada | permitido / bloqueado / sem resposta |
| Dependente | contadores e logs | regras `NK-SPOOF-*`, `NK-FWD-DROP`, `NK-ICMP-DROP`, `NK-ADMIN-DROP` |
| Dependente | disponibilidade do serviço | operacional / não operacional |
| Dependente | integridade das evidências | verificável / divergente |

## 3. Cenário 5.1 — Baseline

**Objetivo:** validar a topologia e registrar o comportamento inicial antes de
qualquer contramedida.

**Procedimento (`tools/scenarios/baseline.sh`):**

0. reaplica `/hostlab/firewall.startup` para garantir o estado inicial
   determinístico (mesmo se o laboratório já recebeu hardening);
1. coleta interfaces, rotas e parâmetros `sysctl` das três máquinas;
2. salva regras, contadores e tabelas `nat`/`mangle` do firewall;
3. verifica o encaminhamento IPv4 (`net.ipv4.ip_forward=1`);
4. verifica o serviço HTTP local no alvo (porta 8080);
5. testa HTTP do firewall para o alvo (fluxo legítimo);
6. testa conectividade ICMP atacante → gateway;
7. testa TCP não autorizado atacante → alvo:9999 (deve ser descartado);
8. testa ICMP convencional e ICMP com marcador sintético.

**Hipóteses:**

- H1.1: o firewall encaminha IPv4 e o alvo responde em 8080.
- H1.2: o fluxo HTTP autorizado atravessa as zonas.
- H1.3: TCP fora da política é descartado na cadeia `FORWARD`.
- H1.4: ICMP de diagnóstico é permitido na política inicial.

**Resultados registrados:** `TOP-01`, `TOP-02`, `EXP-01`, `EXP-02`, `EXP-04`,
`EXP-05`, `EXP-06`.

## 4. Cenário 5.2 — Filtragem anti-spoofing

**Objetivo:** demonstrar o descarte de tráfego cuja origem é incompatível com a
zona de ingresso.

**Procedimento (`tools/scenarios/anti-spoofing.sh`):**

1. registra regras, contadores e valores de `rp_filter` antes do teste;
2. inicia capturas simultâneas em `eth0` (ingresso) e `eth1` (saída);
3. adiciona `10.20.0.5/32` à interface do atacante (origem da zona INTERNA
   chegando pela zona EXTERNA);
4. envia três ecos ICMP com essa origem;
5. encerra as capturas e analisa os dois arquivos `.pcap`;
6. registra contadores e o log do kernel (`NK-SPOOF-*`);
7. remove o endereço temporário do atacante.

**Hipóteses:**

- H2.1: o pacote aparece no ingresso (`eth0`) e **não** na saída (`eth1`).
- H2.2: o descarte é registrado no `dmesg` do firewall.
- H2.3: `rp_filter` pode descartar antes do `iptables`, sem incrementar
  contadores da tabela `filter` — a análise distingue os dois mecanismos.

**Resultado registrado:** `EXP-03`.

**Critério:** PASS somente se o tráfego não for encaminhado para a zona
INTERNA. A ausência de resposta ao `ping` **não basta** isoladamente: o cenário
confirma o descarte pela captura de ingresso versus saída e pelos logs.

## 5. Cenário 5.3 — Inspeção do protocolo ICMP

**Objetivo:** contrastar tráfego ICMP permitido com TCP bloqueado e demonstrar
que mensagens permitidas transportam campos de dados — **sem** implementar
canal encoberto operacional.

**Procedimento (`tools/scenarios/icmp-inspection.sh`):**

1. identifica as exceções ICMP da política inicial;
2. inicia captura no firewall;
3. envia ICMP convencional e ICMP com payload fixo `0x4e4b4c41`;
4. compara com TCP 9999 na mesma origem/destino;
5. analisa a captura com `tcpdump -v` (identificador, sequência e payload);
6. registra a distinção conceitual entre campo de dados e túnel operacional.

**Hipóteses:**

- H3.1: a política inicial contém exceções explícitas para ICMP de
  diagnóstico;
- H3.2: o payload sintético atravessa a política inicial;
- H3.3: a captura evidencia o campo de dados do ICMP;
- H3.4: TCP não autorizado permanece bloqueado na mesma condição.

**Resultados registrados:** `ICMP-01`, `EXP-04`, `EXP-05`, `ICMP-02`.

**Restrição de segurança:** o cenário **não** implementa túnel, não executa
comandos remotos e não transfere arquivos. A análise é conceitual e usa apenas
payload estático de laboratório.

## 6. Cenário 5.4 — Hardening

**Objetivo:** aplicar contramedidas exclusivamente no nó firewall e repetir a
bateria, comparando o antes e o depois.

**Contramedidas (`tools/scenarios/hardening.sh`):**

| # | Contramedida | Efeito esperado |
|---|---|---|
| 1 | `rp_filter=1`, `accept_source_route=0` | validação estrita de origem |
| 2 | `accept_redirects=0`, `send_redirects=0`, `log_martians=1` | reduzir manipulação de rotas e registrar anomalias |
| 3 | remoção das exceções ICMP em `FORWARD` + `LOG`/`DROP` | bloquear ICMP entre zonas |
| 4 | regras explícitas `LOG`/`DROP` para TCP 22/23 em `INPUT` | restringir serviços administrativos |
| 5 | manutenção de `conntrack` + regra explícita para HTTP 8080 | preservar o fluxo legítimo |

**Hipóteses:**

- H4.1: HTTP autorizado continua permitido;
- H4.2: TCP 9999 continua bloqueado;
- H4.3: origem incompatível continua bloqueada;
- H4.4: ICMP convencional e com marcador passam a ser bloqueados;
- H4.5: o serviço interno continua operacional;
- H4.6: serviços administrativos do firewall permanecem fechados.

**Resultados registrados:** `EXP-01`…`EXP-06`, `HARD-01`.

## 7. Matriz experimental (valores esperados)

| ID | Teste | Inicial | Pós-hardening |
|---|---|---|---|
| EXP-01 | Serviço HTTP a partir do firewall | Permitido | Permitido |
| EXP-02 | TCP externo não autorizado | Bloqueado | Bloqueado |
| EXP-03 | Origem incompatível | Bloqueado | Bloqueado |
| EXP-04 | ICMP externo convencional | Permitido | Bloqueado |
| EXP-05 | ICMP com marcador sintético | Permitido | Bloqueado |
| EXP-06 | Disponibilidade do serviço interno | Operacional | Operacional |
| EXP-07 | Integridade das evidências | Verificável | Verificável |

> Esta tabela reproduz os **valores esperados** do enunciado. Os valores
> **observados**, com evidência, justificativa e horário, ficam em
> `evidence/<RUN_ID>/results.csv`, `results.json` e `report.md`.

## 8. Critérios de avaliação

- **PASS:** o resultado observado coincide com o esperado e possui evidência
  associada.
- **FAIL:** o resultado observado diverge do esperado; a divergência é
  registrada sem ocultação.
- **SKIP:** o teste não se aplica ao ambiente.
- **BLOCKED:** ferramenta ou pré-condição ausente; **nunca** conta como
  aprovação.

Cada linha da matriz contém cenário, ID, teste, esperado, observado, status,
arquivo de evidência, justificativa e horário UTC.
