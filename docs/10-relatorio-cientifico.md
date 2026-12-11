# 10 — Relatório científico

> Documento de consolidação do experimento. Valores **esperados** e valores
> **observados** são apresentados em seções distintas. Nenhuma captura, log ou
> medição é inventada: as observações vêm de `evidence/<RUN_ID>/`, cujo
> diretório é identificado em cada execução.

## 1. Objetivos

### 1.1 Objetivo geral

Construir e validar um ambiente experimental reproduzível, isolado e
instrumentado para o estudo de **técnicas de evasão de firewalls** e das
respectivas **contramedidas**, usando Netkit-JH 1.1.3 (User-mode Linux) como
backend primário e Docker apenas como empacotamento do ambiente de execução.

### 1.2 Objetivos específicos

1. Automatizar a instalação do Netkit-JH com versões e checksums fixados.
2. Implementar a topologia de três nós (atacante, firewall, alvo) sem
   privilégios no hospedeiro e sem publicar portas.
3. Implementar quatro cenários: baseline, anti-spoofing, inspeção ICMP e
   hardening.
4. Gravar cada cenário com Asciinema e preservar as evidências fora do Git.
5. Tornar a integridade das evidências verificável por SHA-256.
6. Documentar hipóteses, variáveis, critérios, limitações e ameaças à
   validade.

## 2. Fundamentação técnica

### 2.1 Filtragem de pacotes e Netfilter

O firewall do laboratório usa `iptables` sobre Netfilter no kernel UML. A
política inicial permite o fluxo HTTP legítimo (`10.20.0.10:8080`) e o
encaminhamento IPv4 entre as zonas; o tráfego TCP para portas não autorizadas
é descartado na cadeia `FORWARD`.

### 2.2 Validação de origem (anti-spoofing)

O cenário anti-spoofing contrasta dois mecanismos que podem descartar o mesmo
pacote:

- **`rp_filter`** (Reverse Path Filter, `net.ipv4.conf.*.rp_filter`): valida se
  a rota de retorno para a origem coincide com a interface de ingresso. O
  descarte ocorre antes do Netfilter e **não** incrementa contadores de
  `iptables` — comportamento previsto na RFC 3704.
- **Regras explícitas de `iptables`** (`NK-SPOOF-*`): descartam por endereço de
  origem incompatível com a zona e registram o evento no log do kernel.

A análise distingue os dois casos comparando capturas de ingresso e de saída,
contadores e `dmesg`.

### 2.3 ICMP e campos de dados

A RFC 792 define o formato da mensagem ICMP. Mensagens de diagnóstico
(`echo-request`/`echo-reply`) transportam um campo de dados arbitrário. O
cenário de inspeção usa um marcador fixo e não sensível (`0x4e4b4c41`, "NKLA")
para demonstrar que um protocolo **permitido** possui capacidade de transporte
de dados. Isso é uma **demonstração conceitual**: o laboratório **não**
implementa túnel, não executa comandos remotos e não transfere arquivos.

### 2.4 Hardening

As contramedidas aplicadas exclusivamente no nó firewall são:

- validação estrita de origem (`rp_filter=1`) e desativação de
  `accept_source_route`;
- tratamento de redirecionamentos ICMP (`accept_redirects=0`,
  `send_redirects=0`) e registro de pacotes marcianos (`log_martians=1`);
- remoção das exceções ICMP genéricas em `FORWARD`, com `LOG`/`DROP`
  explícitos;
- restrição de serviços administrativos (TCP 22/23) em `INPUT`;
- manutenção do rastreamento de conexões e de regra explícita para o fluxo
  HTTP legítimo.

### 2.5 Isolamento e reprodutibilidade

- Cada máquina é um processo UML com kernel próprio (5.10.4), distinto do
  kernel do hospedeiro.
- O contêiner roda sem `--privileged`, com `cap_drop=ALL`,
  `no-new-privileges`, seccomp padrão e sem portas publicadas.
- A topologia usa apenas domínios de colisão internos (`uml_switch`), sem
  TAP/bridge do hospedeiro.
- Evidências ficam em bind mount e são amarradas ao commit Git registrado no
  manifesto.

## 3. Topologia

```
   attacker                         firewall                          target
 10.10.0.10/24                   10.10.0.1/24                      10.20.0.10/24
   eth0 ──────── EXTERNA ──────── eth0      eth1 ────── INTERNA ────── eth0
                                        (10.20.0.1/24)
```

| Nó | Interfaces | Endereços | Função |
|---|---|---|---|
| `attacker` | eth0 | 10.10.0.10/24, gw 10.10.0.1 | origem dos testes |
| `firewall` | eth0, eth1 | 10.10.0.1/24, 10.20.0.1/24 | encaminhamento, filtragem, captura |
| `target` | eth0 | 10.20.0.10/24, gw 10.20.0.1 | serviço HTTP sintético :8080 |

Todos os endereços são sintéticos e pertencem exclusivamente ao laboratório.

## 4. Hipóteses

| ID | Hipótese |
|---|---|
| H1 | O firewall encaminha IPv4 e o serviço HTTP do alvo responde na porta 8080 a partir do firewall. |
| H2 | O fluxo HTTP autorizado atravessa as duas zonas. |
| H3 | TCP não autorizado (porta 9999) é descartado na cadeia `FORWARD`. |
| H4 | O tráfego com origem incompatível com a zona de ingresso não é encaminhado para a zona INTERNA. |
| H5 | O descarte anti-spoofing é comprovável por captura ingresso/saída e/ou log, não apenas pela ausência de resposta. |
| H6 | A política inicial permite ICMP de diagnóstico, inclusive com payload sintético. |
| H7 | Após o hardening, ICMP entre zonas é bloqueado, os serviços administrativos permanecem fechados e o fluxo HTTP legítimo continua permitido. |
| H8 | As evidências de cada execução são verificáveis por SHA-256. |

## 5. Variáveis

| Tipo | Variável | Valores |
|---|---|---|
| Independente | política do firewall | inicial / pós-hardening |
| Independente | origem do tráfego | compatível (10.10.0.10) / incompatível (10.20.0.5 na zona EXTERNA) |
| Independente | protocolo/porta | TCP 8080 / TCP 9999 / ICMP echo |
| Independente | payload ICMP | padrão / marcador sintético 0x4e4b4c41 |
| Dependente | conectividade observada | permitido / bloqueado / sem resposta |
| Dependente | contadores e logs | NK-SPOOF-*, NK-FWD-DROP, NK-ICMP-DROP, NK-ADMIN-DROP |
| Dependente | disponibilidade do serviço | operacional / não operacional |
| Dependente | integridade das evidências | verificável / divergente |

**Controle:** o ambiente (imagem, kernel UML, topologia, endereços, serviço
sintético) é fixo entre execuções; apenas as variáveis independentes mudam.

## 6. Ambiente e versões

Os valores efetivamente usados ficam em `container/versions.lock` e no
manifesto da execução. Resumo do ambiente de referência:

| Item | Valor |
|---|---|
| Hospedeiro | Ubuntu 24.04.1 LTS (WSL2) |
| Kernel hospedeiro | `6.6.114.1-microsoft-standard-WSL2` |
| Docker Engine | 29.1.3 |
| Docker Compose | 2.40.3 |
| Backend primário | Netkit-JH 1.1.3 |
| Kernel das VMs | UML 5.10.4 |
| Ferramentas de QA | ShellCheck, Bats Core, tcpdump, jq |
| Gravação | Asciinema 2.4 |

O `versions.lock` registra o digest da imagem base, o SHA-256 dos artefatos
oficiais do Netkit e o digest da imagem construída.

## 7. Procedimentos

1. `make preflight` — diagnóstico do hospedeiro.
2. `make install` — construção da imagem com Netkit-JH 1.1.3 verificado.
3. `make test` — Bats unitários e de configuração.
4. `make demo RUN_ID=<id>` — execução completa: topologia, quatro cenários
   gravados, testes de integração, coleta, verificação e relatório.
5. `make verify RUN_ID=<id>` — verificação independente da integridade.
6. `make stop` — encerramento controlado, preservando `evidence/`.

Detalhes em `docs/05-execucao.md` e `docs/06-evidencias.md`.

## 8. Critérios de avaliação

| Status | Significado |
|---|---|
| **PASS** | observado = esperado, com evidência associada |
| **FAIL** | observado ≠ esperado; divergência registrada |
| **SKIP** | teste não aplicável ao ambiente |
| **BLOCKED** | ferramenta/pré-condição ausente; **nunca** conta como aprovação |

## 9. Resultados esperados

| ID | Teste | Inicial | Pós-hardening |
|---|---|---|---|
| EXP-01 | Serviço HTTP a partir do firewall | Permitido | Permitido |
| EXP-02 | TCP externo não autorizado | Bloqueado | Bloqueado |
| EXP-03 | Origem incompatível | Bloqueado | Bloqueado |
| EXP-04 | ICMP externo convencional | Permitido | Bloqueado |
| EXP-05 | ICMP com marcador sintético | Permitido | Bloqueado |
| EXP-06 | Disponibilidade do serviço interno | Operacional | Operacional |
| EXP-07 | Integridade das evidências | Verificável | Verificável |

> Esta tabela reproduz os **valores esperados** do enunciado. Ela não é
> resultado observado.

## 10. Resultados observados

### 10.1 Execução de referência

| Item | Valor |
|---|---|
| `RUN_ID` | `20261211T0045Z` |
| Início (UTC) | 2026-12-11T00:40:32Z |
| Fim (UTC) | 2026-12-11T00:45:55Z |
| Backend | `netkit` (Netkit-JH 1.1.3, kernel UML 5.10.4) |
| Imagem | `netkit-firewall-lab@sha256:741ff98f23222fdaf471eadb1fe9dca7df085a7a6bfeb8c05e81f5fbe5facfe7` |
| Commit Git | `951b330` (documentação editada durante a execução não afeta o código) |
| Tempo de boot da topologia | 109 s |
| Memória do contêiner | 285,7 MiB / 7,59 GiB |
| Integridade (`EXP-07`) | **PASS** — 74 artefatos, `sha256sum -c` e recálculo do manifesto sem divergências |
| Totais da matriz | **PASS=19 · FAIL=0 · SKIP=0 · BLOCKED=0** |

Fonte: `evidence/20261211T0045Z/results.csv`, `report.md`,
`integrity-check.txt` e `evidence-manifest.json`. Nenhum valor abaixo foi
transcrito de expectativa: todos vêm das linhas `PASS/FAIL` produzidas pelos
cenários.

### 10.2 Matriz observada (inicial × pós-hardening)

| ID | Teste | Observado inicial | Observado pós-hardening | Status |
|---|---|---|---|---|
| EXP-01 | Serviço HTTP a partir do firewall | Permitido (`http-firewall.txt`) | Permitido (`http-firewall-pos.txt`) | **PASS** |
| EXP-02 | TCP externo não autorizado (9999) | Bloqueado (`tcp-nao-autorizado.txt`) | Bloqueado (`tcp-nao-autorizado-pos.txt`) | **PASS** |
| EXP-03 | Origem incompatível (10.20.0.5 via EXTERNA) | Bloqueado; pacote no ingresso e ausente no egresso | Bloqueado | **PASS** |
| EXP-04 | ICMP externo convencional | Permitido (3/3 ecos) | Bloqueado | **PASS** |
| EXP-05 | ICMP com marcador 0x4e4b4c41 | Permitido (3/3 ecos; payload na captura) | Bloqueado | **PASS** |
| EXP-06 | Disponibilidade do serviço interno | Operacional | Operacional | **PASS** |
| EXP-07 | Integridade das evidências | Verificável | Verificável | **PASS** |

### 10.3 Resultados auxiliares

| ID | Cenário | Observação | Status |
|---|---|---|---|
| TOP-01 | baseline | `net.ipv4.ip_forward=1` no firewall | **PASS** |
| TOP-02 | baseline | 3/3 ecos atacante → 10.10.0.1 | **PASS** |
| ICMP-01 | icmp-inspection | exceções de diagnóstico presentes na política inicial (`--icmp-type 8/0/3/11`) | **PASS** |
| ICMP-02 | icmp-inspection | captura mostra identificador, sequência e payload do eco | **PASS** |
| HARD-01 | hardening | porta 22 local do firewall não aceita conexão (`INPUT=DROP` + regra explícita) | **PASS** |

### 10.4 Leitura dos resultados

1. **Anti-spoofing (EXP-03):** o pacote com origem `10.20.0.5` foi observado em
   `eth0` (ingresso) e **não** em `eth1` (saída), com registro `NK-SPOOF-FWD` no
   `dmesg`. O descarte ocorreu entre zonas, como esperado; a ausência de
   resposta ao `ping` foi confirmada, mas não usada isoladamente como critério.
2. **ICMP (EXP-04/05):** na política inicial os ecos atravessaram e o payload
   sintético apareceu na captura (`tcpdump -v`); após o hardening, a remoção
   das exceções em `FORWARD` fez os mesmos testes falharem no encaminhamento,
   sem afetar o HTTP legítimo.
3. **Hardening (EXP-01/EXP-06):** o fluxo `firewall → 10.20.0.10:8080`
   continuou respondendo 200 e o serviço local seguiu operacional, mostrando
   que as contramedidas não quebraram o caso de uso autorizado.
4. **Integridade (EXP-07):** `sha256sum -c SHA256SUMS` e o recálculo
   independente do manifesto passaram para todos os artefatos; a verificação é
   reproduzível com `make verify RUN_ID=20261211T0045Z`.

### 10.5 O que não foi observado

- Não houve teste de carga, concorrência ou tráfego real.
- Não foi executada uma segunda repetição estatística da matriz; os resultados
  são qualitativos (permitido/bloqueado) e de uma única execução de referência.
- O backend Kathará não foi executado neste ambiente (ver `docs/07`).
- Nenhum canal encoberto funcional foi implementado ou testado (restrição do
  enunciado).

## 11. Limitações do experimento

1. **Ambiente WSL2:** o hospedeiro é WSL2, que impõe limites de memória e
   virtualização; o tempo de boot das VMs (≈ 80–90 s) é característico deste
   ambiente.
2. **Desvios de compatibilidade:** `/dev/shm` precisa de `tmpfs` com `exec`
   (documentado); `uml-utilities` é instalado no runtime.
3. **Um único hospedeiro e uma única execução de referência:** não há
   repetição estatística; os resultados são qualitativos (permitido /
   bloqueado), não medições de taxa.
4. **Backend alternativo não executado:** o Kathará está implementado, mas não
   foi executado neste ambiente; a comparação entre backends é metodológica,
   não empírica.
5. **Serviço sintético:** o alvo serve conteúdo fixo, sem dados reais; não há
   carga, concorrência ou tráfego de produção.
6. **ICMP:** a demonstração é conceitual; nenhum túnel operacional é
   implementado, por restrição explícita do enunciado.

## 12. Ameaças à validade

| Ameaça | Descrição | Mitigação |
|---|---|---|
| Validade interna | diferenças de kernel UML × hospedeiro podem alterar o comportamento de Netfilter | versão do kernel registrada no manifesto; cenário executado inteiramente no guest |
| Validade externa | resultados de um único ambiente WSL2 não generalizam para hardware/cloud | versões e digest fixados; procedimento reproduzível em outro Linux |
| Confiabilidade | falha de boot ou serviço poderia gerar falso negativo | espera condicionada por `vcommand`, não `sleep`; falha vira FAIL/BLOCKED, nunca PASS |
| Integridade | evidências poderiam ser alteradas após a coleta | SHA-256 no manifesto e em `SHA256SUMS`; verificação independente |
| Viés de análise | interpretação manual de capturas | critérios explícitos por cenário; capturas e contadores preservados |
| Instrumentação | `rp_filter` pode mascarar contadores de `iptables` | análise distingue descarte por rota e por regra |

## 13. Reprodutibilidade

```bash
git checkout <commit registrado no manifesto>
make install
make demo RUN_ID=<novo-id>
make verify RUN_ID=<novo-id>
```

O commit usado em cada execução é gravado em
`evidence/<RUN_ID>/ambiente-manifest.json`. Hashes de execuções distintas não
são comparáveis entre si; a integridade é verificada dentro de cada execução.

## 14. Preservação de evidências

- `evidence/` está fora do Git (`.gitignore`) e sobrevive à remoção dos
  contêineres.
- Cada execução tem `RUN_ID`, manifesto por artefato e `SHA256SUMS`.
- `report.md` e `integrity-check.txt` são derivados e identificados como tal.
- Nada é enviado automaticamente para serviços externos.

Detalhes em `docs/06-evidencias.md`.

## 15. Referências

1. NETKIT-JH. *Documentation*. https://netkit-jh.github.io/docs/
2. NETKIT-JH. *Using tmux with Netkit*. https://netkit-jh.github.io/docs/usingtmux/
3. NETKIT-JH. *Releases* (1.1.3). https://github.com/netkit-jh/netkit-jh-build/releases
4. POSTEL, J. **RFC 792 — Internet Control Message Protocol**. IETF, 1981. https://www.rfc-editor.org/info/rfc792
5. BAKER, F.; SAVOLA, P. **RFC 3704 — Ingress Filtering for Multihomed Networks**. IETF, 2004. https://www.rfc-editor.org/info/rfc3704
6. EDDY, W. **RFC 9293 — Transmission Control Protocol (TCP)**. IETF, 2022. https://www.rfc-editor.org/info/rfc9293
7. NIST. **SP 800-41 Rev. 1 — Guidelines on Firewalls and Firewall Policy**. 2009. https://doi.org/10.6028/NIST.SP.800-41r1
8. MITRE. **ATT&CK T1572 — Protocol Tunneling**. https://attack.mitre.org/techniques/T1572/
9. LINUX KERNEL. *IP Sysctl*. https://docs.kernel.org/networking/ip-sysctl.html
10. ASCIINEMA. *Documentation*. https://docs.asciinema.org/
11. NETFILTER. *iptables(8)* — manual do projeto Netfilter.
