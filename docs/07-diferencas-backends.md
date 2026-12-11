# 07 — Diferenças entre os backends (Netkit-JH × Kathará)

## 1. Regra de não-substituição silenciosa

O **Netkit-JH 1.1.3 é o backend primário** e é o usado em todas as execuções
registradas neste repositório. O Kathará é uma **alternativa declarada**,
habilitada apenas por escolha explícita:

```bash
BACKEND=netkit  make start   # primário (padrão)
BACKEND=kathara make start   # alternativa opt-in
```

Se `BACKEND=kathara` for selecionado e o binário `kathara` não existir, o
adaptador **falha com erro claro**. Ele nunca recai para o Netkit e nunca
transforma indisponibilidade em aprovação. A topologia (`lab/`), os cenários
(`tools/`) e os critérios de avaliação são únicos — não há cópia por backend.

## 2. Diferenças de mecanismo

| Aspecto | Netkit-JH (primário) | Kathará (alternativo) |
|---|---|---|
| Isolamento da máquina | processo **User-mode Linux** (kernel UML 5.10.4) | **contêiner Docker** por device |
| Kernel | kernel UML embarcado, distinto do hospedeiro | kernel do hospedeiro (compartilhado) |
| Inicialização | `vstart` por máquina, em sessão tmux | `kathara lstart -d lab --noterminals` |
| Console | `vconnect` / `vcommand` (tmux) | `kathara connect` |
| Execução remota | `vcommand -m M --timeout N --command` | `kathara exec -d lab --wait M cmd` (sem timeout nativo) |
| Encerramento | `vhalt`/`vcrash` + `vclean` | `kathara lclean` (+ `wipe` no modo `--force`) |
| Listagem | `vlist` | `kathara list` + `linfo` |
| Compartilhamento de arquivos | `hosthome`/`hostlab` (hostfs do UML) | `--hosthome` (bind mount nos devices) |
| Interfaces | eth0, eth1… conforme `lab.conf` | eth0, eth1… conforme `lab.conf` |
| Privilégios | nenhum (UML é processo de usuário) | `--privileged` **não** é usado |

## 3. Implicações metodológicas

1. **Kernel:** no Netkit o tráfego é processado pelo kernel UML embarcado; no
   Kathará, pelo kernel do hospedeiro. Regras `iptables` e `sysctl` valem
   dentro do namespace do device, mas o comportamento de baixo nível pode
   diferir (módulos, versão de netfilter).
2. **Rede:** o Netkit usa `uml_switch` (hub virtual via socket); o Kathará usa
   a rede de contêineres do Docker. A topologia lógica é a mesma, mas o
   caminho físico dos pacotes difere.
3. **Inicialização e tempo:** o Netkit sobe um kernel completo por máquina
   (≈ 80–90 s para três VMs); o Kathará inicia contêineres (mais rápido), mas
   depende de imagens e do daemon Docker.
4. **Evidências:** os cenários usam `/hosthome/...` e a interface comum
   `backend::exec`; no Kathará, `--hosthome` mantém os mesmos caminhos. Ainda
   assim, uma execução Kathará deve gerar seu próprio `RUN_ID` — hashes e
   tempos não são comparáveis entre backends.
5. **Compatibilidade de `lab.conf`:** o adaptador Kathará lê
   `machines=`, `maquina[0]=DOMINIO` e `maquina[mem]` textualmente, do mesmo
   arquivo usado pelo Netkit.

## 4. Estado de validação

| Item | Netkit | Kathará |
|---|---|---|
| Contrato completo (`name/start/stop/status/console/exec/pcap/info`) | implementado e exercitado | implementado; requer `kathara` instalado |
| Execução experimental registrada | **sim** (`evidence/<RUN_ID>`) | não executada neste ambiente |
| Testes de contrato (`tests/config/test_backends.bats`) | PASS | PASS (sem binário: falha explícita, sem fallback) |

> A ausência de execução Kathará neste ambiente é registrada como limitação,
> não como resultado. Para reproduzir:
>
> ```bash
> # instalar o Kathará conforme a documentação oficial (repo.kathara.org)
> BACKEND=kathara make start
> BACKEND=kathara make baseline RUN_ID=<id>
> ```
>
> Se o binário não estiver disponível, o comando falha com mensagem explícita
> e **não** produz resultados PASS.

## 5. Por que o Netkit é o primário

- É o backend exigido pelo enunciado e aquele cuja documentação versionada
  (1.1.3) foi usada para fixar versões e assinaturas.
- O kernel UML embarcado dá isolamento mais forte que o kernel compartilhado
  dos contêineres do Kathará.
- O modelo de consoles tmux (`vcommand`) permite executar e observar as
  máquinas sem abrir terminais gráficos, adequado ao ambiente headless.
- O Kathará permanece como caminho alternativo para quem já possui a
  ferramenta, sem alterar o restante do projeto.
